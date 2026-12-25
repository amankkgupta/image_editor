import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'dart:async';
import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/features/compressor/model/batch_compression_item.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/service/image_compressor_service.dart';
import 'package:share_plus/share_plus.dart';

class CompressorViewModel extends ChangeNotifier {
  static const _maxSelectionCount = 20;

  CompressorViewModel({
    ImagePicker? picker,
    ImageCompressorService? compressorService,
  }) : _picker = picker ?? ImagePicker(),
       _compressorService = compressorService ?? ImageCompressorService();

  final ImagePicker _picker;
  final ImageCompressorService _compressorService;

  List<BatchCompressionItem> _items = [];
  String? _statusMessage;
  CompressionMode _compressionMode = CompressionMode.smart;
  String _sizeUnit = 'KB';
  bool _isBusy = false;
  bool _isCompressing = false;
  bool _disposed = false;

  List<BatchCompressionItem> get items => List.unmodifiable(_items);
  String? get statusMessage => _statusMessage;
  CompressionMode get compressionMode => _compressionMode;
  String get sizeUnit => _sizeUnit;
  bool get isBusy => _isBusy;
  bool get isCompressing => _isCompressing;
  int get selectedCount => _items.length;

  @override
  void dispose() {
    _disposed = true;
    if (!_isBusy) unawaited(_compressorService.workspace.close());
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    required String failureMessage,
  }) async {
    if (_isBusy || _disposed) return;
    _isBusy = true;
    _notify();
    try {
      await action();
    } catch (error) {
      _statusMessage = kIsWeb && error is FileSystemException
          ? error.message
          : failureMessage;
    } finally {
      _isBusy = false;
      if (_disposed) await _compressorService.workspace.close();
      _notify();
    }
  }

  Future<void> pickImages() => _runAction(() async {
    final picked = await _picker.pickMultiImage();
    if (_disposed || picked.isEmpty) return;

    final limitedPicked = picked.take(_maxSelectionCount);
    final nextItems = <BatchCompressionItem>[];
    for (final file in await _compressorService.workspace.pickAll(
      limitedPicked,
    )) {
      nextItems.add(
        BatchCompressionItem(
          originalFile: file,
          originalSizeBytes: await file.length(),
        ),
      );
    }
    if (_disposed) return;
    final previousItems = _items;
    _items = nextItems;
    for (final item in previousItems) {
      await _compressorService.workspace.discard(item.compressedFilePath);
      await _compressorService.workspace.discard(item.originalFile.path);
    }
    _statusMessage = picked.length > _maxSelectionCount
        ? 'Only the first 20 images were selected.'
        : null;
  }, failureMessage: 'Unable to select images. Please try again.');

  void removeImageAt(int index) {
    if (_isBusy || _disposed || index < 0 || index >= _items.length) return;
    final removed = _items[index];
    _items = List<BatchCompressionItem>.from(_items)..removeAt(index);
    unawaited(_compressorService.workspace.discard(removed.compressedFilePath));
    unawaited(_compressorService.workspace.discard(removed.originalFile.path));
    _statusMessage = _items.isEmpty ? 'All selected images removed.' : null;
    _notify();
  }

  void updateCompressionMode(CompressionMode value) {
    if (_isBusy || _disposed) return;
    _compressionMode = value;
    _statusMessage = null;
    _notify();
  }

  void updateSizeUnit(String value) {
    if (_isBusy || _disposed) return;
    _sizeUnit = value;
    _notify();
  }

  Future<bool> compressImage({required String targetSize}) async {
    if (_isBusy || _disposed) return false;
    if (_items.isEmpty) {
      _statusMessage = 'Select at least one image first.';
      _notify();
      return false;
    }

    final mode = _compressionMode;
    final targetBytes = mode == CompressionMode.targetSize
        ? _parseTargetBytes(targetSize)
        : null;
    if (mode == CompressionMode.targetSize && targetBytes == null) {
      _statusMessage = 'Enter a valid target size.';
      _notify();
      return false;
    }

    _isBusy = true;
    _isCompressing = true;
    _statusMessage = 'Compressing images...';
    _notify();
    final compressedItems = <BatchCompressionItem>[];
    var succeeded = false;
    try {
      for (var index = 0; index < _items.length; index++) {
        if (_disposed) return false;
        final item = _items[index];
        _statusMessage = 'Compressing ${index + 1} of ${_items.length}...';
        _notify();
        final result = await _compressorService.compressImage(
          imageFile: item.originalFile,
          mode: mode,
          targetBytes: targetBytes,
        );
        if (result == null) {
          _statusMessage = mode == CompressionMode.targetSize
              ? 'Could not meet the target size for image ${index + 1}. Try a larger target or another image.'
              : 'Compression failed for image ${index + 1}.';
          return false;
        }
        compressedItems.add(item.copyWith(result: result));
        if (_disposed) return false;
      }
      final previousItems = _items;
      _items = compressedItems;
      for (final item in previousItems) {
        await _compressorService.workspace.discard(item.compressedFilePath);
      }
      if (_disposed) return false;
      _statusMessage = null;
      succeeded = true;
      return true;
    } catch (_) {
      _statusMessage = 'Compression failed. Try another image.';
      return false;
    } finally {
      if (!succeeded) {
        // Discard only newly produced files from this incomplete batch.
        for (final item in compressedItems) {
          await _compressorService.workspace.discard(item.compressedFilePath);
        }
      }
      _isBusy = false;
      _isCompressing = false;
      if (_disposed) await _compressorService.workspace.close();
      _notify();
    }
  }

  Future<void> saveCompressedCopy(int index) => _runAction(() async {
    if (index < 0 || index >= _items.length) return;
    final item = _items[index];
    final path = item.compressedFilePath;
    if (path == null) {
      _statusMessage = 'Compress an image first.';
      return;
    }
    final savedPath = await _compressorService.saveCompressedCopy(path);
    if (_disposed) return;
    _items[index] = item.copyWith(savedCopyPath: savedPath);
    _statusMessage = kIsWeb
        ? 'Download started.'
        : 'Saved copy created successfully.';
  }, failureMessage: 'Unable to save the image. Please try again.');

  Future<void> saveAllCompressedCopies() => _runAction(() async {
    if (kIsWeb) {
      PublicFileSaver.downloadAll([
        for (final item in _items)
          if (item.compressedFilePath case final path?)
            (file: File(path), name: File(path).uri.pathSegments.last),
      ]);
      _statusMessage = 'Download started.';
      return;
    }
    var savedCount = 0;
    var failedCount = 0;
    for (var index = 0; index < _items.length; index++) {
      if (_disposed) return;
      final path = _items[index].compressedFilePath;
      if (path == null) continue;
      try {
        final savedPath = await _compressorService.saveCompressedCopy(path);
        if (_disposed) return;
        _items[index] = _items[index].copyWith(savedCopyPath: savedPath);
        savedCount++;
      } catch (_) {
        failedCount++;
      }
    }
    _statusMessage = failedCount > 0
        ? 'Saved $savedCount image(s). $failedCount could not be saved.'
        : savedCount == 0
        ? 'Compress images first.'
        : 'Saved $savedCount compressed image(s).';
  }, failureMessage: 'Unable to save images. Please try again.');

  Future<void> shareCompressedImage(int index) => _runAction(() async {
    if (index < 0 || index >= _items.length) return;
    final path = _items[index].compressedFilePath;
    if (path == null) {
      _statusMessage = 'Compress an image first.';
      return;
    }
    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], text: 'Compressed image'),
    );
  }, failureMessage: 'Unable to share the image. Please try again.');

  Future<void> shareAllCompressedImages() => _runAction(() async {
    final files = _items
        .map((item) => item.compressedFilePath)
        .whereType<String>()
        .map(XFile.new)
        .toList();
    if (files.isEmpty) {
      _statusMessage = 'Compress images first.';
      return;
    }
    await SharePlus.instance.share(
      ShareParams(files: files, text: 'Compressed images'),
    );
  }, failureMessage: 'Unable to share images. Please try again.');

  String formatBytes(int bytes) {
    final decimal = _compressionMode == CompressionMode.targetSize;
    final unit = decimal ? 1000 : 1024;
    if (decimal && bytes < unit) return '$bytes B';
    if (bytes >= unit * unit) {
      return '${(bytes / (unit * unit)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / unit).toStringAsFixed(1)} KB';
  }

  int? _parseTargetBytes(String enteredSize) {
    final match = RegExp(
      r'^([0-9]*)(?:\.([0-9]*))?$',
    ).firstMatch(enteredSize.trim());
    if (match == null) return null;
    final places = switch (_sizeUnit) {
      'KB' => 3,
      'MB' => 6,
      _ => null,
    };
    if (places == null) return null;
    // Shift the decimal point using digits so fractional bytes are truncated
    // exactly, including for values beyond double's integer precision.
    final fraction = (match[2] ?? '')
        .padRight(places, '0')
        .substring(0, places);
    final bytes = int.tryParse('${match[1]}$fraction', radix: 10);
    return bytes != null && bytes > 0 ? bytes : null;
  }
}
