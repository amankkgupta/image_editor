import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Color, Size;

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/conversion_processing.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_editing.dart';
import 'package:pdf/pdf.dart' show PdfJpegInfo;

export 'conversion_processing.dart' show ConversionInputIssue, PreparedPdfPage;
export 'raster_editing.dart' show EditSource;

class ImageToolsService {
  ImageToolsService({ImageWorkspace? workspace})
    : workspace = workspace ?? ImageWorkspace();

  final ImageWorkspace workspace;
  final _resizeNames = <String>{};

  Future<ProcessedImageItem?> convertImage({
    required File imageFile,
    required OutputFormat format,
  }) async {
    try {
      return format == OutputFormat.pdf
          ? await convertImagesToPdf(imageFiles: [imageFile])
          : await convertRasterImage(imageFile: imageFile, format: format);
    } on ConversionInputIssue {
      return null;
    }
  }

  Future<ProcessedImageItem?> convertRasterImage({
    required File imageFile,
    required OutputFormat format,
  }) {
    return _process(
      [imageFile],
      prefix: _conversionPrefix([imageFile]),
      extension: format.extension,
      label: format.label,
      run: (output) => compute(convertRaster, (
        input: imageFile.path,
        output: output,
        format: format,
      )),
    );
  }

  Future<ProcessedImageItem?> convertImagesToPdf({
    required List<File> imageFiles,
  }) async {
    final pages = <PreparedPdfPage>[];
    try {
      for (final file in imageFiles.toList()) {
        pages.add(await preparePdfPage(file));
      }
      return await assemblePdf(pages);
    } finally {
      for (final page in pages) {
        await workspace.discard(page.path);
      }
    }
  }

  Future<PreparedPdfPage> preparePdfPage(File source) async {
    final output = await workspace.allocate('pdf_page', 'jpg');
    try {
      final info = await compute(preparePdfImage, (
        input: source.path,
        output: output.path,
      ));
      return (
        source: source,
        path: output.path,
        width: info.width,
        height: info.height,
        length: info.length,
        sourceLength: info.sourceLength,
      );
    } catch (_) {
      await workspace.discard(output.path);
      rethrow;
    }
  }

  Future<ProcessedImageItem?> assemblePdf(List<PreparedPdfPage> pages) async {
    if (pages.isEmpty) return null;
    final sources = pages.map((page) => page.source).toList();
    return _process(
      sources,
      prefix: _conversionPrefix(sources),
      extension: 'pdf',
      label: OutputFormat.pdf.label,
      sourceSize: pages.fold<int>(0, (sum, page) => sum + page.sourceLength),
      run: (output) => compute(writeImagePdf, (pages: pages, output: output)),
    );
  }

  Future<EditSource> inspectForEditing(File imageFile) =>
      compute(inspectEditSource, imageFile.path);

  Future<ProcessedImageItem?> resizeImage({
    required File imageFile,
    required int? width,
    required int? height,
    ResizeMode mode = ResizeMode.stretch,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
    String? originalName,
  }) async {
    if (!validResizeInput(width, height, mode)) return null;
    return _processEdit(
      imageFile,
      ResizeEdit(width, height, mode),
      originalName: originalName,
      jpeg: jpeg,
      background: background,
    );
  }

