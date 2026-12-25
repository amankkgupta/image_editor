import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/edit_output_controls.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class ResizeScreen extends StatefulWidget {
  const ResizeScreen({super.key});

  @override
  State<ResizeScreen> createState() => _ResizeScreenState();
}

typedef _SelectedImage = ({
  File file,
  String name,
  EditSource? source,
  String? issue,
});
typedef _ImageFailure = ({String name, String reason});

class _ResizeScreenState extends State<ResizeScreen>
    with ToolActionState<ResizeScreen> {
  static const _maxSelectionCount = 20;

  final _picker = ImagePicker();
  final _widthController = TextEditingController();
  final _heightController = TextEditingController();
  late final _service = ImageToolsService(workspace: workspace);

  List<_SelectedImage> _images = [];
  List<_ImageFailure> _failures = [];
  String? _statusMessage;
  ResizeMode _mode = ResizeMode.fit;
  bool _jpeg = false;
  Color _background = Colors.white;
  int? _completedCount;

  int? get _width => int.tryParse(_widthController.text);
  int? get _height => int.tryParse(_heightController.text);
  bool get _validInput =>
      (_widthController.text.isEmpty || _width != null) &&
      (_heightController.text.isEmpty || _height != null) &&
      validResizeInput(_width, _height, _mode);

  @override
  void dispose() {
    _widthController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() => runToolAction(() async {
    final picked = await _picker.pickMultiImage();
    if (!mounted || picked.isEmpty) return;
    final selected = <_SelectedImage>[];
    final files = await workspace.pickAll(picked.take(_maxSelectionCount));
    for (final (index, file) in files.indexed) {
      if (!mounted) return;
      final image = picked[index];
      try {
        final source = await _service.inspectForEditing(file);
        selected.add((
          file: file,
          name: image.name,
          source: source,
          issue: null,
        ));
      } on ConversionInputIssue catch (issue) {
        selected.add((
          file: file,
          name: image.name,
          source: null,
          issue: issue.message,
        ));
      } catch (_) {
        selected.add((
          file: file,
          name: image.name,
          source: null,
          issue: 'Unable to read this image.',
        ));
      }
    }
    if (!mounted) return;
    final previous = _images;
    setState(() {
      _images = selected;
      _failures = [];
      _statusMessage = picked.length > _maxSelectionCount
          ? 'Only the first $_maxSelectionCount images were selected.'
          : null;
    });
    for (final image in previous) {
      await workspace.discard(image.file.path);
    }
  }, failureMessage: 'Unable to select images. Please try again.');

  PixelSize? _plannedSize(_SelectedImage image) {
    final source = image.source;
    if (source == null || !_validInput) return null;
    return resizeDimensions(
      source.size,
      width: _width,
      height: _height,
      mode: _mode,
    );
  }

  Future<void> _resizeImages() => runToolAction(() async {
    FocusScope.of(context).unfocus();
    final width = _width;
    final height = _height;
    setState(() {
      _clearStatus();
      _completedCount = 0;
    });
    final batchWorkspace = ImageWorkspace();
    final service = ImageToolsService(workspace: batchWorkspace);
    var handedOff = false;
    try {
      final results = <ProcessedImageItem>[];
      final failures = <_ImageFailure>[];
      for (final image in _images) {
        if (!mounted) return;
        String? failure = image.issue;
        if (failure == null) {
          try {
            final result = await service.resizeImage(
              imageFile: image.file,
              width: width,
              height: height,
              mode: _mode,
              jpeg: _jpeg,
              background: _background,
              originalName: image.name,
            );
            if (result == null) {
              failure = outputSizeHelp;
            } else {
              results.add(result);
            }
          } on ConversionInputIssue catch (issue) {
            failure = issue.message;
          } catch (_) {
            failure = 'Unable to resize this image.';
          }
        }
        if (failure != null) failures.add((name: image.name, reason: failure));
        if (!mounted) return;
        setState(() => _completedCount = _completedCount! + 1);
      }
      if (results.isEmpty) {
        setState(() {
          _statusMessage = 'No images could be resized.';
          _failures = failures;
        });
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ResizeResultStep(
            results: results,
            failures: failures,
            resultWorkspace: batchWorkspace,
          ),
        ),
      );
      handedOff = true;
    } finally {
      if (!handedOff) await batchWorkspace.close();
      if (mounted) setState(() => _completedCount = null);
    }
  }, failureMessage: 'Resize failed. Try another image.');

  void _clearStatus() {
    _statusMessage = null;
    _failures = [];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Resize'),
      actions: const [AppBarMenuButton()],
    ),
    body: SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            sliver: SliverToBoxAdapter(child: _buildForm()),
          ),
          if (_images.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyImageSelection(),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverList.builder(
                itemCount: _images.length,
                itemBuilder: (_, index) => _buildImageRow(index),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildForm() {
    final canResize = _images.any((image) => _plannedSize(image) != null);
    return ToolSettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton.icon(
            onPressed: isBusy ? null : _pickImages,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Choose images'),
          ),
          const SizedBox(height: 8),
          Text('${_images.length} selected'),
          if (_statusMessage case final message?) Text(message),
          for (final failure in _failures) _FailureRow(failure: failure),
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Resize mode'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ResizeMode>(
                value: _mode,
                isDense: true,
                isExpanded: true,
                items: [
                  for (final mode in ResizeMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: isBusy
                    ? null
                    : (mode) => setState(() {
                        _mode = mode!;
                        _clearStatus();
                      }),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _dimensionField('Width', _widthController)),
              const SizedBox(width: 12),
              Expanded(child: _dimensionField('Height', _heightController)),
            ],
          ),
          const SizedBox(height: 8),
          Text(switch (_mode) {
            ResizeMode.fit =>
              'Enter one or both limits to keep each image’s proportions.',
            ResizeMode.fill =>
              'Center-crop each image to fill both dimensions.',
            ResizeMode.stretch =>
              'Scale each image to the exact width and height.',
          }),
          if (!_validInput &&
              (_widthController.text.isNotEmpty ||
                  _heightController.text.isNotEmpty))
            Text(
              _mode != ResizeMode.fit &&
                      (_widthController.text.isEmpty ||
                          _heightController.text.isEmpty)
                  ? 'Enter both width and height.'
                  : outputSizeHelp,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_completedCount case final count?) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: count / _images.length),
            Text('$count of ${_images.length} processed'),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: isBusy || !canResize ? null : _resizeImages,
              child: Text(
                _completedCount == null ? 'Resize images' : 'Resizing...',
              ),
            ),
          ),
          const SizedBox(height: 12),
          EditOutputControls(
            jpeg: _jpeg,
            background: _background,
            onFormatChanged: isBusy
                ? null
                : (value) => setState(() => _jpeg = value),
            onBackgroundChanged: isBusy
                ? null
                : (value) => setState(() => _background = value),
          ),
        ],
      ),
    );
  }

  Widget _dimensionField(String label, TextEditingController controller) =>
      TextField(
        controller: controller,
        enabled: !isBusy,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(_clearStatus),
        decoration: InputDecoration(labelText: label, suffixText: 'px'),
      );

  Widget _buildImageRow(int index) {
    final image = _images[index];
    final source = image.source;
    final planned = _plannedSize(image);
    final subtitle = [
      ?image.issue,
      if (source != null)
        pixelSizeLabel((
          width: source.size.width.toInt(),
          height: source.size.height.toInt(),
        )),
      if (planned case final output?) 'Output ${pixelSizeLabel(output)}',
      if (source != null && planned == null && _validInput) outputSizeHelp,
      if (source?.multipleFrames ?? false)
        'Only the first frame will be exported.',
    ].join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SelectedImageRow(
        file: image.file,
        fileName: image.name,
        subtitle: subtitle,
        showPreview: source != null,
        onRemove: isBusy
            ? null
            : () => setState(() {
                final removed = _images.removeAt(index);
                unawaited(workspace.discard(removed.file.path));
                _clearStatus();
              }),
      ),
    );
  }
}

