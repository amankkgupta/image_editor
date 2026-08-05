import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saver_gallery/saver_gallery.dart';

class ImageCompressorService {
  static const _albumName = PublicFileSaver.albumName;

  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
    int? targetWidth,
    int? targetHeight,
    int? quality,
  }) async {
    final originalBytes = await imageFile.length();
    final outputExtension = switch (mode) {
      CompressionMode.auto => _normalizedExtension(imageFile.path),
      CompressionMode.targetSize ||
      CompressionMode.resolution ||
      CompressionMode.quality => 'jpg',
    };
    final bytes = switch (mode) {
      CompressionMode.auto => await _cleanMetadataOnly(
          imageFile: imageFile,
          originalSizeBytes: originalBytes,
        ),
      CompressionMode.targetSize => await _compressToTargetSize(
          path: imageFile.path,
          targetBytes: targetBytes!,
        ),
      CompressionMode.resolution => await _compressToResolution(
          path: imageFile.path,
          targetWidth: targetWidth!,
          targetHeight: targetHeight!,
        ),
      CompressionMode.quality => await _compressByQuality(
          path: imageFile.path,
          quality: quality!,
        ),
    };

    if (bytes == null) {
      return null;
    }

    final savedFile = await _saveCompressedImage(
      bytes: bytes,
      extension: outputExtension,
    );

    return CompressionResult(
      bytes: bytes,
      savedFilePath: savedFile.path,
      originalSizeBytes: originalBytes,
      compressedSizeBytes: bytes.lengthInBytes,
      outputExtension: outputExtension,
    );
  }

  Future<String> saveCompressedCopy(String sourcePath) async {
    final sourceFile = File(sourcePath);
    return _saveExportedImage(sourceFile);
  }

  Future<File> _saveCompressedImage({
    required Uint8List bytes,
    required String extension,
  }) async {
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/compressed_$timestamp.$extension';
    final file = File(path);
    return file.writeAsBytes(bytes, flush: true);
  }

  Future<String> _saveExportedImage(File sourceFile) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final extension = _normalizedExtension(sourceFile.path);
    final fileName = 'compressed_copy_$timestamp.$extension';

    try {
      final result = await SaverGallery.saveFile(
        filePath: sourceFile.path,
        fileName: fileName,
        androidRelativePath: 'Pictures/$_albumName',
        skipIfExists: false,
      );
      if (_saveSucceeded(result)) {
        return 'Saved to Pictures/$_albumName';
      }
    } catch (_) {
      // Fall back to public Downloads when gallery save fails.
    }

    try {
      await PublicFileSaver.saveToDownloads(
        sourceFile: sourceFile,
        fileName: fileName,
      );
      return 'Saved to Downloads/$_albumName';
    } catch (_) {
      final directory =
          await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final imageUtilsDirectory = Directory('${directory.path}/$_albumName');
      if (!await imageUtilsDirectory.exists()) {
        await imageUtilsDirectory.create(recursive: true);
      }

      final path = '${imageUtilsDirectory.path}/$fileName';
      final savedFile = await sourceFile.copy(path);
      return savedFile.path;
    }
  }

  Future<Uint8List?> _cleanMetadataOnly({
    required File imageFile,
    required int originalSizeBytes,
  }) async {
    final format = _compressFormatForPath(imageFile.path);
    final cleanedBytes = await FlutterImageCompress.compressWithFile(
      imageFile.path,
      quality: 100,
      format: format,
      keepExif: false,
      autoCorrectionAngle: true,
    );

    if (cleanedBytes == null || cleanedBytes.isEmpty) {
      return null;
    }

    if (cleanedBytes.lengthInBytes > originalSizeBytes) {
      return imageFile.readAsBytes();
    }

    return cleanedBytes;
  }

  Future<Uint8List?> _compressToTargetSize({
    required String path,
    required int targetBytes,
  }) async {
    Uint8List? bestResult;
    var quality = 95;
    var minWidth = 2400;
    var minHeight = 2400;

    for (var attempt = 0; attempt < 12; attempt++) {
      final result = await FlutterImageCompress.compressWithFile(
        path,
        quality: quality,
        minWidth: minWidth,
        minHeight: minHeight,
        format: CompressFormat.jpeg,
        keepExif: false,
        autoCorrectionAngle: true,
      );

      if (result == null || result.isEmpty) {
        continue;
      }

      bestResult = result;

      if (result.lengthInBytes <= targetBytes) {
        return result;
      }

      if (quality > 35) {
        quality -= 10;
      } else {
        minWidth = (minWidth * 0.85).round().clamp(320, 2400);
        minHeight = (minHeight * 0.85).round().clamp(320, 2400);
      }
    }

    return bestResult;
  }

  Future<Uint8List?> _compressToResolution({
    required String path,
    required int targetWidth,
    required int targetHeight,
  }) {
    return FlutterImageCompress.compressWithFile(
      path,
      quality: 95,
      minWidth: targetWidth,
      minHeight: targetHeight,
      format: CompressFormat.jpeg,
      keepExif: false,
      autoCorrectionAngle: true,
    );
  }

  Future<Uint8List?> _compressByQuality({
    required String path,
    required int quality,
  }) {
    return FlutterImageCompress.compressWithFile(
      path,
      quality: quality,
      format: CompressFormat.jpeg,
      keepExif: false,
      autoCorrectionAngle: true,
    );
  }

  String _normalizedExtension(String path) {
    final fileName = path.split('/').last;
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex == -1 || dotIndex == fileName.length - 1) {
      return 'jpg';
    }

    final extension = fileName.substring(dotIndex + 1).toLowerCase();
    return switch (extension) {
      'jpeg' => 'jpg',
      'jpg' || 'png' || 'webp' || 'heic' || 'heif' => extension,
      _ => 'jpg',
    };
  }

  CompressFormat _compressFormatForPath(String path) {
    return switch (_normalizedExtension(path)) {
      'png' => CompressFormat.png,
      'heic' || 'heif' => CompressFormat.heic,
      'webp' => CompressFormat.webp,
      _ => CompressFormat.jpeg,
    };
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
}
