import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:share_plus/share_plus.dart';

class ConvertScreen extends StatefulWidget {
  const ConvertScreen({super.key, this.initialFormat = OutputFormat.png});

  final OutputFormat initialFormat;

  @override
  State<ConvertScreen> createState() => _ConvertScreenState();
}

class _ConvertScreenState extends State<ConvertScreen>
    with ToolActionState<ConvertScreen> {
  static const _maxSelectionCount = 20;

  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);

  List<File> _selectedImages = [];
  List<ProcessedImageItem> _results = [];
  late OutputFormat _outputFormat;
  String? _statusMessage;
  bool _showCompletedPage = false;

  @override
  void initState() {
    super.initState();
    _outputFormat = widget.initialFormat;
  }

  Future<void> _pickImages() => runToolAction(() async {
    final images = await _picker.pickMultiImage();
    if (!mounted || images.isEmpty) return;
    final limitedImages = images.take(_maxSelectionCount).toList();
    final previousResults = _results;
    setState(() {
      _selectedImages = limitedImages.map((image) => File(image.path)).toList();
      _results = [];
      _showCompletedPage = false;
      _statusMessage = images.length > _maxSelectionCount
          ? 'Only the first 20 images were selected.'
          : null;
    });
    for (final item in previousResults) {
      await workspace.discard(item.processedFilePath);
    }
  }, failureMessage: 'Unable to select images. Please try again.');

  void _removeSelectedImage(int index) {
    if (isBusy) return;
    setState(() {
      _selectedImages = List<File>.from(_selectedImages)..removeAt(index);
      if (_selectedImages.isEmpty) {
        _statusMessage = 'All selected images removed.';
      }
      _showCompletedPage = false;
    });
  }

  Future<void> _convertImages() => runToolAction(() async {
    if (_selectedImages.isEmpty) {
      setState(() => _statusMessage = 'Select images first.');
      return;
    }
    final images = List<File>.of(_selectedImages);
    final format = _outputFormat;
    setState(() => _statusMessage = null);
    final results = <ProcessedImageItem>[];
    var failed = 0;
    if (format == OutputFormat.pdf) {
      final result = await _service.convertImagesToPdf(imageFiles: images);
      if (result != null) results.add(result);
    } else {
      for (final image in images) {
        if (!mounted) return;
        try {
          final result = await _service.convertImage(
            imageFile: image,
            format: format,
          );
          if (result == null) {
            failed++;
          } else {
            results.add(result);
          }
        } catch (_) {
          failed++;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _results = results;
      _showCompletedPage = results.isNotEmpty;
      _statusMessage = results.isEmpty
          ? 'Conversion failed. Try another image.'
          : format == OutputFormat.pdf
          ? 'Created 1 PDF from ${images.length} image(s).'
          : 'Converted ${results.length} image(s).${failed > 0 ? ' $failed failed.' : ''}';
    });
  }, failureMessage: 'Conversion failed. Try another image.');

  Future<void> _saveOne(int index) => runToolAction(() async {
    final item = _results[index];
    final path = await _service.saveProcessedCopy(item.processedFilePath);
    if (!mounted) return;
    setState(() {
      _results[index] = item.copyWith(savedCopyPath: path);
      _statusMessage = 'Saved to $path';
    });
  }, failureMessage: 'Unable to save the converted file. Please try again.');

  Future<void> _shareOne(int index) => runToolAction(() async {
    await Share.shareXFiles([XFile(_results[index].processedFilePath)]);
  }, failureMessage: 'Unable to share the converted file.');

  Future<void> _saveAll() => runToolAction(() async {
    var saved = 0;
    var failed = 0;
    for (var index = 0; index < _results.length; index++) {
      if (!mounted) return;
      final item = _results[index];
      try {
        final path = await _service.saveProcessedCopy(item.processedFilePath);
        if (!mounted) return;
        _results[index] = item.copyWith(savedCopyPath: path);
        saved++;
      } catch (_) {
        failed++;
      }
    }
    if (mounted) {
      setState(
        () => _statusMessage =
            'Saved $saved file(s).${failed > 0 ? ' $failed failed.' : ''}',
      );
    }
  }, failureMessage: 'Unable to save converted files.');

  Future<void> _shareAll() => runToolAction(() async {
    await Share.shareXFiles(
      _results.map((item) => XFile(item.processedFilePath)).toList(),
    );
  }, failureMessage: 'Unable to share converted files.');

  bool _handleBack() {
    if (isBusy) return false;
    if (_showCompletedPage) {
      final previousResults = _results;
      setState(() {
        _showCompletedPage = false;
        _results = [];
      });
      for (final item in previousResults) {
        unawaited(workspace.discard(item.processedFilePath));
      }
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
                        onPressed: isBusy ? null : _saveAll,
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
                      child: OutlinedButton.icon(
                        onPressed: isBusy ? null : _shareAll,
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
                      if (_statusMessage != null) ...[
                        Text(_statusMessage!),
                        const SizedBox(height: 12),
                      ],
                      Expanded(
                        child: ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            return ProcessedImageRow(
                              item: item,
                              onSave: isBusy ? null : () => _saveOne(index),
                              onShare: isBusy ? null : () => _shareOne(index),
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
                                  onPressed: isBusy ? null : _pickImages,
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
                                  onChanged: isBusy
                                      ? null
                                      : (value) {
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
                          onPressed: isBusy ? null : _convertImages,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(
                              isBusy ? 'Converting...' : 'Convert images',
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
  const _SelectedConvertImageRow({required this.file, required this.onRemove});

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
                child: ImageFilePreview(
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
