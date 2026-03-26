import 'dart:io';
import 'dart:ui' show Size;
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;

class ImageToolsService {
  static const _albumName = 'Image Utils';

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

    final clamped = radiusPercent.clamp(0.0, 1.0);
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

  Future<ProcessedImageItem?> generatePassportSize({
    required File imageFile,
  }) async {
    final decodedImage = await _decodeImage(imageFile);
    if (decodedImage == null) {
      return null;
    }

    const passportRatio = 35 / 45;
    final cropped = _cropToAspectRatio(decodedImage, passportRatio);
    final resized = img.copyResize(
      cropped,
      width: 413,
      height: 531,
      interpolation: img.Interpolation.average,
    );
    final bytes = Uint8List.fromList(img.encodeJpg(resized, quality: 94));
    final savedPath = await _writeProcessedFile(
      bytes: bytes,
      prefix: 'passport',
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

  List<int> _encodeCircularCrop(img.Image cropped) {
    final size = math.min(cropped.width, cropped.height);
    final square = img.copyResizeCropSquare(cropped, size: size);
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
    final radius = maxRadius * radiusPercent.clamp(0, 1);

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

  Future<String> replaceOriginalWithProcessed({
    required String processedPath,
    required String originalPath,
  }) async {
    final processedFile = File(processedPath);
    final originalFile = File(originalPath);
    final savedPath = await _saveExportedFile(processedFile);

    if (await originalFile.exists()) {
      await originalFile.delete();
    }

    return savedPath;
  }

  Future<String> replaceOriginalsWithProcessed({
    required String processedPath,
    required List<String> originalPaths,
  }) async {
    final processedFile = File(processedPath);
    final savedPath = await _saveExportedFile(processedFile);

    for (final originalPath in originalPaths) {
      final originalFile = File(originalPath);
      if (await originalFile.exists()) {
        await originalFile.delete();
      }
    }

    return savedPath;
  }

  Future<String> _saveExportedFile(File sourceFile) async {
    if (_isImageFile(sourceFile.path)) {
      final hasAccess = await Gal.hasAccess(toAlbum: true);
      final granted = hasAccess || await Gal.requestAccess(toAlbum: true);
      if (granted) {
        await Gal.putImage(sourceFile.path, album: _albumName);
        return 'Gallery / $_albumName';
      }
    }

    final directory = await _ensureImageUtilsFolder();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = sourceFile.uri.pathSegments.last;
    final savedPath = '${directory.path}/saved_${timestamp}_$fileName';
    final savedFile = await sourceFile.copy(savedPath);
    return savedFile.path;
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

  bool _isImageFile(String path) {
    final normalized = path.toLowerCase();
    return normalized.endsWith('.jpg') ||
        normalized.endsWith('.jpeg') ||
        normalized.endsWith('.png') ||
        normalized.endsWith('.gif') ||
        normalized.endsWith('.webp');
  }

  Future<img.Image?> _decodeImage(File file) async {
    final bytes = await file.readAsBytes();
    return img.decodeImage(bytes);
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
      CropPreset.landscape => 4 / 3,
      CropPreset.portrait => 3 / 4,
      CropPreset.widescreen => 16 / 9,
    };

    return _cropToAspectRatio(source, targetRatio);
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
