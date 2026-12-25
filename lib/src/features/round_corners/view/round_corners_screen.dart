import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class RoundCornersScreen extends StatefulWidget {
  const RoundCornersScreen({super.key});

  @override
  State<RoundCornersScreen> createState() => _RoundCornersScreenState();
}

typedef _Selection = ({File file, String name, EditSource source});

class _RoundCornersScreenState extends State<RoundCornersScreen>
    with ToolActionState<RoundCornersScreen> {
  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);

  _Selection? _selection;
  ProcessedImageItem? _result;
  double _radiusFraction = 0.06;
  String? _statusMessage;

  Future<void> _pickImage() => runToolAction(() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (!mounted || picked == null) return;
    final file = await workspace.picked(picked);
    final EditSource source;
    try {
      source = await _service.inspectForEditing(file);
    } on ConversionInputIssue catch (issue) {
      await workspace.discard(file.path);
      if (mounted) setState(() => _statusMessage = issue.message);
      return;
    }
    if (!mounted) return;
    final staged = kIsWeb ? file : await _service.stagePickedImage(file);
    if (!mounted) return;
    if (staged == null) {
      setState(() => _statusMessage = 'Unable to load that image.');
      return;
    }
    final previous = _selection;
    setState(() {
      _selection = (file: staged, name: picked.name, source: source);
      _statusMessage = null;
    });
    await workspace.discard(previous?.file.path);
  }, failureMessage: 'Unable to select an image.');

  Future<void> _generateRoundedImage() => runToolAction(() async {
    final selection = _selection;
    if (selection == null) return;
    setState(() => _statusMessage = null);
    final ProcessedImageItem? result;
    try {
      result = await _service.roundCornersImage(
        imageFile: selection.file,
        radiusFraction: _radiusFraction,
        originalName: selection.name,
      );
    } on ConversionInputIssue catch (issue) {
      if (mounted) setState(() => _statusMessage = issue.message);
      return;
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      if (result == null) {
        _statusMessage = 'Unable to generate rounded corners.';
      }
    });
  }, failureMessage: 'Unable to generate rounded corners. Try another image.');

  Future<void> _saveOne() => runToolAction(() async {
    final result = _result;
    if (result == null || (!kIsWeb && result.savedCopyPath != null)) return;
    final path = await _service.saveProcessedCopy(
      result.processedFilePath,
      fileName: result.fileName,
      preserveExisting: true,
    );
    if (!mounted) return;
    setState(() => _result = result.copyWith(savedCopyPath: path));
  }, failureMessage: 'Unable to save the rounded image.');

  void _backToEditor() {
    final previous = _result;
    if (isBusy || previous == null) return;
    setState(() => _result = null);
    unawaited(workspace.discard(previous.processedFilePath));
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final selection = _selection;
    return PopScope(
      canPop: !isBusy && result == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToEditor();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            onPressed: isBusy
                ? null
                : result == null
                ? () => Navigator.of(context).maybePop()
                : _backToEditor,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(result == null ? 'Round Corners' : 'Rounded Image'),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: result == null
              ? _buildEditor(selection)
              : _buildResult(result),
        ),
        bottomNavigationBar: result == null && selection != null
            ? SafeArea(
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: FilledButton(
                  onPressed: isBusy ? null : _generateRoundedImage,
                  child: Text(isBusy ? 'Generating…' : 'Generate'),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildEditor(_Selection? selection) {
    final radiusLabel = '${(_radiusFraction * 100).round()}%';
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ToolSettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FilledButton.icon(
                  onPressed: isBusy ? null : _pickImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    selection == null ? 'Choose image' : 'Choose another image',
                  ),
                ),
                if (_statusMessage case final message?) ...[
                  const SizedBox(height: 12),
                  Text(message),
                ],
                if (selection != null) ...[
                  const SizedBox(height: 16),
                  Text('Corner radius: $radiusLabel of the shorter side'),
                  Slider(
                    value: _radiusFraction,
                    max: maxCornerRadiusFraction,
                    divisions: 50,
                    label: radiusLabel,
                    semanticFormatterCallback: (value) =>
                        '${(value * 100).round()} percent of the shorter side',
                    onChanged: isBusy
                        ? null
                        : (value) => setState(() => _radiusFraction = value),
                  ),
                  if (selection.source.multipleFrames)
                    const Text('Only the first frame will be exported.'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (selection == null)
            const EmptyImageSelection(
              message: 'Choose one image to preview rounded corners.',
            )
          else
            SizedBox(
              height: math.min(constraints.maxHeight * 0.62, 420.0),
              child: Center(
                child: _RoundedPreview(
                  selection: selection,
                  radiusFraction: _radiusFraction,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResult(ProcessedImageItem result) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Builder(
        builder: (origin) => ProcessedImageRow(
          item: result,
          previewFit: BoxFit.contain,
          showTransparency: true,
          onSave: isBusy || (!kIsWeb && result.savedCopyPath != null)
              ? null
              : _saveOne,
          onShare: isBusy
              ? null
              : () => runToolAction(
                  () => shareEditedImages([result], origin),
                  failureMessage: 'Unable to share the rounded image.',
                ),
        ),
      ),
    ],
  );
}

class _RoundedPreview extends StatelessWidget {
  const _RoundedPreview({
    required this.selection,
    required this.radiusFraction,
  });

  final _Selection selection;
  final double radiusFraction;

  @override
  Widget build(BuildContext context) {
    final source = selection.source;
    return AspectRatio(
      aspectRatio: source.size.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) => TransparencyBackground(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              cornerRadius(constraints.biggest, radiusFraction),
            ),
            child: TickerMode(
              enabled: !source.multipleFrames,
              child: ImageFilePreview(selection.file, fit: BoxFit.fill),
            ),
          ),
        ),
      ),
    );
  }
}
