import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Size;

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:pdf/pdf.dart' show PdfJpegInfo;
import 'package:pdf/widgets.dart' as pw;

class ImageToolsService {
  ImageToolsService({ImageWorkspace? workspace})
    : workspace = workspace ?? ImageWorkspace();

  final ImageWorkspace workspace;

  Future<ProcessedImageItem?> convertImage({
    required File imageFile,
    required OutputFormat format,
  }) {
    if (format == OutputFormat.pdf) {
      return convertImagesToPdf(imageFiles: [imageFile]);
    }
    return _process(
      [imageFile],
      prefix: 'converted',
      extension: format.extension,
      label: format.label,
      run: (output) => compute(_convert, (
        input: imageFile.path,
        output: output,
        format: format,
      )),
    );
  }

  Future<ProcessedImageItem?> convertImagesToPdf({
    required List<File> imageFiles,
  }) async {
    if (imageFiles.isEmpty) return null;
    final sources = List<File>.of(imageFiles);
    return _process(
      sources,
      prefix: 'converted_batch',
      extension: 'pdf',
      label: OutputFormat.pdf.label,
      run: (output) => compute(_buildPdf, (
        inputs: sources.map((f) => f.path).toList(),
        output: output,
      )),
    );
  }

  Future<ProcessedImageItem?> resizeImage({
    required File imageFile,
    required int width,
    required int height,
  }) async {
    if (!isValidOutputSize(width, height)) return null;
    return _process(
      [imageFile],
      prefix: 'resized',
      extension: 'jpg',
      label: 'JPEG',
      run: (output) => compute(_resize, (
        input: imageFile.path,
        output: output,
        width: width,
        height: height,
      )),
    );
  }

  Future<ProcessedImageItem?> cropImage({
    required File imageFile,
    required CropPreset preset,
  }) {
    return _process(
      [imageFile],
      prefix: 'cropped',
      extension: 'jpg',
      label: 'JPEG',
      run: (output) => compute(_cropPreset, (
        input: imageFile.path,
        output: output,
        preset: preset,
      )),
    );
  }

  Future<Size?> getImageDimensions(File imageFile) async {
    final dimensions = await compute(_readDimensions, imageFile.path);
    return dimensions == null
        ? null
        : Size(dimensions.$1.toDouble(), dimensions.$2.toDouble());
  }

  Future<File?> stagePickedImage(File pickedFile) async {
    try {
      return await workspace.stage(pickedFile, 'crop_pick');
    } on FileSystemException {
      return null;
    }
  }

  Future<ProcessedImageItem?> cropImageFitToAspectRatio({
    required File imageFile,
    required double aspectRatio,
    required Color backgroundColor,
    bool circular = false,
  }) async {
    if (!aspectRatio.isFinite || aspectRatio <= 0) return null;
    return _process(
      [imageFile],
      prefix: 'cropped',
      extension: circular ? 'png' : 'jpg',
      label: circular ? 'PNG' : 'JPEG',
      run: (output) => compute(_cropFit, (
        input: imageFile.path,
        output: output,
        aspectRatio: aspectRatio,
        backgroundArgb: backgroundColor.toARGB32(),
        circular: circular,
      )),
    );
  }

  Future<ProcessedImageItem?> cropImageByBounds({
    required File imageFile,
    required int x,
    required int y,
    required int width,
    required int height,
    bool circular = false,
  }) {
    return _process(
      [imageFile],
      prefix: 'cropped',
      extension: circular ? 'png' : 'jpg',
      label: circular ? 'PNG' : 'JPEG',
      run: (output) => compute(_cropBounds, (
        input: imageFile.path,
        output: output,
        x: x,
        y: y,
        width: width,
        height: height,
        circular: circular,
      )),
    );
  }

  Future<ProcessedImageItem?> roundCornersImage({
    required File imageFile,
    required double radiusPercent,
  }) async {
    if (!radiusPercent.isFinite) return null;
    return _process(
      [imageFile],
      prefix: 'rounded',
      extension: 'png',
      label: 'PNG',
      run: (output) => compute(_roundCorners, (
        input: imageFile.path,
        output: output,
        radius: radiusPercent,
      )),
    );
  }

  Future<String> saveProcessedCopy(String sourcePath) {
    return PublicFileSaver.saveCopy(
      sourceFile: File(sourcePath),
      fileName: ImageWorkspace.uniqueName(
        'saved',
        ImageWorkspace.extensionOf(sourcePath),
      ),
    );
  }

