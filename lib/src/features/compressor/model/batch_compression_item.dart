import 'dart:io';
import 'dart:typed_data';

class BatchCompressionItem {
  const BatchCompressionItem({
    required this.originalFile,
    required this.originalSizeBytes,
    this.compressedBytes,
    this.compressedSizeBytes,
    this.compressedFilePath,
    this.savedCopyPath,
  });

  final File originalFile;
  final int originalSizeBytes;
  final Uint8List? compressedBytes;
  final int? compressedSizeBytes;
  final String? compressedFilePath;
  final String? savedCopyPath;

  BatchCompressionItem copyWith({
    File? originalFile,
    int? originalSizeBytes,
    Uint8List? compressedBytes,
    int? compressedSizeBytes,
    String? compressedFilePath,
    String? savedCopyPath,
    bool clearSavedCopyPath = false,
  }) {
    return BatchCompressionItem(
      originalFile: originalFile ?? this.originalFile,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      compressedBytes: compressedBytes ?? this.compressedBytes,
      compressedSizeBytes: compressedSizeBytes ?? this.compressedSizeBytes,
      compressedFilePath: compressedFilePath ?? this.compressedFilePath,
      savedCopyPath: clearSavedCopyPath
          ? null
          : savedCopyPath ?? this.savedCopyPath,
    );
  }
}
