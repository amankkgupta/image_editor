import 'dart:js_interop';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:web/web.dart' as web;

import 'processing_file_web.dart';

class PublicFileSaver {
  static Future<String> saveCopy({
    required File sourceFile,
    required String fileName,
    bool preserveExisting = false,
  }) async {
    _download(sourceFile.readAsBytesSync(), fileName, _mimeType(fileName));
    return fileName;
  }

  static void downloadAll(List<({File file, String name})> files) {
    if (files.isEmpty) return;
    if (files.length == 1) {
      final entry = files.single;
      _download(
        entry.file.readAsBytesSync(),
        entry.name,
        _mimeType(entry.name),
      );
      return;
    }
    final archive = Archive();
    final names = <String>{};
    for (final entry in files) {
      var name = entry.name;
      final dot = name.lastIndexOf('.');
      final stem = dot < 0 ? name : name.substring(0, dot);
      final extension = dot < 0 ? '' : name.substring(dot);
      for (var index = 2; !names.add(name); index++) {
        name = '${stem}_$index$extension';
      }
      archive.addFile(ArchiveFile.bytes(name, entry.file.readAsBytesSync()));
    }
    final zip = ZipEncoder().encode(archive, level: 0);
    _download(
      Uint8List.fromList(zip),
      'imageutil-results.zip',
      'application/zip',
    );
  }

  static String _mimeType(String name) =>
      switch (name.split('.').last.toLowerCase()) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        'bmp' => 'image/bmp',
        'tif' || 'tiff' => 'image/tiff',
        'pdf' => 'application/pdf',
        _ => 'application/octet-stream',
      };

  static void _download(Uint8List bytes, String name, String mimeType) {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final link = web.HTMLAnchorElement()
      ..href = url
      ..download = name;
    web.document.body!.appendChild(link);
    try {
      link.click();
    } finally {
      link.remove();
      // Safari can start reading the URL after the click handler returns.
      Future<void>.delayed(const Duration(seconds: 10), () {
        web.URL.revokeObjectURL(url);
      });
    }
  }
}