  /// Workers write their encoded output directly into the workspace. Only paths
  /// and sizes are returned to the UI isolate, even for multi-image batches.
  Future<ProcessedImageItem?> _process(
    List<File> sources, {
    required String prefix,
    required String extension,
    required String label,
    required Future<bool> Function(String output) run,
  }) async {
    final output = await workspace.allocate(prefix, extension);
    var succeeded = false;
    try {
      if (!await run(output.path)) return null;
      final processedSize = await output.length();
      if (processedSize == 0) return null;
      var originalSize = 0;
      for (final source in sources) {
        originalSize += await source.length();
      }
      final result = ProcessedImageItem(
        originalFile: sources.first,
        sourceFiles: List.unmodifiable(sources),
        originalSizeBytes: originalSize,
        processedFilePath: output.path,
        processedSizeBytes: processedSize,
        outputFormat: label,
      );
      succeeded = true;
      return result;
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }
}

/// Read metadata in a worker without allocating a full decoded pixel buffer.
(int, int)? _readDimensions(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final decoder = img.findDecoderForData(bytes);
    if (decoder is img.JpegDecoder) {
      final info = PdfJpegInfo(bytes);
      final width = info.width;
      if (width == null || width <= 0 || info.height <= 0) return null;
      return info.orientation.index >= 4
          ? (info.height, width)
          : (width, info.height);
    }
    final info = decoder?.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) return null;
    if (decoder is img.PngDecoder && info.numFrames == 1) {
      return (info.width, info.height);
    }
    // Multi-frame and container formats may have a first frame with different
    // dimensions from the container metadata. Match the pixels we will edit.
    final frame = decoder?.decodeFrame(0);
    return frame == null ? null : (frame.width, frame.height);
  } catch (_) {
    return null;
  }
}

bool _render(
  String input,
  String output,
  List<int> Function(img.Image) encode, {
  bool preserveFrames = false,
}) {
  final img.Image? image;
  try {
    image = img.decodeImage(
      File(input).readAsBytesSync(),
      frame: preserveFrames ? null : 0,
    );
  } catch (_) {
    return false;
  }
  if (image == null) return false;
  final bytes = encode(image);
  if (bytes.isEmpty) return false;
  File(output).writeAsBytesSync(bytes, flush: true);
  return true;
}

bool _convert(({String input, String output, OutputFormat format}) job) =>
    _render(
      job.input,
      job.output,
      (image) => _encodeImage(image, job.format),
      preserveFrames: job.format != OutputFormat.jpeg,
    );

bool _resize(({String input, String output, int width, int height}) job) =>
    _render(
      job.input,
      job.output,
      (image) => img.encodeJpg(
        img.copyResize(
          image,
          width: job.width,
          height: job.height,
          interpolation: img.Interpolation.average,
        ),
        quality: 92,
      ),
    );

bool _cropPreset(({String input, String output, CropPreset preset}) job) =>
    _render(
      job.input,
      job.output,
      (image) => img.encodeJpg(_cropToPreset(image, job.preset), quality: 94),
    );

bool _cropFit(
  ({
    String input,
    String output,
    double aspectRatio,
    int backgroundArgb,
    bool circular,
  })
  job,
) => _render(job.input, job.output, (image) {
  final size = _fitOutputSize(
    Size(image.width.toDouble(), image.height.toDouble()),
    job.aspectRatio,
  );
  final fitted = _fitImageOnCanvas(
    source: image,
    canvasWidth: size.width.round().clamp(1, 10000),
    canvasHeight: size.height.round().clamp(1, 10000),
    backgroundArgb: job.backgroundArgb,
  );
  return job.circular
      ? _encodeCircularCrop(fitted)
      : img.encodeJpg(fitted, quality: 94);
});

bool _cropBounds(
  ({
    String input,
    String output,
    int x,
    int y,
    int width,
    int height,
    bool circular,
  })
  job,
) => _render(job.input, job.output, (image) {
  final x = job.x.clamp(0, image.width - 1);
  final y = job.y.clamp(0, image.height - 1);
  final cropped = img.copyCrop(
    image,
    x: x,
    y: y,
    width: job.width.clamp(1, image.width - x),
    height: job.height.clamp(1, image.height - y),
  );
  return job.circular
      ? _encodeCircularCrop(cropped)
      : img.encodeJpg(cropped, quality: 94);
});

bool _roundCorners(({String input, String output, double radius}) job) =>
    _render(
      job.input,
      job.output,
      (image) => img.encodePng(
        _applyRoundedCorners(image, radiusPercent: job.radius.clamp(0.0, 2.0)),
      ),
      preserveFrames: job.radius <= 0,
    );

Future<bool> _buildPdf(({List<String> inputs, String output}) job) async {
  final document = pw.Document();
  for (final path in job.inputs) {
    final pdfImage = pw.MemoryImage(File(path).readAsBytesSync());
    document.addPage(
      pw.Page(
        build: (_) =>
            pw.Center(child: pw.Image(pdfImage, fit: pw.BoxFit.contain)),
      ),
    );
  }
  final bytes = await document.save();
  if (bytes.isEmpty) return false;
  File(job.output).writeAsBytesSync(bytes, flush: true);
  return true;
}

List<int> _encodeCircularCrop(img.Image cropped) {
  final size = math.min(cropped.width, cropped.height);
  final square = cropped.width == cropped.height
      ? cropped
      : img.copyResizeCropSquare(cropped, size: size);
  final result = img.Image(width: size, height: size, numChannels: 4);
  img.fill(result, color: img.ColorRgba8(0, 0, 0, 0));

  final radius = size / 2;
  final center = radius - 0.5;

  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final dx = x - center;
      final dy = y - center;
      if ((dx * dx) + (dy * dy) <= radius * radius) {
        result.setPixel(x, y, square.getPixel(x, y));
      }
    }
  }

  return img.encodePng(result);
}

