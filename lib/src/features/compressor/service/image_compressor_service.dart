import 'dart:io';
import 'dart:typed_data';

import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';
import 'package:path_provider/path_provider.dart';

class ImageCompressorService {
  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
    int? targetWidth,
    int? targetHeight,
    int? quality,
  }) async {
    final originalBytes = await imageFile.length();
    final bytes = switch (mode) {
      CompressionMode.auto => await _cleanMetadataOnly(imageFile.path),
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

    final savedFile = await _saveCompressedImage(bytes);

    return CompressionResult(
      bytes: bytes,
      savedFilePath: savedFile.path,
      originalSizeBytes: originalBytes,
      compressedSizeBytes: bytes.lengthInBytes,
    );
  }

  Future<String> saveCompressedCopy(String sourcePath) async {
    final sourceFile = File(sourcePath);
    final directory =
        await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/compressed_copy_$timestamp.jpg';
    final savedFile = await sourceFile.copy(path);
    return savedFile.path;
  }

  Future<String> replaceOriginalImage({
    required String compressedPath,
    required String originalPath,
  }) async {
    final compressedFile = File(compressedPath);
    final originalFile = File(originalPath);
    final directory =
        await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final originalName = originalFile.uri.pathSegments.last;
    final replacementPath = '${directory.path}/replaced_${timestamp}_$originalName';

    if (await originalFile.exists()) {
      await originalFile.delete();
    }

    final replacedFile = await compressedFile.copy(replacementPath);
    return replacedFile.path;
  }

  Future<File> _saveCompressedImage(Uint8List bytes) async {
    final directory = await getApplicationDocumentsDirectory();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final path = '${directory.path}/compressed_$timestamp.jpg';
    final file = File(path);
    return file.writeAsBytes(bytes, flush: true);
  }

  Future<Uint8List?> _cleanMetadataOnly(String path) {
    return FlutterImageCompress.compressWithFile(
      path,
      quality: 100,
      keepExif: false,
      autoCorrectionAngle: true,
    );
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
}
