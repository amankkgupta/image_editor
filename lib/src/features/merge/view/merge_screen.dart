import 'package:flutter/foundation.dart' show kIsWeb;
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
import 'package:imageeditor/src/features/merge/model/merge_direction.dart';

class MergeScreen extends StatefulWidget {
  const MergeScreen({super.key});

  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen>
    with ToolActionState<MergeScreen> {
  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);

  final _images = <File>[];
  var _direction = MergeDirection.vertical;
  var _format = OutputFormat.png;
  ProcessedImageItem? _result;
  String? _mergeIssue;
  bool _isMerging = false;

  Future<void> _pickImages() => runToolAction(() async {
    final picked = await _picker.pickMultiImage(limit: maxMergeImages);
    if (!mounted || picked.isEmpty) return;
    final files = await workspace.pickAll(picked.take(maxMergeImages));
    if (!mounted) return;
    final previous = List<File>.of(_images);
    setState(() {
      _images
        ..clear()
        ..addAll(files);
      _mergeIssue = null;
    });
    for (final file in previous) {
      await workspace.discard(file.path);
    }
    if (picked.length > maxMergeImages) {
      showToolMessage('Selected the first $maxMergeImages images.');
    }
  }, failureMessage: 'Unable to select images. Please try again.');

  void _reorderImages(int oldIndex, int newIndex) {
    if (isBusy) return;
    setState(() {
      _images.insert(newIndex, _images.removeAt(oldIndex));
      _mergeIssue = null;
    });
  }

  Future<void> _merge() => runToolAction(() async {
    if (_images.length < minMergeImages) return;
    setState(() {
      _isMerging = true;
      _mergeIssue = null;
    });
    try {
      final result = await _service.mergeImages(
        imageFiles: _images,
        direction: _direction,
        format: _format,
      );
      if (mounted) setState(() => _result = result);
    } on MergeInputIssue catch (error) {
      if (mounted) setState(() => _mergeIssue = error.message);
    } on ConversionInputIssue catch (error) {
      if (mounted) setState(() => _mergeIssue = error.message);
    } finally {
      if (mounted) setState(() => _isMerging = false);
    }
  }, failureMessage: 'Unable to merge images. Please try again.');

  Future<void> _save(ProcessedImageItem result) => runToolAction(() async {
    final path = await _service.saveProcessedCopy(
      result.processedFilePath,
      fileName: result.fileName,
      preserveExisting: true,
    );
    if (mounted) setState(() => _result = result.copyWith(savedCopyPath: path));
  }, failureMessage: 'Unable to save the merged image. Please try again.');

  void _goBack() {
    if (isBusy) return;
    final result = _result;
    if (result == null) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _result = null);
    unawaited(workspace.discard(result.processedFilePath));
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return PopScope(
      canPop: !isBusy && result == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && result != null) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: isBusy ? null : _goBack,
            icon: const BackButtonIcon(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          title: Text(result == null ? 'Merge Images' : 'Merged Image'),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: result == null ? _buildSelection() : _buildResult(result),
          ),
        ),
      ),
    );
  }

  Widget _buildSelection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: _buildSelectedImages()),
      const SizedBox(height: 12),
      if (_mergeIssue case final issue?) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            issue,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (_isMerging) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 8),
      ],
      FilledButton(
        onPressed: isBusy || _images.length < minMergeImages ? null : _merge,
        child: Text(_isMerging ? 'Merging…' : 'Merge'),
      ),
    ],
  );

  Widget _buildSelectedImages() {
    final count = _images.length;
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
                  SegmentedButton<MergeDirection>(
                    segments: const [
                      ButtonSegment(
                        value: MergeDirection.vertical,
                        label: Text('Vertical'),
                      ),
                      ButtonSegment(
                        value: MergeDirection.horizontal,
                        label: Text('Horizontal'),
                      ),
                    ],
                    selected: {_direction},
                    onSelectionChanged: isBusy
                        ? null
                        : (selection) => setState(() {
                            _direction = selection.single;
                            _mergeIssue = null;
                          }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<OutputFormat>(
                    initialValue: _format,
                    decoration: const InputDecoration(
                      labelText: 'Output format',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: OutputFormat.png,
                        child: Text('PNG'),
                      ),
                      DropdownMenuItem(
                        value: OutputFormat.jpeg,
                        child: Text('JPEG'),
                      ),
                    ],
                    onChanged: isBusy
                        ? null
                        : (format) {
                            if (format == null) return;
                            setState(() => _format = format);
                          },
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
              message: 'Choose $minMergeImages–$maxMergeImages images',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 12),
            sliver: SliverReorderableList(
              itemCount: count,
              onReorderItem: _reorderImages,
              itemBuilder: (_, index) => _buildImageRow(index),
            ),
          ),
      ],
    );
  }

  Widget _buildImageRow(int index) {
    final file = _images[index];
    final name = file.uri.pathSegments.last;
    return Card(
      key: ObjectKey(file),
      color: const Color(0xFFF8FAFC),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: SizedBox.square(
          dimension: 48,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ImageFilePreview(file),
          ),
        ),
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReorderableDragStartListener(
              index: index,
              enabled: !isBusy,
              child: Tooltip(
                message: 'Reorder $name',
                child: const SizedBox.square(
                  dimension: 48,
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Remove $name',
              onPressed: isBusy
                  ? null
                  : () => setState(() {
                      final removed = _images.removeAt(index);
                      unawaited(workspace.discard(removed.path));
                      _mergeIssue = null;
                    }),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(ProcessedImageItem result) {
    final size = result.dimensions!;
    return ListView(
      children: [
        Builder(
          builder: (origin) => ImageResultCard(
            file: File(result.processedFilePath),
            fileName: result.fileName!,
            details: [
              Text(
                '${size.width} × ${size.height} px · ${result.outputFormat}',
              ),
            ],
            previewFit: BoxFit.contain,
            previewHeight: 320,
            savedCopyPath: result.savedCopyPath,
            onSave: isBusy || (!kIsWeb && result.savedCopyPath != null)
                ? null
                : () => _save(result),
            onShare: isBusy
                ? null
                : () => runToolAction(
                    () => shareEditedImages([result], origin),
                    failureMessage: 'Unable to share the merged image.',
                  ),
          ),
        ),
      ],
    );
  }
}