class _FailureRow extends StatelessWidget {
  const _FailureRow({required this.failure});

  final _ImageFailure failure;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.error_outline),
    title: Text(failure.name),
    subtitle: Text(failure.reason),
  );
}

class _ResizeResultStep extends StatefulWidget {
  const _ResizeResultStep({
    required this.results,
    required this.failures,
    required this.resultWorkspace,
  });

  final List<ProcessedImageItem> results;
  final List<_ImageFailure> failures;
  final ImageWorkspace resultWorkspace;

  @override
  State<_ResizeResultStep> createState() => _ResizeResultStepState();
}

class _ResizeResultStepState extends State<_ResizeResultStep>
    with ToolActionState<_ResizeResultStep> {
  late final _service = ImageToolsService(workspace: workspace);
  late final _results = List<ProcessedImageItem>.of(widget.results);
  final _saveFailures = <int>{};
  String? _statusMessage;

  @override
  ImageWorkspace createWorkspace() => widget.resultWorkspace;

  Future<bool> _save(int index) async {
    final item = _results[index];
    try {
      final path = await _service.saveProcessedCopy(
        item.processedFilePath,
        fileName: item.fileName,
        preserveExisting: true,
      );
      if (!mounted) return false;
      setState(() {
        _results[index] = item.copyWith(savedCopyPath: path);
        _saveFailures.remove(index);
      });
      return true;
    } catch (_) {
      if (mounted) setState(() => _saveFailures.add(index));
      return false;
    }
  }

  Future<void> _saveAll() => runToolAction(() async {
    if (kIsWeb) {
      PublicFileSaver.downloadAll([
        for (final item in _results)
          (
            file: File(item.processedFilePath),
            name:
                item.fileName ??
                File(item.processedFilePath).uri.pathSegments.last,
          ),
      ]);
      setState(() => _statusMessage = 'Download started.');
      return;
    }
    var saved = 0;
    for (var index = 0; index < _results.length && mounted; index++) {
      if (_results[index].savedCopyPath != null) continue;
      if (await _save(index)) saved++;
    }
    if (!mounted) return;
    setState(() {
      _statusMessage =
          'Saved $saved ${saved == 1 ? 'image' : 'images'}.'
          '${_saveFailures.isEmpty ? '' : ' ${_saveFailures.length} failed. Try saving again.'}';
    });
  }, failureMessage: 'Unable to save resized images.');

  Future<void> _share(
    Iterable<ProcessedImageItem> items,
    BuildContext origin,
  ) => runToolAction(
    () => shareEditedImages(items, origin),
    failureMessage: 'Unable to share resized images.',
  );

  @override
  Widget build(BuildContext context) {
    final allSaved = _results.every((item) => item.savedCopyPath != null);
    return PopScope(
      canPop: !isBusy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Resized Images'),
          actions: const [AppBarMenuButton()],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isBusy || (!kIsWeb && allSaved) ? null : _saveAll,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(
                    kIsWeb
                        ? 'Download all'
                        : allSaved
                        ? 'All saved'
                        : 'Save all',
                  ),
                ),
              ),
              if (!kIsWeb) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Builder(
                    builder: (origin) => OutlinedButton.icon(
                      onPressed: isBusy ? null : () => _share(_results, origin),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share all'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Resized ${_results.length} ${_results.length == 1 ? 'image' : 'images'}.',
              ),
              for (final failure in widget.failures)
                _FailureRow(failure: failure),
              if (_statusMessage case final message?) Text(message),
              const SizedBox(height: 8),
              for (final (index, item) in _results.indexed) ...[
                Builder(
                  builder: (origin) => ProcessedImageRow(
                    item: item,
                    onSave: isBusy || (!kIsWeb && item.savedCopyPath != null)
                        ? null
                        : () => runToolAction(() async {
                            final saved = await _save(index);
                            if (mounted) {
                              setState(
                                () => _statusMessage = saved
                                    ? (kIsWeb
                                          ? 'Download started.'
                                          : 'Saved to ${_results[index].savedCopyPath}')
                                    : null,
                              );
                            }
                          }, failureMessage: 'Unable to save the resized image.'),
                    onShare: isBusy ? null : () => _share([item], origin),
                  ),
                ),
                if (_saveFailures.contains(index))
                  const Text('Could not save this image. Try again.'),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
