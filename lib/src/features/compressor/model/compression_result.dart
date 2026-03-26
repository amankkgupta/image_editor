import 'dart:typed_data';

class CompressionResult {
  const CompressionResult({
    required this.bytes,
    required this.savedFilePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
  });

  final Uint8List bytes;
  final String savedFilePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
}
