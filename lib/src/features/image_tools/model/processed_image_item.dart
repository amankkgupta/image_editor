import 'dart:io';
import 'dart:typed_data';

class ProcessedImageItem {
  const ProcessedImageItem({
    required this.originalFile,
    required this.sourceFiles,
    required this.originalSizeBytes,
    required this.processedBytes,
    required this.previewBytes,
    required this.processedFilePath,
    required this.processedSizeBytes,
    required this.outputFormat,
    this.savedCopyPath,
  });

  final File originalFile;
  final List<File> sourceFiles;
  final int originalSizeBytes;
  final Uint8List processedBytes;
  final Uint8List? previewBytes;
  final String processedFilePath;
  final int processedSizeBytes;
  final String outputFormat;
  final String? savedCopyPath;

  ProcessedImageItem copyWith({
    File? originalFile,
    List<File>? sourceFiles,
    int? originalSizeBytes,
    Uint8List? processedBytes,
    Uint8List? previewBytes,
    String? processedFilePath,
    int? processedSizeBytes,
    String? outputFormat,
    String? savedCopyPath,
  }) {
    return ProcessedImageItem(
      originalFile: originalFile ?? this.originalFile,
      sourceFiles: sourceFiles ?? this.sourceFiles,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      processedBytes: processedBytes ?? this.processedBytes,
      previewBytes: previewBytes ?? this.previewBytes,
      processedFilePath: processedFilePath ?? this.processedFilePath,
      processedSizeBytes: processedSizeBytes ?? this.processedSizeBytes,
      outputFormat: outputFormat ?? this.outputFormat,
      savedCopyPath: savedCopyPath ?? this.savedCopyPath,
    );
  }
}
