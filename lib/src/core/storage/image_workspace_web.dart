import 'dart:typed_data';

import 'processing_worker.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'processing_file_web.dart';

class ImageWorkspace {
  final worker = ProcessingWorker();
  static int _sequence = 0;

  final _id = _sequence++;
  final _owned = <String>{};
  bool _closed = false;

  static String uniqueName(String prefix, String extension) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_sequence++}.$extension';

  static String extensionOf(String path) {
    final name = File(path).uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]+$').hasMatch(extension) ? extension : 'jpg';
  }

  File _allocate(String bucket, String name) {
    if (_closed) throw StateError('Image workspace is closed');
    final file = File('$_id/$bucket/$name');
    _owned.add(file.path);
    return file;
  }

  Future<List<File>> pickAll(Iterable<XFile> sources) async {
    final files = <File>[];
    try {
      for (final source in sources) {
        files.add(await picked(source));
      }
      return files;
    } catch (_) {
      for (final file in files) {
        await discard(file.path);
      }
      rethrow;
    }
  }

  Future<File> picked(XFile source) async {
    if (await source.length() > webFileLimit) {
      throw const FileSystemException('Choose an image up to 20 MiB.');
    }
    final bytes = await source.readAsBytes();
    if (bytes.length > webFileLimit) {
      throw const FileSystemException('Choose an image up to 20 MiB.');
    }
    final info = _inspect(bytes);
    if (info != null && info.width * info.height > webPixelLimit) {
      throw const FileSystemException('Choose an image up to 16 megapixels.');
    }
    final name = source.name.replaceAll(RegExp(r'[/\\\x00-\x1F]'), '_');
    final file = _allocate('sources', '${_sequence++}/$name');
    try {
      file.writeAsBytesSync(bytes);
      return file;
    } catch (_) {
      await discard(file.path);
      rethrow;
    }
  }

  img.DecodeInfo? _inspect(Uint8List bytes) {
    try {
      return img.findDecoderForData(bytes)?.startDecode(bytes);
    } on Exception {
      return null;
    } on RangeError {
      return null;
    }
  }

  Future<File> allocate(String prefix, String extension) async =>
      _allocate('results', uniqueName(prefix, extension));

  Future<File> allocateNamed(String fileName) async =>
      _allocate('results', '${_sequence++}/$fileName');

  Future<File> stage(File source, String prefix) async {
    final target = await allocate(prefix, extensionOf(source.path));
    try {
      return await source.copy(target.path);
    } catch (_) {
      await discard(target.path);
      rethrow;
    }
  }

  Future<void> discard(String? path) async {
    if (_owned.remove(path)) File(path!).remove();
  }

  Future<void> close() async {
    _closed = true;
    worker.close();
    for (final path in _owned) {
      File(path).remove();
    }
    _owned.clear();
  }

  static Future<void> cleanAbandoned() async {}
}
