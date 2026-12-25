import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_info/service/image_info_service.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class ImageInfoScreen extends StatefulWidget {
  const ImageInfoScreen({super.key});

  @override
  State<ImageInfoScreen> createState() => _ImageInfoScreenState();
}

class _ImageInfoScreenState extends State<ImageInfoScreen>
    with ToolActionState<ImageInfoScreen> {
  final _picker = ImagePicker();
  ({File file, String name, ImageDetails details})? _selection;

  Future<void> _pick() => runToolAction(() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (!mounted || picked == null) return;
    final source = await workspace.picked(picked);
    final ImageDetails details;
    try {
      details = await inspectImage(source.path, workspace: workspace);
    } on ConversionInputIssue catch (issue) {
      await workspace.discard(source.path);
      showToolMessage(issue.message);
      return;
    }
    if (!mounted) return;
    final staged = await workspace.stage(source, 'image_info');
    if (!mounted) return;
    final previous = _selection;
    setState(
      () => _selection = (file: staged, name: picked.name, details: details),
    );
    await workspace.discard(previous?.file.path);
  }, failureMessage: 'Unable to load this image. Try another file.');

  @override
  Widget build(BuildContext context) {
    final selection = _selection;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Image Info'),
        actions: const [AppBarMenuButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ToolSettingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton.icon(
                    onPressed: isBusy ? null : _pick,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(
                      selection == null
                          ? 'Choose image'
                          : 'Choose another image',
                    ),
                  ),
                  if (isBusy) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (selection == null)
              const EmptyImageSelection(
                message: 'Choose an image to view its details.',
              )
            else
              ToolSettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 200,
                      child: ImageFilePreview(
                        selection.file,
                        fit: BoxFit.contain,
                      ),
                    ),
                    _detail('File name', selection.name),
                    _detail('Format', selection.details.format),
                    _detail(
                      'Dimensions',
                      pixelSizeLabel(selection.details.dimensions),
                    ),
                    _detail('File size', '${selection.details.bytes} bytes'),
                    const Divider(),
                    Text(
                      'EXIF',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (selection.details.exif.isEmpty)
                      const Text('No supported EXIF details found.')
                    else
                      for (final entry in selection.details.exif.entries)
                        _detail(entry.key, entry.value),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, String value) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: SelectableText(value),
  );
}
