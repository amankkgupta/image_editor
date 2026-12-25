import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart'
    show ImageFilePreview;

class PreviewPanel extends StatelessWidget {
  const PreviewPanel({
    super.key,
    required this.selectedImage,
    required this.compressedFile,
  });

  final File? selectedImage;
  final File? compressedFile;

  @override
  Widget build(BuildContext context) {
    final preview = compressedFile != null
        ? ImageFilePreview(compressedFile!, fit: BoxFit.cover)
        : selectedImage != null
        ? ImageFilePreview(selectedImage!, fit: BoxFit.cover)
        : null;

    return Container(
      width: double.infinity,
      height: 280,
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child:
            preview ??
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.image_search_outlined,
                    size: 54,
                    color: Color(0xFF0F766E),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Your image preview will appear here',
                    style: TextStyle(
                      color: Color(0xFF155E75),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}
