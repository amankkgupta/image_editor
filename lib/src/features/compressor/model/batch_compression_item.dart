import 'dart:io';

class BatchCompressionItem {
  const BatchCompressionItem({
    required this.originalFile,
    required this.originalSizeBytes,
    this.compressedSizeBytes,
    this.compressedFilePath,
    this.savedCopyPath,
  });

  final File originalFile;
  final int originalSizeBytes;
  final int? compressedSizeBytes;
  final String? compressedFilePath;
  final String? savedCopyPath;

  BatchCompressionItem copyWith({
    File? originalFile,
    int? originalSizeBytes,
    int? compressedSizeBytes,
    String? compressedFilePath,
    String? savedCopyPath,
    bool clearSavedCopyPath = false,
  }) {
    return BatchCompressionItem(
      originalFile: originalFile ?? this.originalFile,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      compressedSizeBytes: compressedSizeBytes ?? this.compressedSizeBytes,
      compressedFilePath: compressedFilePath ?? this.compressedFilePath,
      savedCopyPath: clearSavedCopyPath
          ? null
          : savedCopyPath ?? this.savedCopyPath,
    );
  }
}
