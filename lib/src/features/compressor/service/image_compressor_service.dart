import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';

class ImageCompressorService {
  ImageCompressorService({ImageWorkspace? workspace})
    : workspace = workspace ?? ImageWorkspace();

  final ImageWorkspace workspace;

  // The native encoder preserves the source dimensions when both constraints
  // are at least as large as the image (JPEG's maximum dimension is 65535).
  static const _originalDimension = 65535;

  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
    int? targetWidth,
    int? targetHeight,
    int? quality,
  }) async {
    if (mode == CompressionMode.targetSize &&
        (targetBytes == null || targetBytes <= 0)) {
      return null;
    }
    if (mode == CompressionMode.resolution &&
        !isValidOutputSize(targetWidth, targetHeight)) {
      return null;
    }
    if (mode == CompressionMode.quality &&
        (quality == null || quality < 1 || quality > 100)) {
      return null;
    }

    final originalBytes = await imageFile.length();
    final extension = ImageWorkspace.extensionOf(imageFile.path);
    final format = mode == CompressionMode.auto
        ? switch (extension) {
            'png' => CompressFormat.png,
            'webp' => CompressFormat.webp,
            'heic' || 'heif' => CompressFormat.heic,
            _ => CompressFormat.jpeg,
          }
        : CompressFormat.jpeg;
    final outputExtension = switch (format) {
      CompressFormat.png => 'png',
      CompressFormat.webp => 'webp',
      CompressFormat.heic => 'heic',
      CompressFormat.jpeg => 'jpg',
    };
    final output = await workspace.allocate('compressed', outputExtension);
    var succeeded = false;
    try {
      if (mode == CompressionMode.auto) {
        if (!await _nativeEncode(imageFile, output, format)) return null;
        // Reuse a matching original file without loading its full contents into Dart.
        if (await output.length() > originalBytes &&
            (extension == outputExtension ||
                (extension == 'jpeg' && outputExtension == 'jpg'))) {
          await imageFile.copy(output.path);
        }
      } else {
        var request = (
          input: imageFile.path,
          output: output.path,
          mode: mode,
          targetBytes: targetBytes,
          width: targetWidth,
          height: targetHeight,
          quality: quality,
        );
        var result = await compute(_encodeJpeg, request);
        if (result == _JpegOutcome.unsupported) {
          // For platform-only formats such as HEIC, stage a native JPEG on disk.
          final nativeFile = await workspace.allocate('native_input', 'jpg');
          try {
            if (!await _nativeEncode(
              imageFile,
              nativeFile,
              CompressFormat.jpeg,
            )) {
              return null;
            }
            request = (
              input: nativeFile.path,
              output: output.path,
              mode: mode,
              targetBytes: targetBytes,
              width: targetWidth,
              height: targetHeight,
              quality: quality,
            );
            result = await compute(_encodeJpeg, request);
          } finally {
            await workspace.discard(nativeFile.path);
          }
        }
        if (result != _JpegOutcome.success) return null;
      }
      final size = await output.length();
      if (size == 0 ||
          (mode == CompressionMode.targetSize && size > targetBytes!)) {
        return null;
      }
      succeeded = true;
      return CompressionResult(
        savedFilePath: output.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: size,
        outputExtension: outputExtension,
      );
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }

  Future<bool> _nativeEncode(
    File source,
    File target,
    CompressFormat format,
  ) async {
    final encoded = await FlutterImageCompress.compressAndGetFile(
      source.path,
      target.path,
      quality: 100,
      minWidth: _originalDimension,
      minHeight: _originalDimension,
      format: format,
      keepExif: false,
      autoCorrectionAngle: true,
    );
    return encoded != null &&
        await target.exists() &&
        await target.length() > 0;
  }

  Future<String> saveCompressedCopy(String sourcePath) {
    return PublicFileSaver.saveCopy(
      sourceFile: File(sourcePath),
      fileName: ImageWorkspace.uniqueName(
        'compressed_copy',
        ImageWorkspace.extensionOf(sourcePath),
      ),
    );
  }
}

typedef _JpegRequest = ({
  String input,
  String output,
  CompressionMode mode,
  int? targetBytes,
  int? width,
  int? height,
  int? quality,
});

enum _JpegOutcome { unsupported, impossible, success }

/// Runs decoding, resizing and repeated JPEG encoding in a worker isolate.
_JpegOutcome _encodeJpeg(_JpegRequest request) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(File(request.input).readAsBytesSync(), frame: 0);
  } catch (_) {
    return _JpegOutcome.unsupported;
  }
  if (decoded == null) return _JpegOutcome.unsupported;
  final image =
      decoded.exif.imageIfd.hasOrientation &&
          decoded.exif.imageIfd.orientation != 1
      ? img.bakeOrientation(decoded)
      : decoded;
  image.exif = img.ExifData();

  final bytes = switch (request.mode) {
    CompressionMode.targetSize => _fitTargetSize(image, request.targetBytes!),
    CompressionMode.resolution => _encodeImage(
      img.copyResize(
        image,
        width: request.width!,
        height: request.height!,
        interpolation: img.Interpolation.average,
      ),
      95,
    ),
    CompressionMode.quality => _encodeImage(image, request.quality!),
    CompressionMode.auto => throw StateError(
      'Maximum quality uses the native encoder',
    ),
  };
  if (bytes == null || bytes.isEmpty) return _JpegOutcome.impossible;
  File(request.output).writeAsBytesSync(bytes, flush: true);
  return _JpegOutcome.success;
}

Uint8List _encodeImage(img.Image image, int quality) {
  return img.encodeJpg(image, quality: quality, chroma: img.JpegChroma.yuv420);
}

Uint8List? _fitTargetSize(img.Image original, int targetBytes) {
  var image = original;
  const minimumQuality = 35;
  const maximumQuality = 95;
  final encoder = img.JpegEncoder();
  Uint8List encode(img.Image image, int quality) {
    encoder.setQuality(quality);
    return encoder.encode(image, chroma: img.JpegChroma.yuv420);
  }

  while (true) {
    // When even low quality exceeds the budget, skip an expensive high-quality
    // encode at a resolution that needs to be reduced anyway.
    final lowQuality = encode(image, minimumQuality);
    if (lowQuality.lengthInBytes <= targetBytes) {
      final highQuality = encode(image, maximumQuality);
      if (highQuality.lengthInBytes <= targetBytes) return highQuality;
      // Find the highest quality that meets the size budget at this resolution.
      var best = lowQuality;
      var low = minimumQuality + 1;
      var high = maximumQuality - 1;
      while (low <= high) {
        final quality = (low + high) ~/ 2;
        final candidate = encode(image, quality);
        if (candidate.lengthInBytes <= targetBytes) {
          best = candidate;
          low = quality + 1;
        } else {
          high = quality - 1;
        }
      }
      return best;
    }

    if (image.width == 1 && image.height == 1) {
      final smallest = encode(image, 1);
      return smallest.lengthInBytes <= targetBytes ? smallest : null;
    }

    // Estimate a smaller pixel area from the measured encoded size. The upper
    // scale limit guarantees that each iteration makes progress.
    final scale = (math.sqrt(targetBytes / lowQuality.lengthInBytes) * 0.9)
        .clamp(0.1, 0.8);
    final width = math.max(1, (image.width * scale).floor());
    final height = math.max(1, (image.height * scale).floor());
    image = img.copyResize(
      original,
      width: width,
      height: height,
      interpolation: img.Interpolation.average,
    );
  }
}
