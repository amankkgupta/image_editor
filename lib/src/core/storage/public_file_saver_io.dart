import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saver_gallery/saver_gallery.dart';

/// Saves files into shared/public storage so they show up in the system Files app.
class PublicFileSaver {
  PublicFileSaver._();

  static void downloadAll(List<({File file, String name})> files) =>
      throw UnsupportedError('Batch downloads are available in the browser.');

  static const _channel = MethodChannel('com.devhoppers.imageutils/files');
  static const albumName = 'Image Utils';

  /// Returns the destination only after the export has succeeded.
  static Future<String> saveCopy({
    required File sourceFile,
    required String fileName,
    bool preserveExisting = false,
  }) async {
    if (!await sourceFile.exists()) {
      throw FileSystemException(
        'The processed file is missing',
        sourceFile.path,
      );
    }

    final mimeType = _mimeTypeForPath(sourceFile.path);
    final useAndroidGallery =
        preserveExisting && Platform.isAndroid && mimeType.startsWith('image/');
    if (mimeType.startsWith('image/') && !useAndroidGallery) {
      try {
        final result = await SaverGallery.saveFile(
          filePath: sourceFile.path,
          fileName: fileName,
          albumPath: albumName,
          skipIfExists: false,
        );
        if (result.isSuccess) {
          return Platform.isAndroid ? 'Pictures/$albumName' : 'Photos';
        }
      } catch (_) {
        // Continue with a file export if the gallery is unavailable.
      }
    }

    try {
      return await _saveToPublicStorage(
        sourceFile: sourceFile,
        fileName: fileName,
        mimeType: mimeType,
        preserveExisting: preserveExisting,
        useAndroidGallery: useAndroidGallery,
      );
    } catch (_) {
      final directory = await getApplicationDocumentsDirectory();
      final folder = await Directory(
        '${directory.path}/$albumName',
      ).create(recursive: true);
      return _copyToFolder(sourceFile, folder, fileName, preserveExisting);
    }
  }

  static Future<String> _saveToPublicStorage({
    required File sourceFile,
    required String fileName,
    String? mimeType,
    required bool preserveExisting,
    required bool useAndroidGallery,
  }) async {
    final resolvedMime = mimeType ?? _mimeTypeForPath(sourceFile.path);

    if (Platform.isAndroid) {
      final savedPath = await _channel
          .invokeMethod<String>('saveToPublicStorage', <String, dynamic>{
            'filePath': sourceFile.path,
            'fileName': fileName,
            'mimeType': resolvedMime,
            'subDir': albumName,
            'preserveExisting': preserveExisting,
            'useGallery': useAndroidGallery,
          });
      if (savedPath == null || savedPath.isEmpty) {
        throw StateError('Failed to save file to public storage');
      }
      return savedPath;
    }

    final directory = await _ensureSharedFolder();
    return _copyToFolder(sourceFile, directory, fileName, preserveExisting);
  }

  static Future<String> _copyToFolder(
    File source,
    Directory folder,
    String fileName,
    bool preserveExisting,
  ) async {
    if (!preserveExisting) {
      return (await source.copy('${folder.path}/$fileName')).path;
    }
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final extension = dot > 0 ? fileName.substring(dot) : '';
    for (var suffix = 1; ; suffix++) {
      final name = suffix == 1 ? fileName : '${stem}_$suffix$extension';
      final target = File('${folder.path}/$name');
      try {
        await target.create(exclusive: true);
      } on PathExistsException {
        continue;
      }
      try {
        await source.copy(target.path);
        return target.path;
      } catch (_) {
        await target.delete();
        rethrow;
      }
    }
  }

  static Future<Directory> _ensureSharedFolder() async {
    final baseDirectory =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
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
      'tif' || 'tiff' => 'image/tiff',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'application/octet-stream',
    };
  }
}
