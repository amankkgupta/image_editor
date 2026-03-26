import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:share_plus/share_plus.dart';

class ResizeScreen extends StatefulWidget {
  const ResizeScreen({super.key});

  @override
  State<ResizeScreen> createState() => _ResizeScreenState();
}

class _ResizeScreenState extends State<ResizeScreen> {
  static const _maxSelectionCount = 20;

  final _picker = ImagePicker();
  final _service = ImageToolsService();
  final _widthController = TextEditingController();
  final _heightController = TextEditingController();

  List<File> _selectedImages = [];
  String? _statusMessage;
  bool _isProcessing = false;

  @override
  void dispose() {
    _widthController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    final images = await _picker.pickMultiImage();
    if (images.isEmpty) return;

    final limitedImages = images.take(_maxSelectionCount).toList();
    final ignoredCount = images.length - limitedImages.length;

    setState(() {
      _selectedImages = limitedImages.map((image) => File(image.path)).toList();
      _statusMessage = ignoredCount > 0
          ? 'Only the first 20 images were selected.'
          : null;
    });
  }

  void _removeSelectedImage(int index) {
    setState(() {
      _selectedImages = List<File>.from(_selectedImages)..removeAt(index);
      if (_selectedImages.isEmpty) {
        _statusMessage = null;
      }
    });
  }

  Future<void> _resizeImages() async {
    final width = int.tryParse(_widthController.text.trim());
    final height = int.tryParse(_heightController.text.trim());

    if (_selectedImages.isEmpty) {
      setState(() => _statusMessage = 'Select images first.');
      return;
    }
    if ((width ?? 0) <= 0 || (height ?? 0) <= 0) {
      setState(() => _statusMessage = 'Enter valid width and height values.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Resizing images...';
    });

    final results = <ProcessedImageItem>[];
    for (final image in _selectedImages) {
      final result = await _service.resizeImage(
        imageFile: image,
        width: width!,
        height: height!,
      );
      if (result != null) results.add(result);
    }

    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _statusMessage = results.isEmpty ? 'Resize failed.' : null;
    });

    if (results.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ResizeResultStep(results: results),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Resize'),
        actions: const [AppBarMenuButton()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FilledButton.icon(
                        onPressed: _pickImages,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('Choose images'),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _widthController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Width',
                                hintText: '1080',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _heightController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Height',
                                hintText: '1080',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${_selectedImages.length} image(s) selected',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: (_isProcessing || _selectedImages.isEmpty)
                              ? null
                              : _resizeImages,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(
                              _isProcessing ? 'Resizing...' : 'Resize images',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: _selectedImages.isEmpty
                    ? const _EmptySelectionState()
                    : ListView.separated(
                        itemCount: _selectedImages.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final file = _selectedImages[index];
                          return _SelectedImageRow(
                            file: file,
                            onRemove: () => _removeSelectedImage(index),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResizeResultStep extends StatefulWidget {
  const _ResizeResultStep({required this.results});

  final List<ProcessedImageItem> results;

  @override
  State<_ResizeResultStep> createState() => _ResizeResultStepState();
}

class _ResizeResultStepState extends State<_ResizeResultStep> {
  final _service = ImageToolsService();
  late List<ProcessedImageItem> _results;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _results = List<ProcessedImageItem>.from(widget.results);
  }

  Future<void> _saveOne(int index) async {
    final path = await _service.saveProcessedCopy(_results[index].processedFilePath);
    setState(() {
      _results[index] = _results[index].copyWith(savedCopyPath: path);
      _statusMessage = 'Saved resized image.';
    });
  }

  Future<void> _replaceOne(int index) async {
    final item = _results[index];
    final path = await _service.replaceOriginalWithProcessed(
      processedPath: item.processedFilePath,
      originalPath: item.originalFile.path,
    );
    setState(() {
      _results[index] = item.copyWith(replacedOriginal: true, savedCopyPath: path);
      _statusMessage = 'Original deleted and resized image saved.';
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
    setState(() => _statusMessage = 'Saved all resized images.');
  }

  Future<void> _replaceAll() async {
    for (var index = 0; index < _results.length; index++) {
      final item = _results[index];
      final path = await _service.replaceOriginalWithProcessed(
        processedPath: item.processedFilePath,
        originalPath: item.originalFile.path,
      );
      _results[index] = item.copyWith(replacedOriginal: true, savedCopyPath: path);
    }
    setState(() => _statusMessage = 'Originals deleted and resized files saved.');
  }

  Future<void> _shareAll() async {
    await Share.shareXFiles(
      _results.map((item) => XFile(item.processedFilePath)).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Resized Images'),
        actions: const [AppBarMenuButton()],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saveAll,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Save all'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      visualDensity: VisualDensity.compact,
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
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      visualDensity: VisualDensity.compact,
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
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_statusMessage != null) ...[
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Expanded(
                child: ListView.separated(
                  itemCount: _results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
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
          ),
        ),
      ),
    );
  }
}

class _EmptySelectionState extends StatelessWidget {
  const _EmptySelectionState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.collections_outlined,
            size: 48,
            color: Color(0xFF0F766E),
          ),
          SizedBox(height: 12),
          Text(
            'Your selected images will appear here',
            style: TextStyle(
              color: Color(0xFF155E75),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedImageRow extends StatelessWidget {
  const _SelectedImageRow({
    required this.file,
    required this.onRemove,
  });

  final File file;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final fileName = file.path.split('/').last;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.file(
                  file,
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 40),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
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
          ),
        ],
      ),
    );
  }
}