  Future<ProcessedImageItem?> cropImage({
    required File imageFile,
    required CropPreset preset,
  }) => _processEdit(
    imageFile,
    CropEdit(aspectRatio: preset.aspectRatio),
    circular: preset.isCircular,
  );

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
    bool jpeg = false,
    String? originalName,
  }) async {
    if (!aspectRatio.isFinite ||
        aspectRatio < 1 / maxOutputEdge ||
        aspectRatio > maxOutputEdge ||
        (circular && aspectRatio != 1)) {
      return null;
    }
    return _processEdit(
      imageFile,
      PadEdit(aspectRatio, backgroundColor.toARGB32()),
      originalName: originalName,
      circular: circular,
      jpeg: jpeg,
      background: backgroundColor,
    );
  }

  Future<ProcessedImageItem?> cropImageByBounds({
    required File imageFile,
    required int x,
    required int y,
    required int width,
    required int height,
    bool circular = false,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
    String? originalName,
  }) async {
    if (!isValidOutputSize(width, height) ||
        x < 0 ||
        y < 0 ||
        (circular && width != height)) {
      return null;
    }
    return _processEdit(
      imageFile,
      CropEdit(bounds: (x: x, y: y, width: width, height: height)),
      originalName: originalName,
      circular: circular,
      jpeg: jpeg,
      background: background,
    );
  }

  Future<ProcessedImageItem> _processEdit(
    File source,
    RasterEdit edit, {
    String? originalName,
    bool circular = false,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
  }) async {
    final pending = await workspace.allocate('edit', 'tmp');
    File? output;
    String? fileName;
    var succeeded = false;
    try {
      final result = await compute(renderRasterEdit, (
        input: source.path,
        output: pending.path,
        edit: edit,
        circular: circular,
        jpeg: jpeg,
        backgroundArgb: background.toARGB32(),
      ));
      final resize = edit is ResizeEdit;
      final stem = _editFileStem(originalName ?? source.uri.pathSegments.last);
      final suffix = resize
          ? '${result.size.width}x${result.size.height}'
          : 'cropped';
      final extension = result.format.extension;
      fileName = resize
          ? _reserveResizeName('${stem}_$suffix', extension)
          : '${stem}_$suffix.$extension';
      output = await workspace.allocateNamed(fileName);
      await pending.rename(output.path);
      final size = await output.length();
      final item = ProcessedImageItem(
        originalFile: source,
        sourceFiles: [source],
        originalSizeBytes: result.sourceBytes,
        processedFilePath: output.path,
        processedSizeBytes: size,
        outputFormat: result.format == OutputFormat.jpeg ? 'JPEG' : 'PNG',
        fileName: fileName,
        dimensions: result.size,
      );
      succeeded = true;
      return item;
    } finally {
      await workspace.discard(pending.path);
      if (!succeeded) {
        if (edit is ResizeEdit && fileName != null) {
          _resizeNames.remove(fileName.toLowerCase());
        }
        await workspace.discard(output?.path);
      }
    }
  }

  String _reserveResizeName(String stem, String extension) {
    var name = '$stem.$extension';
    for (var suffix = 2; !_resizeNames.add(name.toLowerCase()); suffix++) {
      name = '${stem}_$suffix.$extension';
    }
    return name;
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

  Future<String> saveProcessedCopy(
    String sourcePath, {
    String? fileName,
    bool preserveExisting = false,
  }) {
    return PublicFileSaver.saveCopy(
      sourceFile: File(sourcePath),
      preserveExisting: preserveExisting,
      fileName:
          fileName ??
          ImageWorkspace.uniqueName(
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
    int? sourceSize,
  }) async {
    final output = await workspace.allocate(prefix, extension);
    var succeeded = false;
    try {
      if (!await run(output.path)) return null;
      final processedSize = await output.length();
      if (processedSize == 0) return null;
      var originalSize = sourceSize ?? 0;
      if (sourceSize == null) {
        for (final source in sources) {
          originalSize += await source.length();
        }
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

String _conversionPrefix(List<File> sources) {
  if (sources.length > 1) return '${sources.length}_images';
  final name = sources.single.uri.pathSegments.last;
  final dot = name.lastIndexOf('.');
  final stem = (dot > 0 ? name.substring(0, dot) : name)
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
  return stem.isEmpty
      ? 'converted'
      : stem.substring(0, math.min(64, stem.length));
}

String _editFileStem(String name) {
  final leaf = name.split(RegExp(r'[/\\]')).last;
  final dot = leaf.lastIndexOf('.');
  final stem = (dot > 0 ? leaf.substring(0, dot) : leaf)
      .replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_')
      .trim();
  return stem.isEmpty ? 'image' : String.fromCharCodes(stem.runes.take(48));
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

bool _roundCorners(({String input, String output, double radius}) job) =>
    _render(
      job.input,
      job.output,
      (image) => img.encodePng(
        _applyRoundedCorners(image, radiusPercent: job.radius.clamp(0.0, 2.0)),
      ),
      preserveFrames: job.radius <= 0,
    );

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
