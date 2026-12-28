import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/collage/model/collage_layout.dart';
import 'package:imageeditor/src/features/collage/service/collage_service.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class CollageScreen extends StatefulWidget {
  const CollageScreen({super.key});

  @override
  State<CollageScreen> createState() => _CollageScreenState();
}

class _CollageScreenState extends State<CollageScreen>
    with ToolActionState<CollageScreen> {
  final _picker = ImagePicker();
  late final _service = CollageService(workspace: workspace);
  var _photos = <File>[];
  var _thumbnails = <CollageStyle, Uint8List>{};
  var _size = CollageSize.square;
  ProcessedImageItem? _result;
  CollageLayout? _renderingLayout;
  String? _inputIssue;

  Future<void> _pickPhotos() => runToolAction(() async {
    final picked = await _picker.pickMultiImage(limit: maxCollagePhotos);
    if (!mounted || picked.isEmpty) return;
    if (picked.length < minCollagePhotos) {
      setState(() => _inputIssue = 'Choose at least $minCollagePhotos photos.');
      return;
    }
    setState(() => _inputIssue = null);
    final photos = await workspace.pickAll(picked.take(maxCollagePhotos));
    final previous = _photos;
    try {
      final thumbnails = await _service.buildThumbnails(photos);
      if (!mounted) return;
      setState(() {
        _photos = photos;
        _thumbnails = thumbnails;
      });
      for (final file in previous) {
        await workspace.discard(file.path);
      }
      if (picked.length > maxCollagePhotos) {
        showToolMessage('Selected the first $maxCollagePhotos photos.');
      }
    } on CollageInputIssue catch (issue) {
      for (final file in photos) {
        await workspace.discard(file.path);
      }
      if (mounted) setState(() => _inputIssue = issue.message);
    }
  }, failureMessage: 'Unable to load the photos. Please try again.');

  Future<void> _preview(CollageLayout layout) => runToolAction(() async {
    setState(() => _renderingLayout = layout);
    try {
      final result = await _service.createCollage(_photos, (
        size: _size,
        layout: layout,
      ));
      if (mounted) setState(() => _result = result);
    } on CollageInputIssue catch (issue) {
      showToolMessage(issue.message);
    } finally {
      if (mounted) setState(() => _renderingLayout = null);
    }
  }, failureMessage: 'Unable to preview the collage. Please try again.');

  Future<void> _save(ProcessedImageItem result) => runToolAction(() async {
    final path = await PublicFileSaver.saveCopy(
      sourceFile: File(result.processedFilePath),
      fileName: result.fileName!,
      preserveExisting: true,
    );
    if (mounted) setState(() => _result = result.copyWith(savedCopyPath: path));
  }, failureMessage: 'Unable to save the collage. Please try again.');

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
          title: Text(result == null ? 'Collage' : 'Collage Preview'),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: result == null ? _buildLayouts() : _buildResult(result),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLayouts() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      ToolSettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: isBusy ? null : _pickPhotos,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_photos.isEmpty ? 'Choose photos' : 'Change photos'),
            ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 16),
              SegmentedButton<CollageSize>(
                segments: [
                  for (final size in CollageSize.values)
                    ButtonSegment(value: size, label: Text(size.label)),
                ],
                selected: {_size},
                onSelectionChanged: isBusy
                    ? null
                    : (selection) => setState(() => _size = selection.single),
              ),
              const SizedBox(height: 16),
              Text(
                '${_photos.length} photos selected',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
            if (_inputIssue case final issue?) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  issue,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            if (isBusy && _renderingLayout == null) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(semanticsLabel: 'Loading photos'),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (_photos.isEmpty)
        const EmptyImageSelection(
          message: 'Choose $minCollagePhotos–$maxCollagePhotos photos.',
        )
      else ...[
        Text('Choose a layout', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 300 ? 3 : 2;
            const gap = 8.0;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final layout in CollageLayout.values)
                  SizedBox(width: width, child: _buildThumbnail(layout)),
              ],
            );
          },
        ),
      ],
    ],
  );

  Widget _buildThumbnail(CollageLayout layout) {
    final image = _thumbnails[(size: _size, layout: layout)]!;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: isBusy ? null : () => _preview(layout),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: _size.aspectRatio,
                child: _renderingLayout == layout
                    ? const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'Rendering collage preview',
                        ),
                      )
                    : Image.memory(image, excludeFromSemantics: true),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Text(layout.label, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResult(ProcessedImageItem result) {
    final size = result.dimensions!;
    return ListView(
      padding: const EdgeInsets.all(20),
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
            previewHeight: 360,
            savedCopyPath: result.savedCopyPath,
            onSave: isBusy || (!kIsWeb && result.savedCopyPath != null)
                ? null
                : () => _save(result),
            onShare: isBusy
                ? null
                : () => runToolAction(
                    () => shareEditedImages([result], origin),
                    failureMessage:
                        'Unable to share the collage. Please try again.',
                  ),
          ),
        ),
      ],
    );
  }
}
