import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
  })  : _picker = picker ?? ImagePicker(),
        _compressorService = compressorService ?? ImageCompressorService();

  final ImagePicker _picker;
  final ImageCompressorService _compressorService;

  List<BatchCompressionItem> _items = [];
  String? _statusMessage;
  CompressionMode _compressionMode = CompressionMode.auto;
  String _sizeUnit = 'KB';
  double _quality = 85;
  bool _isCompressing = false;

  List<BatchCompressionItem> get items => List.unmodifiable(_items);
  String? get statusMessage => _statusMessage;
  CompressionMode get compressionMode => _compressionMode;
  String get sizeUnit => _sizeUnit;
  double get quality => _quality;
  String get qualityPreset {
    final rounded = _quality.round();
    if (rounded <= 50) {
      return 'low';
    }
    if (rounded <= 80) {
      return 'medium';
    }
    return 'high';
  }
  bool get isCompressing => _isCompressing;
  bool get hasSelection => _items.isNotEmpty;
  int get selectedCount => _items.length;

  Future<void> pickImages() async {
    final picked = await _picker.pickMultiImage();
    if (picked.isEmpty) {
      return;
    }

    final limitedPicked = picked.take(_maxSelectionCount).toList();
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

    _items = nextItems;
    _statusMessage = picked.length > _maxSelectionCount
        ? 'Only the first 20 images were selected.'
        : null;
    notifyListeners();
  }

  void removeImageAt(int index) {
    if (index < 0 || index >= _items.length) {
      return;
    }

    final nextItems = List<BatchCompressionItem>.from(_items)..removeAt(index);
    _items = nextItems;
    _statusMessage = _items.isEmpty ? 'All selected images removed.' : null;
    notifyListeners();
  }

  void updateCompressionMode(CompressionMode value) {
    _compressionMode = value;
    _statusMessage = null;
    notifyListeners();
  }

  void updateSizeUnit(String value) {
    _sizeUnit = value;
    notifyListeners();
  }

  void updateQuality(double value) {
    _quality = value;
    notifyListeners();
  }

  void updateQualityPreset(String value) {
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
    notifyListeners();
  }

  Future<bool> compressImage({
    required String targetSize,
    required String width,
    required String height,
  }) async {
    if (_items.isEmpty) {
      _statusMessage = 'Select at least one image first.';
      notifyListeners();
      return false;
    }

    final targetBytes = _parseTargetBytes(targetSize);
    final targetWidth = int.tryParse(width.trim());
    final targetHeight = int.tryParse(height.trim());

    if (_compressionMode == CompressionMode.targetSize &&
        targetBytes == null) {
      _statusMessage = 'Enter a valid target size.';
      notifyListeners();
      return false;
    }

    if (_compressionMode == CompressionMode.resolution &&
        ((targetWidth ?? 0) <= 0 || (targetHeight ?? 0) <= 0)) {
      _statusMessage = 'Enter valid width and height values.';
      notifyListeners();
      return false;
    }

    _isCompressing = true;
    _statusMessage = 'Compressing images...';
    notifyListeners();

    try {
      final compressedItems = <BatchCompressionItem>[];

      for (var index = 0; index < _items.length; index++) {
        final item = _items[index];
        _statusMessage = 'Compressing ${index + 1} of ${_items.length}...';
        notifyListeners();

        final result = await _compressorService.compressImage(
          imageFile: item.originalFile,
          mode: _compressionMode,
          targetBytes: targetBytes,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
          quality: _quality.round(),
        );

        final compressedItem = _applyCompressionResult(item, result);
        if (compressedItem == null) {
          _isCompressing = false;
          _statusMessage =
              'Compression failed for one or more images. Try a different target size.';
          notifyListeners();
          return false;
        }

        compressedItems.add(compressedItem);
      }

      _items = compressedItems;
      _isCompressing = false;
      _statusMessage = 'Batch compression complete.';
      notifyListeners();
      return true;
    } catch (_) {
      _isCompressing = false;
      _statusMessage = 'Compression failed. Try another image.';
      notifyListeners();
      return false;
    }
  }

  Future<void> saveCompressedCopy(int index) async {
    final item = _items[index];
    final path = item.compressedFilePath;
    if (path == null) {
      _statusMessage = 'Compress an image first.';
      notifyListeners();
      return;
    }

    final savedPath = await _compressorService.saveCompressedCopy(path);
    _items[index] = item.copyWith(savedCopyPath: savedPath);
    _statusMessage = 'Saved copy created successfully.';
    notifyListeners();
  }

  Future<void> saveAllCompressedCopies() async {
    var savedCount = 0;
    for (var index = 0; index < _items.length; index++) {
      final path = _items[index].compressedFilePath;
      if (path == null) {
        continue;
      }

      final savedPath = await _compressorService.saveCompressedCopy(path);
      _items[index] = _items[index].copyWith(savedCopyPath: savedPath);
      savedCount++;
    }

    _statusMessage = savedCount == 0
        ? 'Compress images first.'
        : 'Saved $savedCount compressed image(s).';
    notifyListeners();
  }

  Future<void> replaceOriginalImage(int index) async {
    final item = _items[index];
    final compressedPath = item.compressedFilePath;
    if (compressedPath == null) {
      _statusMessage = 'Compress an image first.';
      notifyListeners();
      return;
    }

    final replacedPath = await _compressorService.replaceOriginalImage(
      compressedPath: compressedPath,
      originalPath: item.originalFile.path,
    );
    _items[index] = item.copyWith(
      replacedOriginal: true,
      savedCopyPath: replacedPath,
    );
    _statusMessage = 'Original deleted and compressed image saved successfully.';
    notifyListeners();
  }

  Future<void> replaceAllOriginalImages() async {
    var replacedCount = 0;
    for (var index = 0; index < _items.length; index++) {
      final item = _items[index];
      final compressedPath = item.compressedFilePath;
      if (compressedPath == null) {
        continue;
      }

      final replacedPath = await _compressorService.replaceOriginalImage(
        compressedPath: compressedPath,
        originalPath: item.originalFile.path,
      );
      _items[index] = item.copyWith(
        replacedOriginal: true,
        savedCopyPath: replacedPath,
      );
      replacedCount++;
    }

    _statusMessage = replacedCount == 0
        ? 'Compress images first.'
        : 'Deleted $replacedCount original image(s) and saved compressed copies.';
    notifyListeners();
  }

  Future<void> shareCompressedImage(int index) async {
    final path = _items[index].compressedFilePath;
    if (path == null) {
      _statusMessage = 'Compress an image first.';
      notifyListeners();
      return;
    }

    await Share.shareXFiles(
      [XFile(path)],
      text: 'Compressed image',
    );
  }

  Future<void> shareAllCompressedImages() async {
    final files = _items
        .map((item) => item.compressedFilePath)
        .whereType<String>()
        .map(XFile.new)
        .toList();

    if (files.isEmpty) {
      _statusMessage = 'Compress images first.';
      notifyListeners();
      return;
    }

    await Share.shareXFiles(
      files,
      text: 'Compressed images',
    );
  }

  String formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  BatchCompressionItem? _applyCompressionResult(
    BatchCompressionItem item,
    CompressionResult? result,
  ) {
    if (result == null) {
      return null;
    }

    return item.copyWith(
      compressedBytes: result.bytes,
      compressedFilePath: result.savedFilePath,
      compressedSizeBytes: result.compressedSizeBytes,
      clearSavedCopyPath: true,
    );
  }

  int? _parseTargetBytes(String enteredSize) {
    final parsedSize = double.tryParse(enteredSize.trim());
    if (parsedSize == null || parsedSize <= 0) {
      return null;
    }

    return _sizeUnit == 'KB'
        ? (parsedSize * 1024).round()
        : (parsedSize * 1024 * 1024).round();
  }
}
