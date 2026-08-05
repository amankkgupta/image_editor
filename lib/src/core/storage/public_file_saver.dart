import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Saves files into shared/public storage so they show up in the system Files app.
class PublicFileSaver {
  PublicFileSaver._();

  static const _channel = MethodChannel('com.devhoppers.imageutils/files');
  static const albumName = 'Image Utils';

  static Future<String> saveToDownloads({
    required File sourceFile,
    required String fileName,
    String? mimeType,
  }) async {
    final resolvedMime = mimeType ?? _mimeTypeForPath(sourceFile.path);

    if (Platform.isAndroid) {
      final savedPath = await _channel.invokeMethod<String>(
        'saveToDownloads',
        <String, dynamic>{
          'filePath': sourceFile.path,
          'fileName': fileName,
          'mimeType': resolvedMime,
          'subDir': albumName,
        },
      );
      if (savedPath == null || savedPath.isEmpty) {
        throw StateError('Failed to save file to Downloads');
      }
      return savedPath;
    }

    final directory = await _ensureSharedFolder();
    final savedFile = await sourceFile.copy('${directory.path}/$fileName');
    return savedFile.path;
  }

  static Future<Directory> _ensureSharedFolder() async {
    final baseDirectory =
        await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final directory = Directory('${baseDirectory.path}/$albumName');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static String _mimeTypeForPath(String path) {
    final extension = path.split('.').last.toLowerCase();
    return switch (extension) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      _ => 'application/octet-stream',
    };
  }
}
