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
import 'package:imageeditor/src/features/image_tools/service/raster_format.dart';

import 'compression_processing.dart';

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
    final reference = await _readPreview(source);
    final format = reference?.format;
    final extension = _sourceExtension(source, format);
    if (reference == null || format == null || reference.animated) {
      final dimensions =
          reference?.dimensions ?? (await _readNativeInfo(source))?.dimensions;
      if (dimensions == null) return null;
      return _keepOriginal(source, originalBytes, extension, dimensions);
    }

    final originalDimensions = reference.dimensions;
    final adjustableQuality = format == RasterFormat.jpeg;
    var useNative = adjustableQuality && !reference.hasMirroredOrientation;
    File? bestFile;
    (int, int)? bestDimensions;
    var bestBytes = originalBytes;
    var quality = 80;
    (int, int)? resizeTo;
    var firstPassed = false;
    var completed = false;
    try {
      final maxAttempts = adjustableQuality ? 3 : 2;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        final candidate = await workspace.allocate('compressed', extension);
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
          final expectedDimensions = resizeTo ?? originalDimensions;
          final passed =
              evaluation != null &&
              _matchesDimensions(
                evaluation.dimensions,
                expectedDimensions,
                resizeTo != null,
              ) &&
              evaluation.format == format &&
              evaluation.quality.passes;

          if (passed && bytes < bestBytes) {
            await workspace.discard(bestFile?.path);
            bestFile = candidate;
            bestBytes = bytes;
            bestDimensions = evaluation.dimensions;
          }

          if (!adjustableQuality) {
            if (attempt > 0 || bestBytes * 2 <= originalBytes) break;
            resizeTo = _smartResizeDimensions(originalDimensions);
            if (resizeTo == null) break;
          } else if (attempt == 0) {
            firstPassed = passed;
            quality = passed ? 65 : 90;
          } else if (attempt == 1) {
            if (bestBytes * 2 > originalBytes) {
              resizeTo = _smartResizeDimensions(originalDimensions);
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
        return await _keepOriginal(
          source,
          originalBytes,
          extension,
          originalDimensions,
        );
      }
      completed = true;
      return CompressionResult(
        savedFilePath: winner.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: bestBytes,
        outputExtension: extension,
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
      return _copyWithinTarget(source, originalBytes);
    }

    final pending = await workspace.allocate('compressed', 'tmp');
    File? output;
    var succeeded = false;
    try {
      final result = await _runTargetEncoder((
        input: source.path,
        output: pending.path,
        targetBytes: targetBytes,
      ));
      if (result == null) return null;
      final size = await pending.length();
      if (size == 0 || size > targetBytes) return null;

      final extension = _sourceExtension(source, result.format);
      output = await workspace.allocate('compressed', extension);
      await pending.rename(output.path);
      succeeded = true;
      return CompressionResult(
        savedFilePath: output.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: size,
        outputExtension: extension,
        originalDimensions: result.originalDimensions,
        outputDimensions: result.outputDimensions,
        targetSizeQuality: result.quality,
      );
    } finally {
      await workspace.discard(pending.path);
      if (!succeeded) await workspace.discard(output?.path);
    }
  }

  Future<CompressionResult?> _copyWithinTarget(
    File source,
    int originalBytes,
  ) async {
    final info = await _readInfo(source);
    final dimensions =
        info?.dimensions ?? (await _readNativeInfo(source))?.dimensions;
    if (dimensions == null) return null;
    return _keepOriginal(
      source,
      originalBytes,
      _sourceExtension(source, info?.format),
      dimensions,
    );
  }

  String _sourceExtension(File source, RasterFormat? format) =>
      format?.extensionFor(source.uri.pathSegments.last) ??
      ImageWorkspace.extensionOf(source.path);

  Future<CompressionResult?> _keepOriginal(
    File source,
    int originalBytes,
    String extension,
    (int, int) dimensions,
  ) async {
    final matchesName = source.uri.pathSegments.last.toLowerCase().endsWith(
      '.$extension',
    );
    final output = matchesName
        ? await workspace.stage(source, 'original')
        : await workspace.allocate('original', extension);
    var succeeded = false;
    try {
      if (!matchesName) await source.copy(output.path);
      final size = await output.length();
      if (size != originalBytes) return null;
      succeeded = true;
      return CompressionResult(
        savedFilePath: output.path,
        originalSizeBytes: originalBytes,
        compressedSizeBytes: size,
        outputExtension: extension,
        originalDimensions: dimensions,
        outputDimensions: dimensions,
        keptOriginal: true,
      );
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }

  Future<CompressionInfo?> _readNativeInfo(File source) async {
    if (kIsWeb) return null;
    // The native codec can verify originals such as HEIC that Dart cannot read.
    final preview = await workspace.allocate('reference', 'jpg');
    try {
      if (!await _nativeEncode(source, preview, numberOfRetries: 1))
        return null;
      return await compute(readCompressionInfo, preview.path);
    } finally {
      await workspace.discard(preview.path);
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

  Future<CompressionInfo?> _readInfo(File source) async {
    if (!kIsWeb) return compute(readCompressionInfo, source.path);
    final response = await workspace.worker.run([
      'compressionInfo',
      source.readAsBytesSync(),
      'source',
    ]);
    if (response.length < 2) return null;
    return (
      dimensions: (response[1] as int, response[2] as int),
      format: response[3] == null
          ? null
          : RasterFormat.values[response[3] as int],
    );
  }

  Future<CompressionEvaluation?> _scorePreview(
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
      format: response[6] == null
          ? null
          : RasterFormat.values[response[6] as int],
    );
  }

  Future<bool> _runSmartEncoder(SmartCompressionRequest request) async {
    if (!kIsWeb) return compute(encodeSmartImage, request);
    final response = await workspace.worker.run([
      'smartImage',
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

  Future<TargetCompressionResult?> _runTargetEncoder(
    ({String input, String output, int targetBytes}) request,
  ) async {
    if (!kIsWeb) return compute(encodeTargetImage, request);
    final response = await workspace.worker.run([
      'targetImage',
      File(request.input).readAsBytesSync(),
      'source',
      request.targetBytes,
    ]);
    if (response.length < 2) return null;
    File(request.output).writeAsBytesSync(response[1] as Uint8List);
    return (
      originalDimensions: (response[2] as int, response[3] as int),
      outputDimensions: (response[4] as int, response[5] as int),
      quality: CompressionQuality(
        averageSsim: (response[6] as num).toDouble(),
        passingBlockFraction: (response[7] as num).toDouble(),
        meanRgbError: (response[8] as num).toDouble(),
      ),
      format: RasterFormat.values[response[9] as int],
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
