import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Size;

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saver_gallery/saver_gallery.dart';

class ImageToolsService {
  static const _albumName = PublicFileSaver.albumName;

  Future<ProcessedImageItem?> convertImage({
    required File imageFile,
    required OutputFormat format,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final bytes = await _buildConvertedBytes(
      decodedImage: decodedImage,
      originalFile: imageFile,
      format: format,
    );
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'converted',
      extension: format.extension,
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: format == OutputFormat.pdf
          ? null
          : await imageFile.readAsBytes(),
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: format.label,
    );
  }

  Future<ProcessedImageItem?> convertImagesToPdf({
    required List<File> imageFiles,
  }) async {
    if (imageFiles.isEmpty) {
      return null;
    }

    final document = pw.Document();
    var totalOriginalSize = 0;

    for (final imageFile in imageFiles) {
      final imageBytes = await imageFile.readAsBytes();
      totalOriginalSize += await imageFile.length();
      final pdfImage = pw.MemoryImage(imageBytes);

      document.addPage(
        pw.Page(
          build: (context) {
            return pw.Center(
              child: pw.Image(
                pdfImage,
                fit: pw.BoxFit.contain,
              ),
            );
          },
        ),
      );
    }

    final bytes = Uint8List.fromList(await document.save());
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'converted_batch',
      extension: OutputFormat.pdf.extension,
    );

