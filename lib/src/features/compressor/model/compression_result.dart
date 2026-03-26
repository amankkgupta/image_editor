import 'dart:typed_data';

class CompressionResult {
  const CompressionResult({
    required this.bytes,
    required this.savedFilePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.outputExtension,
  });

  final Uint8List bytes;
  final String savedFilePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final String outputExtension;
}
