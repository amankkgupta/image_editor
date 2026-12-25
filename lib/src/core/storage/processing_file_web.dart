import 'dart:math' as math;
import 'dart:typed_data';

const webFileLimit = 20 * 1024 * 1024;
const webPixelLimit = 16000000;
const webWorkspaceLimit = 80 * 1024 * 1024;

class FileSystemException implements Exception {
  const FileSystemException(this.message, [this.path]);
  final String message;
  final String? path;

  @override
  String toString() => message;
}

enum FileMode { read, write }

/// Browser-local references for the path-based processing jobs.
class File {
  File(this.path);

  static final _files = <String, Uint8List>{};
  static final _usage = <String, int>{};

  final String path;

  Uri get uri => Uri(pathSegments: path.split('/'));

  String get _bucket => path.split('/').take(2).join('/');

  Uint8List readAsBytesSync() =>
      _files[path] ?? (throw FileSystemException('File is unavailable.', path));

  int lengthSync() => readAsBytesSync().length;
  Future<int> length() async => lengthSync();
  Future<bool> exists() async => _files.containsKey(path);

  void writeAsBytesSync(List<int> bytes, {bool flush = false}) {
    final size =
        (_usage[_bucket] ?? 0) - (_files[path]?.length ?? 0) + bytes.length;
    if (size > webWorkspaceLimit) {
      throw const FileSystemException(
        'This session exceeds the 80 MiB storage limit.',
      );
    }
    _files[path] = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    _usage[_bucket] = size;
  }

  Future<File> copy(String target) async =>
      File(target)..writeAsBytesSync(readAsBytesSync());

  void remove() {
    final removed = _files.remove(path);
    if (removed == null) return;
    final remaining = _usage[_bucket]! - removed.length;
    if (remaining == 0) {
      _usage.remove(_bucket);
    } else {
      _usage[_bucket] = remaining;
    }
  }

  Future<File> rename(String target) async {
    final bytes = readAsBytesSync();
    remove();
    try {
      return File(target)..writeAsBytesSync(bytes);
    } catch (_) {
      writeAsBytesSync(bytes);
      rethrow;
    }
  }

  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      RandomAccessFile(this, mode);
}

class RandomAccessFile {
  RandomAccessFile(this._file, this._mode);

  final File _file;
  final FileMode _mode;
  final _output = BytesBuilder();
  int _offset = 0;

  int readIntoSync(List<int> buffer) {
    final bytes = _file.readAsBytesSync();
    final count = math.min(buffer.length, bytes.length - _offset);
    buffer.setRange(0, count, bytes, _offset);
    _offset += count;
    return count;
  }

  void writeByteSync(int value) => _output.addByte(value);
  void writeFromSync(List<int> bytes) => _output.add(bytes);

  void closeSync() {
    if (_mode == FileMode.write) _file.writeAsBytesSync(_output.takeBytes());
  }
}