    return ProcessedImageItem(
      originalFile: imageFiles.first,
      sourceFiles: imageFiles,
      originalSizeBytes: totalOriginalSize,
      processedBytes: bytes,
      previewBytes: null,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: OutputFormat.pdf.label,
    );
  }

  Future<ProcessedImageItem?> resizeImage({
    required File imageFile,
    required int width,
    required int height,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final resized = img.copyResize(
      decodedImage,
      width: width,
      height: height,
      interpolation: img.Interpolation.average,
    );
    final bytes = Uint8List.fromList(img.encodeJpg(resized, quality: 92));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'resized',
      extension: 'jpg',
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: bytes,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: 'JPEG',
    );
  }

  Future<ProcessedImageItem?> cropImage({
    required File imageFile,
    required CropPreset preset,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final cropped = _cropToPreset(decodedImage, preset);
    final bytes = Uint8List.fromList(img.encodeJpg(cropped, quality: 94));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'cropped',
      extension: 'jpg',
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: bytes,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: 'JPEG',
    );
  }

  Future<Size?> getImageDimensions(File imageFile) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }
    return Size(decodedImage.width.toDouble(), decodedImage.height.toDouble());
  }

  Future<File?> stagePickedImage(File pickedFile) async {
    if (!await pickedFile.exists()) {
      return null;
    }

    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final extension = _fileExtension(pickedFile.path);
    final stagedPath = '${directory.path}/crop_pick_$timestamp.$extension';

    try {
      return await pickedFile.copy(stagedPath);
    } catch (_) {
      return null;
    }
  }

  Future<ProcessedImageItem?> cropImageFitToAspectRatio({
    required File imageFile,
    required double aspectRatio,
    required Color backgroundColor,
    bool circular = false,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final outputSize = _fitOutputSize(
      Size(decodedImage.width.toDouble(), decodedImage.height.toDouble()),
      aspectRatio,
    );
    final outputWidth = outputSize.width.round().clamp(1, 10000);
    final outputHeight = outputSize.height.round().clamp(1, 10000);
    final fitted = _fitImageOnCanvas(
      source: decodedImage,
      canvasWidth: outputWidth,
      canvasHeight: outputHeight,
      backgroundColor: backgroundColor,
    );

    final bytes = circular
        ? Uint8List.fromList(_encodeCircularCrop(fitted))
        : Uint8List.fromList(img.encodeJpg(fitted, quality: 94));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'cropped',
      extension: circular ? 'png' : 'jpg',
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: bytes,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: circular ? 'PNG' : 'JPEG',
    );
  }

  Future<ProcessedImageItem?> cropImageByBounds({
    required File imageFile,
    required int x,
    required int y,
    required int width,
    required int height,
    bool circular = false,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final safeX = x.clamp(0, decodedImage.width - 1);
    final safeY = y.clamp(0, decodedImage.height - 1);
    final safeWidth = width.clamp(1, decodedImage.width - safeX);
    final safeHeight = height.clamp(1, decodedImage.height - safeY);

    final cropped = img.copyCrop(
      decodedImage,
      x: safeX,
      y: safeY,
      width: safeWidth,
      height: safeHeight,
    );
    final bytes = circular
        ? Uint8List.fromList(_encodeCircularCrop(cropped))
        : Uint8List.fromList(img.encodeJpg(cropped, quality: 94));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'cropped',
      extension: circular ? 'png' : 'jpg',
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: bytes,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: circular ? 'PNG' : 'JPEG',
    );
  }

  Future<ProcessedImageItem?> roundCornersImage({
    required File imageFile,
    required double radiusPercent,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    final clamped = radiusPercent.clamp(0.0, 2.0);
    final output = _applyRoundedCorners(
      decodedImage,
      radiusPercent: clamped,
    );

    final bytes = Uint8List.fromList(img.encodePng(output));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'rounded',
      extension: 'png',
    );

    return ProcessedImageItem(
      originalFile: imageFile,
      sourceFiles: [imageFile],
      originalSizeBytes: await imageFile.length(),
      processedBytes: bytes,
      previewBytes: bytes,
      processedFilePath: savedPath,
      processedSizeBytes: bytes.lengthInBytes,
      outputFormat: 'PNG',
    );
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
    final result = img.Image(width: source.width, height: source.height, numChannels: 4);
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

  Future<String> saveProcessedCopy(String sourcePath) async {
    final sourceFile = File(sourcePath);
    return _saveExportedFile(sourceFile);
  }

  Future<String> _saveExportedFile(File sourceFile) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = sourceFile.uri.pathSegments.last;
    final savedName = 'saved_${timestamp}_$fileName';
    final extension = _fileExtension(sourceFile.path);

    // saver_gallery routes unknown MIME types into MediaStore Images on
    // Android 13+, which rejects application/pdf and crashes the process.
    if (_isGallerySavableExtension(extension)) {
      try {
        final result = await SaverGallery.saveFile(
          filePath: sourceFile.path,
          fileName: savedName,
          androidRelativePath: 'Pictures/$_albumName',
          skipIfExists: false,
        );
        if (_saveSucceeded(result)) {
          return 'Saved to Pictures/$_albumName';
        }
      } catch (_) {
        // Fall back to public Downloads when gallery save fails.
      }
    }

    try {
      await PublicFileSaver.saveToDownloads(
        sourceFile: sourceFile,
        fileName: savedName,
      );
      return 'Saved to Downloads/$_albumName';
    } catch (_) {
      final directory = await _ensureImageUtilsFolder();
      final savedPath = '${directory.path}/$savedName';
      final savedFile = await sourceFile.copy(savedPath);
      return savedFile.path;
    }
  }

  bool _isGallerySavableExtension(String extension) {
    return const {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'bmp',
      'heic',
      'heif',
    }.contains(extension.toLowerCase());
  }

  Future<Directory> _ensureImageUtilsFolder() async {
    final baseDirectory =
        await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final directory = Directory('${baseDirectory.path}/$_albumName');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<img.Image?> _decodeImage(File file) async {
    if (!await file.exists()) {
      return null;
    }

    try {
      final bytes = await file.readAsBytes();
      return img.decodeImage(bytes);
    } catch (_) {
      return null;
    }
  }

  String _fileExtension(String path) {
    final segments = path.split('.');
    if (segments.length < 2) {
      return 'jpg';
    }

    final extension = segments.last.toLowerCase();
    return extension.isEmpty ? 'jpg' : extension;
  }

  bool _saveSucceeded(dynamic result) {
    if (result is Map) {
      final successValue = result['isSuccess'] ?? result['success'];
      if (successValue is bool) {
        return successValue;
      }
      if (successValue is String) {
        return successValue.toLowerCase() == 'true';
      }
    }
    return result != null;
  }

  Future<Uint8List> _buildConvertedBytes({
    required img.Image decodedImage,
    required File originalFile,
    required OutputFormat format,
  }) async {
    if (format == OutputFormat.pdf) {
      final document = pw.Document();
      final imageBytes = await originalFile.readAsBytes();
      final pdfImage = pw.MemoryImage(imageBytes);

      document.addPage(
        pw.Page(
          build: (context) {
            return pw.Center(
              child: pw.Image(
                pdfImage,
                fit: pw.BoxFit.contain,
              ),
            );
          },
        ),
      );

      return Uint8List.fromList(await document.save());
    }

    return _encodeImage(decodedImage, format);
  }

  Uint8List _encodeImage(img.Image image, OutputFormat format) {
    switch (format) {
      case OutputFormat.jpeg:
        return Uint8List.fromList(img.encodeJpg(image, quality: 94));
      case OutputFormat.png:
        return Uint8List.fromList(img.encodePng(image));
      case OutputFormat.gif:
        return Uint8List.fromList(img.encodeGif(image));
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
    required Color backgroundColor,
  }) {
    final canvas = img.Image(width: canvasWidth, height: canvasHeight);
    img.fill(
      canvas,
      color: img.ColorRgba8(
        (backgroundColor.r * 255).round().clamp(0, 255),
        (backgroundColor.g * 255).round().clamp(0, 255),
        (backgroundColor.b * 255).round().clamp(0, 255),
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
    img.compositeImage(
      canvas,
      resized,
      dstX: offsetX,
      dstY: offsetY,
    );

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

  Future<String> _writeProcessedFile({
    required Uint8List bytes,
    required String prefix,
    required String extension,
  }) async {
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/${prefix}_$timestamp.$extension';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
