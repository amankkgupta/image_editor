import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'dart:async';
import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';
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

  final _selectedImages = <File>[];
  final _issues = Map<File, String>.identity();
  List<ProcessedImageItem> _results = [];
  late OutputFormat _outputFormat;
  String? _conversionMessage;
  String? _statusMessage;
  int? _imagesProcessed;
  bool _assemblingPdf = false;
  bool _cancelRequested = false;

  bool get _isPdf => _outputFormat == OutputFormat.pdf;
  bool get _hasResults => _results.isNotEmpty;
  bool get _hasUnsavedResults =>
      _results.any((item) => item.savedCopyPath == null);
  bool get _canContinue => mounted && !_cancelRequested;

  @override
  void initState() {
    super.initState();
    _outputFormat = widget.initialFormat;
  }

  Future<void> _pickImages() => runToolAction(() async {
    final images = await _picker.pickMultiImage(limit: _maxSelectionCount);
    if (!mounted || images.isEmpty) return;
    final files = await workspace.pickAll(images.take(_maxSelectionCount));
    if (!mounted) return;
    final previous = List<File>.of(_selectedImages);
    setState(() {
      _selectedImages
        ..clear()
        ..addAll(files);
      _issues.clear();
      _statusMessage = images.length > _maxSelectionCount
          ? 'Only the first $_maxSelectionCount images were selected.'
          : null;
    });
    for (final file in previous) {
      await workspace.discard(file.path);
    }
  }, failureMessage: 'Unable to select images. Please try again.');

  void _removeSelectedImage(int index) {
    if (isBusy) return;
    setState(() {
      final removed = _selectedImages.removeAt(index);
      _issues.remove(removed);
      unawaited(workspace.discard(removed.path));
      _statusMessage = null;
    });
  }

  void _reorderPages(int oldIndex, int newIndex) {
    if (isBusy) return;
    setState(() {
      _selectedImages.insert(newIndex, _selectedImages.removeAt(oldIndex));
    });
  }

  Future<void> _convertImages() => runToolAction(() async {
    if (_selectedImages.isEmpty) return;
    final images = List<File>.of(_selectedImages);
    final format = _outputFormat;
    final results = <ProcessedImageItem>[];
    final pages = <PreparedPdfPage>[];
    var published = false;
    setState(() {
      _issues.clear();
      _imagesProcessed = 0;
      _cancelRequested = false;
      _statusMessage = null;
    });
    try {
      for (final image in images) {
        if (!_canContinue) return;
        String? issue;
        try {
          if (format == OutputFormat.pdf) {
            pages.add(await _service.preparePdfPage(image));
          } else {
            final result = await _service.convertRasterImage(
              imageFile: image,
              format: format,
            );
            if (result != null) {
              results.add(result);
            } else {
              issue = 'Unable to create the converted file.';
            }
          }
        } on ConversionInputIssue catch (error) {
          issue = error.message;
        }
        if (!_canContinue) return;
        setState(() {
          if (issue != null) _issues[image] = issue;
          _imagesProcessed = _imagesProcessed! + 1;
        });
      }

      if (pages.isNotEmpty) {
        if (_issues.isNotEmpty && !await _confirmPartialPdf(pages.length)) {
          return;
        }
        if (!_canContinue) return;
        setState(() => _assemblingPdf = true);
        final pdf = await _service.assemblePdf(pages);
        if (pdf != null) results.add(pdf);
      }

      if (!_canContinue) return;
      if (results.isEmpty) {
        setState(() {
          _statusMessage = 'Conversion failed. Review the selected images.';
        });
        return;
      }
      setState(() {
        _results = results;
        _conversionMessage = format == OutputFormat.pdf
            ? 'PDF created with ${pages.length} ${pages.length == 1 ? 'page' : 'pages'}.'
            : 'Converted ${results.length} ${results.length == 1 ? 'image' : 'images'}.';
        published = true;
      });
    } finally {
      for (final page in pages) {
        await workspace.discard(page.path);
      }
      if (!published) {
        for (final result in results) {
          await workspace.discard(result.processedFilePath);
        }
      }
      if (mounted) {
        setState(() {
          _imagesProcessed = null;
          _assemblingPdf = false;
          if (_cancelRequested) {
            _issues.clear();
            _statusMessage = 'Conversion cancelled.';
          }
        });
      }
    }
  }, failureMessage: 'Unable to finish conversion. Please try again.');

  Future<bool> _confirmPartialPdf(int pageCount) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Some pages could not be added'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Review the failed images or create the PDF with '
              '$pageCount ${pageCount == 1 ? 'page' : 'pages'}.',
            ),
            const SizedBox(height: 8),
            ..._issueDetails(),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Review selection'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create PDF'),
          ),
        ],
      ),
    );
    return proceed ?? false;
  }

  Future<void> _saveOne(int index) => runToolAction(() async {
    final item = _results[index];
    if (!kIsWeb && item.savedCopyPath != null) return;
    final path = await _saveResult(item);
    if (!mounted) return;
    setState(() {
      _results[index] = item.copyWith(savedCopyPath: path);
      _statusMessage = kIsWeb ? 'Download started.' : 'Saved to $path';
    });
  }, failureMessage: 'Unable to save the converted file. Please try again.');

  Future<String> _saveResult(ProcessedImageItem item) =>
      _service.saveProcessedCopy(
        item.processedFilePath,
        fileName: _fileName(File(item.processedFilePath)),
      );

  Future<void> _saveAll() => runToolAction(() async {
    if (kIsWeb) {
      PublicFileSaver.downloadAll([
        for (final item in _results)
          (
            file: File(item.processedFilePath),
            name: item.fileName ?? _fileName(File(item.processedFilePath)),
          ),
      ]);
      setState(() => _statusMessage = 'Download started.');
      return;
    }
    var saved = 0;
    var failed = 0;
    for (var index = 0; index < _results.length; index++) {
      if (!mounted) return;
      final item = _results[index];
      if (item.savedCopyPath != null) continue;
      try {
        final path = await _saveResult(item);
        if (!mounted) return;
        _results[index] = item.copyWith(savedCopyPath: path);
        saved++;
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _statusMessage =
          'Saved $saved ${saved == 1 ? 'file' : 'files'}.'
          '${failed > 0 ? ' $failed failed. Try saving again.' : ''}';
    });
  }, failureMessage: 'Unable to save converted files.');

  Future<void> _share(List<ProcessedImageItem> items, BuildContext origin) =>
      runToolAction(() async {
        final box = origin.findRenderObject() as RenderBox?;
        await SharePlus.instance.share(
          ShareParams(
            files: items.map((item) => XFile(item.processedFilePath)).toList(),
            sharePositionOrigin: box != null && box.hasSize
                ? box.localToGlobal(Offset.zero) & box.size
                : null,
          ),
        );
      }, failureMessage: 'Unable to share converted files.');

  void _handleBack() {
    if (isBusy) return;
    if (!_hasResults) {
      Navigator.of(context).maybePop();
      return;
    }
    final previousResults = _results;
    setState(() {
      _results = [];
      _conversionMessage = null;
      _statusMessage = null;
    });
    for (final item in previousResults) {
      unawaited(workspace.discard(item.processedFilePath));
    }
  }

  Iterable<Widget> _issueDetails() => _issues.entries.map(
    (entry) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(_fileName(entry.key)),
      subtitle: Text(entry.value),
      dense: true,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !isBusy && !_hasResults,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _hasResults) _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: isBusy ? null : _handleBack,
            icon: const BackButtonIcon(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          title: Text(
            _hasResults
                ? (_isPdf ? 'PDF ready' : 'Converted Images')
                : (widget.initialFormat == OutputFormat.pdf
                      ? 'Image to PDF'
                      : 'Convert'),
          ),
          actions: const [AppBarMenuButton()],
        ),
        bottomNavigationBar: _results.length > 1 ? _buildResultActions() : null,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _hasResults ? _buildResults() : _buildSelection(),
          ),
        ),
      ),
    );
  }

  Widget _buildResultActions() {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: isBusy || (!kIsWeb && !_hasUnsavedResults)
                  ? null
                  : _saveAll,
              icon: const Icon(Icons.download_outlined),
              label: const Text(kIsWeb ? 'Download all' : 'Save all'),
            ),
          ),
          if (!kIsWeb) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Builder(
                builder: (context) => OutlinedButton.icon(
                  onPressed: isBusy ? null : () => _share(_results, context),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share all'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResults() {
    return ListView(
      children: [
        if (_conversionMessage case final message?) Text(message),
        if (_statusMessage case final message?) Text(message),
        if (_issues.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${_issues.length} ${_issues.length == 1 ? 'image' : 'images'} '
              'could not be converted',
            ),
            children: _issueDetails().toList(),
          ),
        for (var index = 0; index < _results.length; index++)
          _buildResult(index),
      ],
    );
  }

  Widget _buildResult(int index) {
    final item = _results[index];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Builder(
        builder: (context) => ProcessedImageRow(
          item: item,
          fileName: _fileName(File(item.processedFilePath)),
          onSave: isBusy || (!kIsWeb && item.savedCopyPath != null)
              ? null
              : () => _saveOne(index),
          onShare: isBusy ? null : () => _share([item], context),
        ),
      ),
    );
  }

  Widget _buildSelection() {
    final total = _selectedImages.length;
    final processed = _imagesProcessed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _buildSelectedImages()),
        if (_statusMessage case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(message),
          ),
        if (processed != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              _cancelRequested
                  ? 'Cancelling…'
                  : _assemblingPdf
                  ? 'Writing PDF…'
                  : '${_isPdf ? 'Preparing pages' : 'Converting'} · $processed of $total',
            ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _assemblingPdf ? null : processed / total,
          ),
          TextButton(
            onPressed: _cancelRequested || _hasResults
                ? null
                : () => setState(() => _cancelRequested = true),
            child: const Text('Cancel conversion'),
          ),
        ] else ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: isBusy || total == 0 ? null : _convertImages,
            child: Text(_isPdf ? 'Create PDF' : 'Convert images'),
          ),
        ],
      ],
    );
  }

  void _changeFormat(OutputFormat? format) {
    if (format == null || format == _outputFormat) return;
    setState(() {
      _outputFormat = format;
      _issues.clear();
      _statusMessage = null;
    });
  }

  Widget _buildSelectedImages() {
    final count = _selectedImages.length;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 16),
          sliver: SliverToBoxAdapter(
            child: ToolSettingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton.icon(
                    onPressed: isBusy ? null : _pickImages,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Choose images'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<OutputFormat>(
                    initialValue: _outputFormat,
                    decoration: const InputDecoration(labelText: 'Convert to'),
                    items: [
                      for (final format in OutputFormat.values)
                        DropdownMenuItem(
                          value: format,
                          child: Text(format.label),
                        ),
                    ],
                    onChanged: isBusy ? null : _changeFormat,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$count ${count == 1 ? 'image' : 'images'} selected',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (count == 0)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyImageSelection(
              message: 'Choose images to start converting',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 12),
            sliver: _isPdf
                ? SliverReorderableList(
                    itemCount: count,
                    onReorderItem: _reorderPages,
                    itemBuilder: (_, index) => _buildSelectedImage(index),
                  )
                : SliverList.builder(
                    itemCount: count,
                    itemBuilder: (_, index) => _buildSelectedImage(index),
                  ),
          ),
      ],
    );
  }

  Widget _buildSelectedImage(int index) {
    final image = _selectedImages[index];
    final name = _fileName(image);
    final issue = _issues[image];
    return Card(
      key: ObjectKey(image),
      color: const Color(0xFFF8FAFC),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: SizedBox.square(
          dimension: 48,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ImageFilePreview(image),
          ),
        ),
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: _isPdf || issue != null
            ? Text([if (_isPdf) 'Page ${index + 1}', ?issue].join('\n'))
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isPdf)
              ReorderableDragStartListener(
                index: index,
                enabled: !isBusy,
                child: Tooltip(
                  message: 'Reorder page ${index + 1}',
                  child: const SizedBox(
                    width: 36,
                    height: 48,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            IconButton(
              onPressed: isBusy ? null : () => _removeSelectedImage(index),
              tooltip: 'Remove image',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}

String _fileName(File file) => file.uri.pathSegments.last;
