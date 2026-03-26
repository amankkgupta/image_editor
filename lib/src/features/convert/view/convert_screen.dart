import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:share_plus/share_plus.dart';

class ConvertScreen extends StatefulWidget {
  const ConvertScreen({super.key});

  @override
  State<ConvertScreen> createState() => _ConvertScreenState();
}

class _ConvertScreenState extends State<ConvertScreen> {
  static const _maxSelectionCount = 20;

  final _picker = ImagePicker();
  final _service = ImageToolsService();

  List<File> _selectedImages = [];
  List<ProcessedImageItem> _results = [];
  OutputFormat _outputFormat = OutputFormat.png;
  String? _statusMessage;
  bool _isProcessing = false;
  bool _showCompletedPage = false;

  Future<void> _pickImages() async {
    final images = await _picker.pickMultiImage();
    if (images.isEmpty) {
      return;
    }

    final limitedImages = images.take(_maxSelectionCount).toList();
    final ignoredCount = images.length - limitedImages.length;

    setState(() {
      _selectedImages = limitedImages.map((image) => File(image.path)).toList();
      _results = [];
      _showCompletedPage = false;
      _statusMessage = ignoredCount > 0
          ? 'Only the first 20 images were selected.'
          : null;
    });
  }

  void _removeSelectedImage(int index) {
    setState(() {
      _selectedImages = List<File>.from(_selectedImages)..removeAt(index);
      if (_selectedImages.isEmpty) {
        _statusMessage = 'All selected images removed.';
      }
      _showCompletedPage = false;
    });
  }

