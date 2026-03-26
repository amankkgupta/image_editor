import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';

class ToolPlaceholder extends StatelessWidget {
  const ToolPlaceholder({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      alignment: Alignment.center,
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF475569),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class ProcessedImageRow extends StatelessWidget {
  const ProcessedImageRow({
    super.key,
    required this.item,
    required this.onSave,
    required this.onReplace,
    required this.onShare,
  });

  final ProcessedImageItem item;
  final VoidCallback onSave;
  final VoidCallback onReplace;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final convertedExtension = item.processedFilePath.split('.').last;
    final convertedFileName = item.sourceFiles.length > 1
        ? '${item.sourceFiles.length}_images.$convertedExtension'
        : _buildConvertedFileName(item.originalFile.path, convertedExtension);

    String formatBytes(int bytes) {
      if (bytes >= 1024 * 1024) {
        return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
      }
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: item.previewBytes == null
                    ? Container(
                        width: 88,
                        height: 88,
                        color: const Color(0xFFF1F5F9),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 36,
                          color: Color(0xFF475569),
                        ),
                      )
                    : Image.memory(
                        item.previewBytes!,
                        width: 88,
                        height: 88,
                        fit: BoxFit.cover,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      convertedFileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Original: ${formatBytes(item.originalSizeBytes)}'),
                    Text('Processed: ${formatBytes(item.processedSizeBytes)}'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onSave,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Save'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    minimumSize: const Size(double.infinity, 44),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onReplace,
                  icon: const Icon(Icons.sync_alt_outlined, size: 18),
                  label: const Text('Replace'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    minimumSize: const Size(double.infinity, 44),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    minimumSize: const Size(double.infinity, 44),
                  ),
                ),
              ),
            ],
          ),
          if (item.savedCopyPath != null) ...[
            const SizedBox(height: 8),
            Text(
              'Saved to: ${item.savedCopyPath!}',
              style: const TextStyle(
                color: Color(0xFF0F766E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (item.replacedOriginal) ...[
            const SizedBox(height: 8),
            const Text(
              'Original file deleted and processed copy saved.',
              style: TextStyle(
                color: Color(0xFF0F766E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _buildConvertedFileName(String originalPath, String convertedExtension) {
    final fileNameParts = originalPath.split('/').last.split('.');
    final baseName = fileNameParts.length > 1
        ? fileNameParts.sublist(0, fileNameParts.length - 1).join('.')
        : fileNameParts.first;
    return '$baseName.$convertedExtension';
  }
}
