import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';
import 'package:imageeditor/src/features/compressor/service/compression_quality.dart';
import 'jpeg_processing.dart';

class ImageCompressorService {
  ImageCompressorService({ImageWorkspace? workspace})
    : workspace = workspace ?? ImageWorkspace();

  final ImageWorkspace workspace;

  // Constraints at least as large as the input preserve the source dimensions.
  static const _originalDimension = 65535;
  static const _smartResizeEdge = 1280;

  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
  }) async {
    if (mode == CompressionMode.targetSize &&
        (targetBytes == null || targetBytes <= 0)) {
      return null;
    }
    final originalBytes = await imageFile.length();
    if (originalBytes == 0) return null;
    return switch (mode) {
      CompressionMode.smart => _compressSmart(imageFile, originalBytes),
      CompressionMode.targetSize => _compressTargetSize(
        imageFile,
        originalBytes,
        targetBytes!,
      ),
    };
  }

  Future<CompressionResult?> _compressSmart(
    File source,
    int originalBytes,
  ) async {
    var reference = await _readPreview(source);
    var originalDimensions = reference?.dimensions;
    // Dart cannot decode some platform-supported originals, such as HEIC.
    // Make a small, upright reference through the native codec for those files.
    if (reference == null) {
      reference = await _readNativeReference(
        source,
        readCompressionPreview,
        dimensions: (compressionPreviewEdge, compressionPreviewEdge),
      );
      if (reference == null) return null;
    }

    // The Dart encoder composites alpha on white, matching the reference.
    var useNative = !reference.hasAlpha && !reference.hasMirroredOrientation;
    File? bestFile;
    (int, int)? bestDimensions;
    var bestBytes = originalBytes;
    var quality = 80;
    (int, int)? resizeTo;
    var firstPassed = false;
    var completed = false;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final candidate = await workspace.allocate('compressed', 'jpg');
        try {
          if (useNative) {
            useNative = await _nativeEncode(
              source,
              candidate,
              quality: quality,
              dimensions: resizeTo,
              numberOfRetries: 1,
            );
          }
          final encoded =
              useNative ||
              await _runSmartEncoder((
                input: source.path,
                output: candidate.path,
                quality: quality,
                dimensions: resizeTo,
              ));
          final bytes = encoded ? await candidate.length() : 0;
          final evaluation = bytes > 0
              ? await _scorePreview((
                  reference: reference,
                  candidatePath: candidate.path,
                ))
              : null;
          if (resizeTo == null) originalDimensions ??= evaluation?.dimensions;
          final expectedDimensions = resizeTo ?? originalDimensions;
          final passed =
              evaluation != null &&
              expectedDimensions != null &&
              _matchesDimensions(
                evaluation.dimensions,
                expectedDimensions,
                resizeTo != null,
              ) &&
              evaluation.quality.passes;

          if (passed && bytes < bestBytes) {
            await workspace.discard(bestFile?.path);
            bestFile = candidate;
            bestBytes = bytes;
            bestDimensions = evaluation.dimensions;
          }

          if (attempt == 0) {
            firstPassed = passed;
            quality = passed ? 65 : 90;
          } else if (attempt == 1) {
            final dimensions = originalDimensions;
            if (dimensions != null && bestBytes * 2 > originalBytes) {
              resizeTo = _smartResizeDimensions(dimensions);
            }
            quality = switch ((resizeTo != null, firstPassed, passed)) {
              (true, _, _) => 80,
              (false, true, true) => 55,
              (false, true, false) => 72,
              (false, false, true) => 85,
              (false, false, false) => 95,
            };
          }
        } finally {
          if (bestFile != candidate) await workspace.discard(candidate.path);
        }
      }

      final winner = bestFile;
      if (winner == null) {
        final original = await workspace.stage(source, 'original');
        completed = true;
        return CompressionResult(
          savedFilePath: original.path,
          originalSizeBytes: originalBytes,
          compressedSizeBytes: originalBytes,
          outputExtension: ImageWorkspace.extensionOf(original.path),
          originalDimensions: originalDimensions,
          outputDimensions: originalDimensions,
          keptOriginal: true,
        );
      }
      completed = true;
      return CompressionResult(
        savedFilePath: winner.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: bestBytes,
        outputExtension: 'jpg',
        originalDimensions: originalDimensions,
        outputDimensions: bestDimensions,
      );
    } finally {
      if (!completed) await workspace.discard(bestFile?.path);
    }
  }

  (int, int)? _smartResizeDimensions((int, int) dimensions) {
    final (width, height) = dimensions;
    final longestEdge = math.max(width, height);
    if (longestEdge <= _smartResizeEdge) return null;
    final scale = _smartResizeEdge / longestEdge;
    return (
      math.max(1, (width * scale).round()),
      math.max(1, (height * scale).round()),
    );
  }

  bool _matchesDimensions(
    (int, int) actual,
    (int, int) expected,
    bool resized,
  ) {
    if (!resized) return actual == expected;
    // Platform encoders round the scaled dimensions differently.
    return (actual.$1 - expected.$1).abs() <= 1 &&
        (actual.$2 - expected.$2).abs() <= 1;
  }

  Future<CompressionResult?> _compressTargetSize(
    File source,
    int originalBytes,
    int targetBytes,
  ) async {
    if (originalBytes <= targetBytes) {
      return _copyWithinTarget(source, originalBytes, targetBytes);
    }

    final output = await workspace.allocate('compressed', 'jpg');
    var succeeded = false;
    try {
      var result = await _runTargetEncoder((
        input: source.path,
        output: output.path,
        targetBytes: targetBytes,
      ));
      if (result.outcome == JpegOutcome.unsupported) {
        final nativeFile = await workspace.allocate('native_input', 'jpg');
        try {
          if (!await _nativeEncode(source, nativeFile, numberOfRetries: 1)) {
            return null;
          }
          result = await _runTargetEncoder((
            input: nativeFile.path,
            output: output.path,
            targetBytes: targetBytes,
          ));
        } finally {
          await workspace.discard(nativeFile.path);
        }
      }
      if (result.outcome != JpegOutcome.success) return null;
      final size = await output.length();
      if (size == 0 || size > targetBytes) return null;

      succeeded = true;
      return CompressionResult(
        savedFilePath: output.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: size,
        outputExtension: 'jpg',
        originalDimensions: result.originalDimensions,
        outputDimensions: result.outputDimensions,
        targetSizeQuality: result.quality,
      );
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }

  Future<CompressionResult?> _copyWithinTarget(
    File source,
    int originalBytes,
    int targetBytes,
  ) async {
    final output = await workspace.stage(source, 'original');
    var succeeded = false;
    try {
      final size = await output.length();
      if (size != originalBytes || size > targetBytes) return null;

      final dimensions =
          await _readDimensions(output) ??
          // Keep the native reference at source dimensions for the result label.
          await _readNativeReference(
            output,
            readCompressionDimensions,
            numberOfRetries: 1,
          );
      if (dimensions == null) return null;

      succeeded = true;
      return CompressionResult(
        savedFilePath: output.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: size,
        outputExtension: ImageWorkspace.extensionOf(output.path),
        originalDimensions: dimensions,
        outputDimensions: dimensions,
        keptOriginal: true,
      );
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }

  Future<T?> _readNativeReference<T>(
    File source,
    T? Function(String) read, {
    (int, int)? dimensions,
    int numberOfRetries = 5,
  }) async {
    final previewFile = await workspace.allocate('reference', 'jpg');
    try {
      if (!await _nativeEncode(
        source,
        previewFile,
        dimensions: dimensions,
        numberOfRetries: numberOfRetries,
      )) {
        return null;
      }
      return await compute(read, previewFile.path);
    } finally {
      await workspace.discard(previewFile.path);
    }
  }

  Future<CompressionPreview?> _readPreview(File source) async {
    if (!kIsWeb) return compute(readCompressionPreview, source.path);
    final response = await workspace.worker.run([
      'compressionPreview',
      source.readAsBytesSync(),
      'source',
    ]);
    if (response.length < 2) return null;
    return decodeCompressionPreview((response[1] as List).cast<Object?>());
  }

  Future<(int, int)?> _readDimensions(File source) async {
    if (!kIsWeb) return compute(readCompressionDimensions, source.path);
    final response = await workspace.worker.run([
      'compressionDimensions',
      source.readAsBytesSync(),
      'source',
    ]);
    if (response.length < 2) return null;
    return (response[1] as int, response[2] as int);
  }

  Future<({CompressionQuality quality, (int, int) dimensions})?> _scorePreview(
    QualityComparison request,
  ) async {
    if (!kIsWeb) return compute(evaluateCompression, request);
    final response = await workspace.worker.run([
      'scoreCompression',
      File(request.candidatePath).readAsBytesSync(),
      'candidate',
      encodeCompressionPreview(request.reference),
    ]);
    if (response.length < 2) return null;
    return (
      dimensions: (response[1] as int, response[2] as int),
      quality: CompressionQuality(
        averageSsim: (response[3] as num).toDouble(),
        passingBlockFraction: (response[4] as num).toDouble(),
        meanRgbError: (response[5] as num).toDouble(),
      ),
    );
  }

  Future<bool> _runSmartEncoder(SmartJpegRequest request) async {
    if (!kIsWeb) return compute(encodeSmartJpeg, request);
    final response = await workspace.worker.run([
      'smartJpeg',
      File(request.input).readAsBytesSync(),
      'source',
      request.quality,
      request.dimensions?.$1,
      request.dimensions?.$2,
    ]);
    if (response.length < 2) return false;
    File(request.output).writeAsBytesSync(response[1] as Uint8List);
    return true;
  }

  Future<TargetJpegResult> _runTargetEncoder(
    ({String input, String output, int targetBytes}) request,
  ) async {
    if (!kIsWeb) return compute(encodeTargetJpeg, request);
    final response = await workspace.worker.run([
      'targetJpeg',
      File(request.input).readAsBytesSync(),
      'source',
      request.targetBytes,
    ]);
    if (response.length < 2) {
      return (
        outcome: JpegOutcome.impossible,
        originalDimensions: null,
        outputDimensions: null,
        quality: null,
      );
    }
    File(request.output).writeAsBytesSync(response[1] as Uint8List);
    return (
      outcome: JpegOutcome.success,
      originalDimensions: (response[2] as int, response[3] as int),
      outputDimensions: (response[4] as int, response[5] as int),
      quality: CompressionQuality(
        averageSsim: (response[6] as num).toDouble(),
        passingBlockFraction: (response[7] as num).toDouble(),
        meanRgbError: (response[8] as num).toDouble(),
      ),
    );
  }

  Future<bool> _nativeEncode(
    File source,
    File target, {
    int quality = 100,
    (int, int)? dimensions,
    int numberOfRetries = 5,
  }) async {
    if (kIsWeb) return false;
    try {
      final encoded = await FlutterImageCompress.compressAndGetFile(
        source.path,
        target.path,
        quality: quality,
        minWidth: dimensions?.$1 ?? _originalDimension,
        minHeight: dimensions?.$2 ?? _originalDimension,
        format: CompressFormat.jpeg,
        keepExif: false,
        autoCorrectionAngle: true,
        numberOfRetries: numberOfRetries,
      );
      return encoded != null &&
          await target.exists() &&
          await target.length() > 0;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on CompressError {
      return false;
    } on UnsupportedError {
      return false;
    }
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
