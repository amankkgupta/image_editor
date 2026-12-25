import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';

class ToolSettingsCard extends StatelessWidget {
  const ToolSettingsCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(18), child: child),
  );
}

class EmptyImageSelection extends StatelessWidget {
  const EmptyImageSelection({
    super.key,
    this.message = 'Your selected images will appear here',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.collections_outlined,
            size: 48,
            color: Color(0xFF0F766E),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF155E75),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class SelectedImageRow extends StatelessWidget {
  const SelectedImageRow({
    super.key,
    required this.file,
    required this.onRemove,
    this.subtitle,
    this.fileName,
    this.showPreview = true,
  });

  final File file;
  final VoidCallback? onRemove;
  final String? subtitle;
  final String? fileName;
  final bool showPreview;

  @override
  Widget build(BuildContext context) {
    final name = fileName ?? file.uri.pathSegments.last;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: showPreview
                    ? ImageFilePreview(file, width: 72, height: 72)
                    : const SizedBox.square(
                        dimension: 72,
                        child: Icon(Icons.broken_image_outlined),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 40),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          subtitle!,
                          style: const TextStyle(color: Color(0xFF475569)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                onPressed: onRemove,
                tooltip: 'Remove image',
                icon: const Icon(Icons.close),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFE2E8F0),
                  foregroundColor: const Color(0xFF0F172A),
                  minimumSize: const Size(36, 36),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
