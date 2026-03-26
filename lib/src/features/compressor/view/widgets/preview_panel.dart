import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

class PreviewPanel extends StatelessWidget {
  const PreviewPanel({
    super.key,
    required this.selectedImage,
    required this.compressedBytes,
  });

  final File? selectedImage;
  final Uint8List? compressedBytes;

  @override
  Widget build(BuildContext context) {
    final preview = compressedBytes != null
        ? Image.memory(compressedBytes!, fit: BoxFit.cover)
        : selectedImage != null
            ? Image.file(selectedImage!, fit: BoxFit.cover)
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
        child: preview ??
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