  Future<void> _convertImages() async {
    if (_selectedImages.isEmpty) {
      setState(() => _statusMessage = 'Select images first.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Converting images...';
    });

    final results = <ProcessedImageItem>[];
    if (_outputFormat == OutputFormat.pdf) {
      final result = await _service.convertImagesToPdf(
        imageFiles: _selectedImages,
      );
      if (result != null) {
        results.add(result);
      }
    } else {
      for (var index = 0; index < _selectedImages.length; index++) {
        final result = await _service.convertImage(
          imageFile: _selectedImages[index],
          format: _outputFormat,
        );
        if (result != null) {
          results.add(result);
        }
      }
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _results = results;
      _isProcessing = false;
      _showCompletedPage = results.isNotEmpty;
      _statusMessage = results.isEmpty
          ? 'Conversion failed.'
          : _outputFormat == OutputFormat.pdf
          ? 'Created 1 PDF from ${_selectedImages.length} image(s).'
          : 'Converted ${results.length} image(s).';
    });
  }

  Future<void> _saveOne(int index) async {
    final path = await _service.saveProcessedCopy(_results[index].processedFilePath);
    setState(() {
      _results[index] = _results[index].copyWith(savedCopyPath: path);
      _statusMessage = 'Saved converted image.';
    });
  }

  Future<void> _replaceOne(int index) async {
    final item = _results[index];
    final path = item.sourceFiles.length > 1
        ? await _service.replaceOriginalsWithProcessed(
            processedPath: item.processedFilePath,
            originalPaths: item.sourceFiles.map((file) => file.path).toList(),
          )
        : await _service.replaceOriginalWithProcessed(
            processedPath: item.processedFilePath,
            originalPath: item.originalFile.path,
          );
    setState(() {
      _results[index] = item.copyWith(
        replacedOriginal: true,
        savedCopyPath: path,
      );
      _statusMessage = item.sourceFiles.length > 1
          ? 'Original images deleted and combined file saved.'
          : 'Original deleted and converted file saved.';
    });
  }

  Future<void> _shareOne(int index) async {
    await Share.shareXFiles([XFile(_results[index].processedFilePath)]);
  }

  Future<void> _saveAll() async {
    for (var index = 0; index < _results.length; index++) {
      final path = await _service.saveProcessedCopy(_results[index].processedFilePath);
      _results[index] = _results[index].copyWith(savedCopyPath: path);
    }
    setState(() => _statusMessage = 'Saved all converted images.');
  }

  Future<void> _replaceAll() async {
    for (var index = 0; index < _results.length; index++) {
      final item = _results[index];
      final path = item.sourceFiles.length > 1
          ? await _service.replaceOriginalsWithProcessed(
              processedPath: item.processedFilePath,
              originalPaths: item.sourceFiles.map((file) => file.path).toList(),
            )
          : await _service.replaceOriginalWithProcessed(
              processedPath: item.processedFilePath,
              originalPath: item.originalFile.path,
            );
      _results[index] = item.copyWith(replacedOriginal: true, savedCopyPath: path);
    }
    setState(() {
      _statusMessage = _results.any((item) => item.sourceFiles.length > 1)
          ? 'Original images deleted and combined files saved.'
          : 'Originals deleted and converted files saved.';
    });
  }

  Future<void> _shareAll() async {
    await Share.shareXFiles(
      _results.map((item) => XFile(item.processedFilePath)).toList(),
    );
  }

  bool _handleBack() {
    if (_showCompletedPage) {
      setState(() {
        _showCompletedPage = false;
      });
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_showCompletedPage,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          return;
        }
        final shouldPop = _handleBack();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () {
              final shouldPop = _handleBack();
              if (shouldPop && context.mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(_showCompletedPage ? 'Converted Images' : 'Convert'),
          actions: const [AppBarMenuButton()],
        ),
        bottomNavigationBar: !_showCompletedPage || _results.isEmpty
            ? null
            : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saveAll,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Save all'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        minimumSize: const Size(double.infinity, 44),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _replaceAll,
                      icon: const Icon(Icons.sync_alt_outlined, size: 18),
                      label: const Text('Replace all'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        minimumSize: const Size(double.infinity, 44),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _shareAll,
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: const Text('Share all'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        minimumSize: const Size(double.infinity, 44),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _showCompletedPage
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            return ProcessedImageRow(
                              item: item,
                              onSave: () => _saveOne(index),
                              onReplace: () => _replaceOne(index),
                              onShare: () => _shareOne(index),
                            );
                          },
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FilledButton.icon(
                                  onPressed: _pickImages,
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                  ),
                                  label: const Text('Choose images'),
                                ),
                                const SizedBox(height: 16),
                                DropdownButtonFormField<OutputFormat>(
                                  initialValue: _outputFormat,
                                  decoration: const InputDecoration(
                                    labelText: 'Convert to',
                                  ),
                                  items: OutputFormat.values
                                      .map(
                                        (format) => DropdownMenuItem(
                                          value: format,
                                          child: Text(format.label),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() => _outputFormat = value);
                                  },
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  '${_selectedImages.length} image(s) selected',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Expanded(
                                  child: _selectedImages.isEmpty
                                      ? const ToolPlaceholder(
                                          title:
                                              'Choose images to start converting',
                                        )
                                      : ListView.separated(
                                          itemCount: _selectedImages.length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(height: 10),
                                          itemBuilder: (context, index) {
                                            final image =
                                                _selectedImages[index];
                                            return _SelectedConvertImageRow(
                                              file: image,
                                              onRemove: () =>
                                                  _removeSelectedImage(index),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _isProcessing ? null : _convertImages,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                            ),
                            child: Text(
                              _isProcessing
                                  ? 'Converting...'
                                  : 'Convert images',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _SelectedConvertImageRow extends StatelessWidget {
  const _SelectedConvertImageRow({
    required this.file,
    required this.onRemove,
  });

  final File file;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.file(
                  file,
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 40),
                  child: Text(
                    file.path.split('/').last,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              onPressed: onRemove,
              tooltip: 'Remove image',
              icon: const Icon(Icons.close),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFE2E8F0),
                foregroundColor: const Color(0xFF0F172A),
                minimumSize: const Size(36, 36),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
