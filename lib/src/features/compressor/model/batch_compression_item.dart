import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:imageeditor/src/features/compressor/model/compression_result.dart';

class BatchCompressionItem {
  const BatchCompressionItem({
    required this.originalFile,
    required this.originalSizeBytes,
    this.result,
    this.savedCopyPath,
  });

  final File originalFile;
  final int originalSizeBytes;
  final CompressionResult? result;
  final String? savedCopyPath;

  String? get compressedFilePath => result?.savedFilePath;

  BatchCompressionItem copyWith({
    CompressionResult? result,
    String? savedCopyPath,
  }) {
    return BatchCompressionItem(
      originalFile: originalFile,
      originalSizeBytes: originalSizeBytes,
      result: result ?? this.result,
      savedCopyPath: result == null
          ? savedCopyPath ?? this.savedCopyPath
          : savedCopyPath,
    );
  }
}
