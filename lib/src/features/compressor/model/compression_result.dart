import 'package:imageeditor/src/features/compressor/model/compression_quality.dart';

class CompressionResult {
  const CompressionResult({
    required this.savedFilePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.outputExtension,
    this.originalDimensions,
    this.outputDimensions,
    this.keptOriginal = false,
    this.targetSizeQuality,
  });

  final String savedFilePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final String outputExtension;
  final (int, int)? originalDimensions;
  final (int, int)? outputDimensions;
  final bool keptOriginal;
  final CompressionQuality? targetSizeQuality;
}