img.Image _applyRoundedCorners(
  img.Image source, {
  required double radiusPercent,
}) {
  final result = img.Image(
    width: source.width,
    height: source.height,
    numChannels: 4,
  );
  img.fill(result, color: img.ColorRgba8(0, 0, 0, 0));

  final maxRadius = math.min(source.width, source.height) * 0.25;
  final radius = maxRadius * radiusPercent.clamp(0, 2);

  if (radius <= 0) {
    return img.Image.from(source);
  }

  final right = source.width - 1.0;
  final bottom = source.height - 1.0;
  final leftLimit = radius;
  final topLimit = radius;
  final rightLimit = right - radius;
  final bottomLimit = bottom - radius;

  for (var y = 0; y < source.height; y++) {
    for (var x = 0; x < source.width; x++) {
      final dx = x.toDouble();
      final dy = y.toDouble();

      var inside = true;

      if (dx < leftLimit && dy < topLimit) {
        inside = _isInsideCircle(dx, dy, leftLimit, topLimit, radius);
      } else if (dx > rightLimit && dy < topLimit) {
        inside = _isInsideCircle(dx, dy, rightLimit, topLimit, radius);
      } else if (dx < leftLimit && dy > bottomLimit) {
        inside = _isInsideCircle(dx, dy, leftLimit, bottomLimit, radius);
      } else if (dx > rightLimit && dy > bottomLimit) {
        inside = _isInsideCircle(dx, dy, rightLimit, bottomLimit, radius);
      }

      if (inside) {
        result.setPixel(x, y, source.getPixel(x, y));
      }
    }
  }

  return result;
}

bool _isInsideCircle(
  double x,
  double y,
  double centerX,
  double centerY,
  double radius,
) {
  final dx = x - centerX;
  final dy = y - centerY;
  return (dx * dx) + (dy * dy) <= radius * radius;
}

Uint8List _encodeImage(img.Image image, OutputFormat format) {
  switch (format) {
    case OutputFormat.jpeg:
      return img.encodeJpg(image, quality: 94);
    case OutputFormat.png:
      return img.encodePng(image);
    case OutputFormat.gif:
      return img.encodeGif(image);
    case OutputFormat.pdf:
      throw UnsupportedError('PDF is built separately.');
  }
}

img.Image _cropToPreset(img.Image source, CropPreset preset) {
  final targetRatio = switch (preset) {
    CropPreset.free => source.width / source.height,
    CropPreset.square => 1.0,
    CropPreset.circle => 1.0,
    CropPreset.passport => 35 / 45,
    CropPreset.landscape => 4 / 3,
    CropPreset.portrait => 3 / 4,
    CropPreset.widescreen => 16 / 9,
  };

  return _cropToAspectRatio(source, targetRatio);
}

Size _fitOutputSize(Size imageSize, double aspectRatio) {
  final imageRatio = imageSize.width / imageSize.height;
  if (imageRatio > aspectRatio) {
    final height = imageSize.height.round();
    return Size(height * aspectRatio, height.toDouble());
  }

  final width = imageSize.width.round();
  return Size(width.toDouble(), width / aspectRatio);
}

img.Image _fitImageOnCanvas({
  required img.Image source,
  required int canvasWidth,
  required int canvasHeight,
  required int backgroundArgb,
}) {
  final canvas = img.Image(width: canvasWidth, height: canvasHeight);
  img.fill(
    canvas,
    color: img.ColorRgba8(
      (backgroundArgb >> 16) & 0xff,
      (backgroundArgb >> 8) & 0xff,
      backgroundArgb & 0xff,
      255,
    ),
  );

  final scale = math.min(
    canvasWidth / source.width,
    canvasHeight / source.height,
  );
  final fittedWidth = math.max(1, (source.width * scale).round());
  final fittedHeight = math.max(1, (source.height * scale).round());
  final resized = img.copyResize(
    source,
    width: fittedWidth,
    height: fittedHeight,
    interpolation: img.Interpolation.average,
  );

  final offsetX = ((canvasWidth - fittedWidth) / 2).round();
  final offsetY = ((canvasHeight - fittedHeight) / 2).round();
  img.compositeImage(canvas, resized, dstX: offsetX, dstY: offsetY);

  return canvas;
}

img.Image _cropToAspectRatio(img.Image source, double targetRatio) {
  final sourceRatio = source.width / source.height;
  var cropWidth = source.width;
  var cropHeight = source.height;

  if (sourceRatio > targetRatio) {
    cropWidth = (source.height * targetRatio).round();
  } else {
    cropHeight = (source.width / targetRatio).round();
  }

  final offsetX = ((source.width - cropWidth) / 2).round();
  final offsetY = ((source.height - cropHeight) / 2).round();

  return img.copyCrop(
    source,
    x: offsetX,
    y: offsetY,
    width: cropWidth,
    height: cropHeight,
  );
}
