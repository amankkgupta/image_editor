import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/features/compressor/model/batch_compression_item.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';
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
  CompressionMode _compressionMode = CompressionMode.targetSize;
  String _sizeUnit = 'KB';
  double _quality = 85;
  bool _isBusy = false;
  bool _isCompressing = false;
  bool _disposed = false;

  List<BatchCompressionItem> get items => List.unmodifiable(_items);
  String? get statusMessage => _statusMessage;
  CompressionMode get compressionMode => _compressionMode;
  String get sizeUnit => _sizeUnit;
  double get quality => _quality;
  String get qualityPreset {
    final rounded = _quality.round();
    if (rounded <= 50) return 'low';
    if (rounded <= 80) return 'medium';
    return 'high';
  }

  bool get isBusy => _isBusy;
  bool get isCompressing => _isCompressing;
  bool get hasSelection => _items.isNotEmpty;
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
    } catch (_) {
      _statusMessage = failureMessage;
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
    for (final image in limitedPicked) {
      final file = File(image.path);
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

  void updateQuality(double value) {
    if (_isBusy || _disposed) return;
    _quality = value;
    _notify();
  }

  void updateQualityPreset(String value) {
    if (_isBusy || _disposed) return;
    switch (value) {
      case 'low':
        _quality = 40;
        break;
      case 'medium':
        _quality = 70;
        break;
      case 'high':
        _quality = 90;
        break;
      default:
        return;
    }
    _notify();
  }

  Future<bool> compressImage({
    required String targetSize,
    required String width,
    required String height,
  }) async {
    if (_isBusy || _disposed) return false;
    if (_items.isEmpty) {
      _statusMessage = 'Select at least one image first.';
      _notify();
      return false;
    }

    final targetBytes = _parseTargetBytes(targetSize);
    final targetWidth = int.tryParse(width.trim());
    final targetHeight = int.tryParse(height.trim());
    final mode = _compressionMode;
    final quality = _quality.round();
    if (mode == CompressionMode.targetSize && targetBytes == null) {
      _statusMessage = 'Enter a valid target size.';
      _notify();
      return false;
    }
    if (mode == CompressionMode.resolution &&
        !isValidOutputSize(targetWidth, targetHeight)) {
      _statusMessage = outputSizeHelp;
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
          targetWidth: targetWidth,
          targetHeight: targetHeight,
          quality: quality,
        );
        if (result == null) {
          _statusMessage = mode == CompressionMode.targetSize
              ? 'Could not meet the target size for image ${index + 1}. Try a larger target or another image.'
              : 'Compression failed for image ${index + 1}.';
          return false;
        }
        compressedItems.add(_applyCompressionResult(item, result));
        if (_disposed) return false;
      }
      final previousItems = _items;
      _items = compressedItems;
      for (final item in previousItems) {
        await _compressorService.workspace.discard(item.compressedFilePath);
      }
      if (_disposed) return false;
      _statusMessage = 'Batch compression complete.';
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
    _statusMessage = 'Saved copy created successfully.';
  }, failureMessage: 'Unable to save the image. Please try again.');

  Future<void> saveAllCompressedCopies() => _runAction(() async {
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
    await Share.shareXFiles([XFile(path)], text: 'Compressed image');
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
    await Share.shareXFiles(files, text: 'Compressed images');
  }, failureMessage: 'Unable to share images. Please try again.');

  String formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  BatchCompressionItem _applyCompressionResult(
    BatchCompressionItem item,
    CompressionResult result,
  ) {
    return item.copyWith(
      compressedFilePath: result.savedFilePath,
      compressedSizeBytes: result.compressedSizeBytes,
      clearSavedCopyPath: true,
    );
  }

  int? _parseTargetBytes(String enteredSize) {
    final parsedSize = double.tryParse(enteredSize.trim());
    if (parsedSize == null || !parsedSize.isFinite || parsedSize <= 0) {
      return null;
    }
    final bytes = parsedSize * (_sizeUnit == 'KB' ? 1024 : 1024 * 1024);
    if (!bytes.isFinite || bytes < 1 || bytes > 0x7FFFFFFFFFFFFFFF) return null;
    // Rounding down keeps the result at or below the user's requested limit.
    return bytes.floor();
  }
}
