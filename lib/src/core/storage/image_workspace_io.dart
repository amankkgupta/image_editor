import 'processing_worker.dart';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Owns generated files for one editing session. Public exports and picked
/// source files live outside this directory and are never removed here.
class ImageWorkspace {
  final worker = ProcessingWorker();
  static const _folderName = 'imageutil-work-v1';
  static const _leaseName = '.active';
  static const _sessionPrefix = 'session_';
  static final _activeDirectories = <String>{};
  static int _nameSequence = 0;

  Future<Directory>? _directory;
  Future<void>? _closing;
  RandomAccessFile? _lease;
  final _ownedPaths = <String>{};

  static Future<Directory> _root() async {
    final cache = await getTemporaryDirectory();
    return Directory('${cache.path}/$_folderName');
  }

  Future<Directory> _createDirectory() async {
    final root = await _root();
    await root.create(recursive: true);
    final directory = await root.createTemp(_sessionPrefix);
    _activeDirectories.add(directory.path);
    try {
      _lease = await File(
        '${directory.path}/$_leaseName',
      ).open(mode: FileMode.append);
      await _lease!.lock();
      return directory;
    } catch (_) {
      await _lease?.close();
      _lease = null;
      _activeDirectories.remove(directory.path);
      await directory.delete(recursive: true);
      rethrow;
    }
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

  Future<File> picked(XFile source) async => File(source.path);

  static String uniqueName(String prefix, String extension) {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return '${prefix}_${timestamp}_${_nameSequence++}.$extension';
  }

  static String extensionOf(String path) {
    final name = File(path).uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]+$').hasMatch(extension) ? extension : 'jpg';
  }

  Future<Directory> _openDirectory() async {
    if (_closing != null) throw StateError('Image workspace is closed');
    final pending = _directory ??= _createDirectory();
    final Directory directory;
    try {
      directory = await pending;
    } catch (_) {
      // Permit another operation to retry if cache creation failed transiently.
      if (identical(_directory, pending)) _directory = null;
      rethrow;
    }
    if (_closing != null) throw StateError('Image workspace is closed');
    return directory;
  }

  Future<File> allocate(String prefix, String extension) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(prefix) ||
        !RegExp(r'^[a-zA-Z0-9]+$').hasMatch(extension)) {
      throw ArgumentError('Invalid generated filename');
    }
    final directory = await _openDirectory();
    if (_closing != null) throw StateError('Image workspace is closed');
    final file = File('${directory.path}/${uniqueName(prefix, extension)}');
    _ownedPaths.add(file.path);
    return file;
  }

  /// Gives a result its real export name while keeping edits independently owned.
  Future<File> allocateNamed(String fileName) async {
    if (fileName.isEmpty ||
        fileName == '.' ||
        fileName == '..' ||
        RegExp(r'[/\\\x00-\x1F]').hasMatch(fileName)) {
      throw ArgumentError('Invalid export filename');
    }
    final directory = await _openDirectory();
    if (_closing != null) throw StateError('Image workspace is closed');
    final container = directory.createTempSync('result_');
    final file = File('${container.path}/$fileName');
    _ownedPaths.add(file.path);
    return file;
  }

  Future<File> stage(File source, String prefix) async {
    final target = await allocate(prefix, extensionOf(source.path));
    try {
      return await source.copy(target.path);
    } catch (_) {
      await discard(target.path);
      rethrow;
    }
  }

  /// Only deletes files allocated by this particular workspace.
  Future<void> discard(String? path) async {
    if (path == null || !_ownedPaths.contains(path)) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
      if (file.parent.path != (await _directory!).path &&
          await file.parent.exists()) {
        await file.parent.delete();
      }
      _ownedPaths.remove(path);
    } on FileSystemException {
      // Closing the session or stale-session cleanup will retry.
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    final pending = _directory;
    if (pending == null) return;
    Directory? directory;
    try {
      directory = await pending;
      await _lease?.close();
      _lease = null;
      await directory.delete(recursive: true);
    } catch (_) {
      // The OS may already have removed the cache, or a later sweep can retry.
    } finally {
      if (directory != null) _activeDirectories.remove(directory.path);
      _ownedPaths.clear();
    }
  }

  /// Reclaims abandoned sessions on startup, including after process death.
  static Future<void> cleanAbandoned({
    Duration maxAge = const Duration(days: 7),
  }) async {
    try {
      final root = await _root();
      if (!await root.exists()) return;
      final cutoff = DateTime.now().subtract(maxAge);
      await for (final entry in root.list(followLinks: false)) {
        if (entry is! Directory ||
            !entry.uri.pathSegments
                .where((part) => part.isNotEmpty)
                .last
                .startsWith(_sessionPrefix) ||
            _activeDirectories.contains(entry.path)) {
          continue;
        }
        try {
          final stat = await entry.stat();
          if (!stat.modified.isBefore(cutoff)) continue;
          // A file lock is released by the OS on process death. Skip sessions
          // that another running app instance still owns.
          final lease = await File(
            '${entry.path}/$_leaseName',
          ).open(mode: FileMode.append);
          try {
            await lease.lock();
          } finally {
            await lease.close();
          }
          await entry.delete(recursive: true);
        } on FileSystemException {
          // Best-effort cleanup of an abandoned cache directory.
        }
      }
    } catch (_) {
      // Cache availability must not prevent app startup.
    }
  }
}
