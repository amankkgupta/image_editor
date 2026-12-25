import 'package:imageeditor/src/core/storage/processing_file.dart';

class ProcessedImageItem {
  const ProcessedImageItem({
    required this.originalFile,
    required this.sourceFiles,
    required this.originalSizeBytes,
    required this.processedFilePath,
    required this.processedSizeBytes,
    required this.outputFormat,
    this.fileName,
    this.dimensions,
    this.savedCopyPath,
  });

  final File originalFile;
  final List<File> sourceFiles;
  final int originalSizeBytes;
  final String processedFilePath;
  final int processedSizeBytes;
  final String outputFormat;
  final String? fileName;
  final ({int width, int height})? dimensions;
  final String? savedCopyPath;

  ProcessedImageItem copyWith({
    File? originalFile,
    List<File>? sourceFiles,
    int? originalSizeBytes,
    String? processedFilePath,
    int? processedSizeBytes,
    String? outputFormat,
    String? savedCopyPath,
  }) {
    return ProcessedImageItem(
      originalFile: originalFile ?? this.originalFile,
      sourceFiles: sourceFiles ?? this.sourceFiles,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      processedFilePath: processedFilePath ?? this.processedFilePath,
      processedSizeBytes: processedSizeBytes ?? this.processedSizeBytes,
      outputFormat: outputFormat ?? this.outputFormat,
      fileName: fileName,
      dimensions: dimensions,
      savedCopyPath: savedCopyPath ?? this.savedCopyPath,
    );
  }
}
