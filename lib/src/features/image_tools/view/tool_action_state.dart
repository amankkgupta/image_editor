import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:share_plus/share_plus.dart';

/// Keeps a tool's selection, processing, and export actions mutually exclusive.
mixin ToolActionState<T extends StatefulWidget> on State<T> {
  late final ImageWorkspace workspace = createWorkspace();
  ImageWorkspace createWorkspace() => ImageWorkspace();

  bool _isBusy = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    if (!_isBusy) unawaited(workspace.close());
    super.dispose();
  }

  bool get isBusy => _isBusy;

  Future<void> runToolAction(
    Future<void> Function() action, {
    required String failureMessage,
  }) async {
    if (!mounted || _isBusy) return;
    setState(() => _isBusy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showToolMessage(
          kIsWeb && error is FileSystemException
              ? error.message
              : failureMessage,
        );
      }
    } finally {
      if (_disposed) {
        // An export or worker may still be using the session when the route pops.
        await workspace.close();
      } else if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  void showToolMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> shareEditedImages(
    Iterable<ProcessedImageItem> items,
    BuildContext origin,
  ) async {
    final renderObject = origin.findRenderObject();
    final anchor = renderObject is RenderBox && renderObject.hasSize
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final item in items) XFile(item.processedFilePath)],
        sharePositionOrigin: anchor,
      ),
    );
  }
}
