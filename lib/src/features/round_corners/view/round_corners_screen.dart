import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:share_plus/share_plus.dart';

class RoundCornersScreen extends StatefulWidget {
  const RoundCornersScreen({super.key});

  @override
  State<RoundCornersScreen> createState() => _RoundCornersScreenState();
}

class _RoundCornersScreenState extends State<RoundCornersScreen>
    with ToolActionState<RoundCornersScreen> {
  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);

  File? _selectedImage;
  Size? _imageSize;
  ProcessedImageItem? _result;
  double _radiusPercent = 0.24;
  bool _showCompletedPage = false;
  String? _statusMessage;

  Future<void> _pickImage() => runToolAction(() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (!mounted || image == null) return;
    final file = File(image.path);
    final imageSize = await _service.getImageDimensions(file);
    if (!mounted) return;
    if (imageSize == null) {
      setState(() => _statusMessage = 'Unable to load that image.');
      return;
    }
    final previousResult = _result;
    setState(() {
      _selectedImage = file;
      _imageSize = imageSize;
      _result = null;
      _showCompletedPage = false;
      _statusMessage = null;
    });
    await workspace.discard(previousResult?.processedFilePath);
  }, failureMessage: 'Unable to select an image.');

  Future<void> _generateRoundedImage() => runToolAction(() async {
    final image = _selectedImage;
    if (image == null) {
      setState(() => _statusMessage = 'Choose one image first.');
      return;
    }
    setState(() => _statusMessage = null);
    final result = await _service.roundCornersImage(
      imageFile: image,
      radiusPercent: _radiusPercent,
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _showCompletedPage = result != null;
      _statusMessage = result == null
          ? 'Generation failed.'
          : 'Rounded image ready.';
    });
  }, failureMessage: 'Unable to generate rounded corners. Try another image.');

  Future<void> _saveOne() => runToolAction(() async {
    final result = _result;
    if (result == null) return;
    final path = await _service.saveProcessedCopy(result.processedFilePath);
    if (!mounted) return;
    setState(() => _result = result.copyWith(savedCopyPath: path));
  }, failureMessage: 'Unable to save the rounded image.');

  Future<void> _shareOne() => runToolAction(() async {
    final result = _result;
    if (result == null) return;
    await Share.shareXFiles([XFile(result.processedFilePath)]);
  }, failureMessage: 'Unable to share the rounded image.');

  bool _handleBack() {
    if (isBusy) return false;
    if (_showCompletedPage) {
      final previousResult = _result;
      setState(() {
        _showCompletedPage = false;
        _result = null;
      });
      unawaited(workspace.discard(previousResult?.processedFilePath));
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_showCompletedPage,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_handleBack() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () {
              if (_handleBack() && context.mounted) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(_showCompletedPage ? 'Rounded Image' : 'Round Corners'),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _showCompletedPage
                ? ListView(
                    children: [
                      ProcessedImageRow(
                        item: _result!,
                        onSave: isBusy ? null : _saveOne,
                        onShare: isBusy ? null : _shareOne,
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FilledButton.icon(
                                onPressed: isBusy ? null : _pickImage,
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                ),
                                label: Text(
                                  _selectedImage == null
                                      ? 'Choose image'
                                      : 'Choose another image',
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Corner radius: ${(_radiusPercent * 100).round()}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    overlayShape:
                                        SliderComponentShape.noOverlay,
                                  ),
                                  child: Slider(
                                    value: _radiusPercent,
                                    min: 0,
                                    max: 2,
                                    divisions: 200,
                                    padding: EdgeInsets.zero,
                                    onChanged: isBusy
                                        ? null
                                        : (value) {
                                            setState(
                                              () => _radiusPercent = value,
                                            );
                                          },
                                  ),
                                ),
                              ),
                            ],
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
                      Expanded(
                        child: _selectedImage == null
                            ? const ToolPlaceholder(
                                title:
                                    'Choose one image to preview rounded corners',
                              )
                            : Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                    children: [
                                      Expanded(
                                        child: Center(
                                          child: _RoundedPreview(
                                            imageFile: _selectedImage!,
                                            imageSize: _imageSize!,
                                            radiusPercent: _radiusPercent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      SizedBox(
                                        width: double.infinity,
                                        child: FilledButton(
                                          onPressed: isBusy
                                              ? null
                                              : _generateRoundedImage,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 14,
                                            ),
                                            child: Text(
                                              isBusy
                                                  ? 'Generating...'
                                                  : 'Generate',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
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

class _RoundedPreview extends StatelessWidget {
  const _RoundedPreview({
    required this.imageFile,
    required this.imageSize,
    required this.radiusPercent,
  });

  final File imageFile;
  final Size imageSize;
  final double radiusPercent;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: imageSize.width / imageSize.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxRadius =
              (constraints.biggest.shortestSide * 0.25) * radiusPercent;
          return ClipRRect(
            borderRadius: BorderRadius.circular(maxRadius),
            child: ImageFilePreview(imageFile, fit: BoxFit.cover),
          );
        },
      ),
    );
  }
}
