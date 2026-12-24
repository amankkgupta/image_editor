class CompressionResult {
  const CompressionResult({
    required this.savedFilePath,
    required this.originalSizeBytes,
    required this.compressedSizeBytes,
    required this.outputExtension,
  });

  final String savedFilePath;
  final int originalSizeBytes;
  final int compressedSizeBytes;
  final String outputExtension;
}
