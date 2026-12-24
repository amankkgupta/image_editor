import 'dart:io';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';

Widget imagePreviewError(
  BuildContext context,
  Object error,
  StackTrace? stackTrace,
) {
  return const Center(
    child: Icon(
      Icons.broken_image_outlined,
      semanticLabel: 'Unable to preview image',
    ),
  );
}

/// Displays a file at screen resolution instead of caching its full-size pixels.
/// The underlying file remains unchanged for processing, saving and sharing.
class ImageFilePreview extends StatelessWidget {
  const ImageFilePreview(
    this.file, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  final File file;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final pixelRatio = MediaQuery.devicePixelRatioOf(context);
        int decodeSize(double? dimension, double bound) {
          final logical = dimension ?? (bound.isFinite ? bound : 512);
          // Bound viewport previews as well as small list thumbnails.
          return (logical * pixelRatio).ceil().clamp(1, 2048);
        }

        return Image(
          image: ResizeImage(
            FileImage(file),
            width: decodeSize(width, constraints.maxWidth),
            height: decodeSize(height, constraints.maxHeight),
            policy: ResizeImagePolicy.fit,
          ),
          width: width,
          height: height,
          fit: fit,
          errorBuilder: imagePreviewError,
        );
      },
    );
  }
}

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
    required this.onShare,
    this.fileName,
  });

  final ProcessedImageItem item;
  final VoidCallback? onSave;
  final VoidCallback? onShare;
  final String? fileName;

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

    return ImageResultCard(
      file: File(item.processedFilePath),
      fileName: fileName ?? item.fileName ?? convertedFileName,
      details: [
        if (item.dimensions case (width: final width, height: final height))
          Text('$width × $height px · ${item.outputFormat}'),
        Text('Original: ${formatBytes(item.originalSizeBytes)}'),
        Text('Processed: ${formatBytes(item.processedSizeBytes)}'),
      ],
      savedCopyPath: item.savedCopyPath,
      onSave: onSave,
      onShare: onShare,
    );
  }

  String _buildConvertedFileName(
    String originalPath,
    String convertedExtension,
  ) {
    final fileNameParts = originalPath.split('/').last.split('.');
    final baseName = fileNameParts.length > 1
        ? fileNameParts.sublist(0, fileNameParts.length - 1).join('.')
        : fileNameParts.first;
    return '$baseName.$convertedExtension';
  }
}

class ImageResultCard extends StatelessWidget {
  const ImageResultCard({
    super.key,
    required this.file,
    required this.fileName,
    required this.details,
    required this.onSave,
    required this.onShare,
    this.savedCopyPath,
  });

  final File file;
  final String fileName;
  final List<Widget> details;
  final VoidCallback? onSave;
  final VoidCallback? onShare;
  final String? savedCopyPath;

  @override
  Widget build(BuildContext context) {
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
                child: file.path.toLowerCase().endsWith('.pdf')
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
                    : ImageFilePreview(file, width: 88, height: 88),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...details,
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
          if (savedCopyPath != null) ...[
            const SizedBox(height: 8),
            Text(
              'Saved to: ${savedCopyPath!}',
              style: const TextStyle(
                color: Color(0xFF0F766E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
