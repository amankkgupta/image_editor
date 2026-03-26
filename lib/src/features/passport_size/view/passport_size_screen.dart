import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:share_plus/share_plus.dart';

class PassportSizeScreen extends StatefulWidget {
  const PassportSizeScreen({super.key});

  @override
  State<PassportSizeScreen> createState() => _PassportSizeScreenState();
}

class _PassportSizeScreenState extends State<PassportSizeScreen> {
  final _picker = ImagePicker();
  final _service = ImageToolsService();

  static const _passportRatio = 35 / 45;

  File? _selectedImage;
  Size? _imageSize;
  Rect? _previewRect;
  ProcessedImageItem? _result;
  bool _showCompletedPage = false;
  bool _isProcessing = false;
  String? _statusMessage;

  Future<void> _pickImage() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (image == null) {
      return;
    }

    final file = File(image.path);
    final imageSize = await _service.getImageDimensions(file);
    if (imageSize == null) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Unable to load that image.');
      return;
    }

    setState(() {
      _selectedImage = file;
      _imageSize = imageSize;
      _result = null;
      _showCompletedPage = false;
      _statusMessage = null;
    });
  }

  Future<void> _generatePassportImage() async {
    final image = _selectedImage;
    if (image == null) {
      setState(() => _statusMessage = 'Choose one image first.');
      return;
    }

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Generating passport-size image...';
    });

    final result = await _service.generatePassportSize(imageFile: image);
    if (!mounted) {
      return;
    }

    setState(() {
      _result = result;
      _showCompletedPage = result != null;
      _isProcessing = false;
      _statusMessage = result == null ? 'Generation failed.' : 'Passport-size image ready.';
    });
  }

  Future<void> _saveOne() async {
    final result = _result;
    if (result == null) return;
    final path = await _service.saveProcessedCopy(result.processedFilePath);
    setState(() {
      _result = result.copyWith(savedCopyPath: path);
      _statusMessage = 'Passport image saved.';
    });
  }

  Future<void> _replaceOne() async {
    final result = _result;
    if (result == null) return;
    final path = await _service.replaceOriginalWithProcessed(
      processedPath: result.processedFilePath,
      originalPath: result.originalFile.path,
    );
    setState(() {
      _result = result.copyWith(replacedOriginal: true, savedCopyPath: path);
      _statusMessage = 'Original deleted and passport image saved.';
    });
  }

  Future<void> _shareOne() async {
    final result = _result;
    if (result == null) return;
    await Share.shareXFiles([XFile(result.processedFilePath)]);
    if (!mounted) return;
    setState(() => _statusMessage = 'Passport image shared.');
  }

  bool _handleBack() {
    if (_showCompletedPage) {
      setState(() => _showCompletedPage = false);
      return false;
    }
    return true;
  }

  void _updatePreviewRect(Size viewportSize) {
    final imageSize = _imageSize;
    if (imageSize == null) return;

    final frame = _fitRect(viewportSize: viewportSize, imageSize: imageSize);
    final nextRect = _largestRectForAspectRatio(frame, _passportRatio);
    if (_previewRect == nextRect) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _previewRect = nextRect);
    });
  }

  Rect _fitRect({
    required Size viewportSize,
    required Size imageSize,
  }) {
    final scale = (viewportSize.width / imageSize.width) <
            (viewportSize.height / imageSize.height)
        ? viewportSize.width / imageSize.width
        : viewportSize.height / imageSize.height;
    final width = imageSize.width * scale;
    final height = imageSize.height * scale;
    return Rect.fromLTWH(
      (viewportSize.width - width) / 2,
      (viewportSize.height - height) / 2,
      width,
      height,
    );
  }

  Rect _largestRectForAspectRatio(Rect frame, double ratio) {
    const visualInset = 2.0;
    final safeFrame = frame.deflate(visualInset);
    final frameRatio = safeFrame.width / safeFrame.height;
    final width = frameRatio > ratio ? safeFrame.height * ratio : safeFrame.width;
    final height = frameRatio > ratio ? safeFrame.height : safeFrame.width / ratio;

    return Rect.fromLTWH(
      safeFrame.center.dx - (width / 2),
      safeFrame.center.dy - (height / 2),
      width,
      height,
    );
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
          title: Text(_showCompletedPage ? 'Passport Image' : 'Passport Size'),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _showCompletedPage
                ? ListView(
                    children: [
                      if (_statusMessage != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      ProcessedImageRow(
                        item: _result!,
                        onSave: _saveOne,
                        onReplace: _replaceOne,
                        onShare: _shareOne,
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
                                onPressed: _pickImage,
                                icon: const Icon(Icons.add_photo_alternate_outlined),
                                label: Text(
                                  _selectedImage == null
                                      ? 'Choose image'
                                      : 'Choose another image',
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'Uses a standard 3.5 cm x 4.5 cm passport crop preview.',
                                style: TextStyle(
                                  color: Color(0xFF475569),
                                  fontWeight: FontWeight.w500,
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
                                title: 'Choose one image to preview passport crop',
                              )
                            : Card(
                                clipBehavior: Clip.antiAlias,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      _updatePreviewRect(constraints.biggest);
                                      final previewRect = _previewRect;
                                      if (previewRect == null) {
                                        return const SizedBox.shrink();
                                      }

                                      return Stack(
                                        children: [
                                          Positioned.fill(
                                            child: Image.file(
                                              _selectedImage!,
                                              fit: BoxFit.contain,
                                            ),
                                          ),
                                          Positioned.fromRect(
                                            rect: previewRect,
                                            child: IgnorePointer(
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 2,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _isProcessing ? null : _generatePassportImage,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(
                              _isProcessing ? 'Generating...' : 'Generate',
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
