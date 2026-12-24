import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:share_plus/share_plus.dart';

class CropScreen extends StatefulWidget {
  const CropScreen({
    super.key,
    this.initialPreset = CropPreset.square,
    this.screenTitle = 'Crop',
    this.completedTitle = 'Cropped Image',
    this.description = 'Crop a single image with draggable corners.',
    this.emptyTitle = 'Choose one image to start cropping',
    this.actionLabel = 'Crop image',
    this.processingLabel = 'Cropping...',
    this.successMessage = 'Crop complete.',
  });

  final CropPreset initialPreset;
  final String screenTitle;
  final String completedTitle;
  final String description;
  final String emptyTitle;
  final String actionLabel;
  final String processingLabel;
  final String successMessage;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen>
    with ToolActionState<CropScreen> {
  static const _backgroundColors = <Color>[
    Color(0xFF000000),
    Color(0xFFFFFFFF),
    Color(0xFF94A3B8),
    Color(0xFFEF4444),
    Color(0xFF3B82F6),
    Color(0xFF22C55E),
    Color(0xFFF59E0B),
  ];

  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);

  File? _selectedImage;
  Size? _imageSize;
  Rect? _cropRect;
  Rect? _imageFrame;
  late CropPreset _preset;
  ProcessedImageItem? _result;
  String? _statusMessage;
  bool _showCompletedPage = false;
  bool _fitToAspectRatio = false;
  Color _backgroundColor = _backgroundColors.first;

  @override
  void initState() {
    super.initState();
    _preset = widget.initialPreset;
  }

  Future<void> _pickImage() => runToolAction(() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (!mounted || image == null) return;
    final stagedFile = await _service.stagePickedImage(File(image.path));
    if (stagedFile == null) {
      if (mounted) {
        setState(() => _statusMessage = 'Unable to load that image.');
      }
      return;
    }
    final imageSize = await _service.getImageDimensions(stagedFile);
    if (!mounted || imageSize == null) {
      await workspace.discard(stagedFile.path);
      if (mounted) {
        setState(() => _statusMessage = 'Unable to load that image.');
      }
      return;
    }
    final previousSource = _selectedImage;
    final previousResult = _result;
    setState(() {
      _selectedImage = stagedFile;
      _imageSize = imageSize;
      _cropRect = null;
      _imageFrame = null;
      _result = null;
      _statusMessage = null;
      _showCompletedPage = false;
    });
    await workspace.discard(previousSource?.path);
    await workspace.discard(previousResult?.processedFilePath);
  }, failureMessage: 'Unable to select an image.');

  Future<void> _cropImage() => runToolAction(() async {
    final image = _selectedImage;
    final imageSize = _imageSize;
    final cropRect = _cropRect;
    final imageFrame = _imageFrame;
    if (image == null ||
        imageSize == null ||
        cropRect == null ||
        imageFrame == null ||
        imageFrame.isEmpty) {
      setState(() => _statusMessage = 'Select an image first.');
      return;
    }
    setState(() => _statusMessage = null);
    final scaleX = imageSize.width / imageFrame.width;
    final scaleY = imageSize.height / imageFrame.height;
    final x = ((cropRect.left - imageFrame.left) * scaleX).round();
    final y = ((cropRect.top - imageFrame.top) * scaleY).round();
    final width = (cropRect.width * scaleX).round();
    final height = (cropRect.height * scaleY).round();
    final ProcessedImageItem? result;
    if (_fitToAspectRatio && _preset.aspectRatio != null) {
      result = await _service.cropImageFitToAspectRatio(
        imageFile: image,
        aspectRatio: _preset.aspectRatio!,
        backgroundColor: _backgroundColor,
        circular: _preset.isCircular,
      );
    } else {
      result = await _service.cropImageByBounds(
        imageFile: image,
        x: x,
        y: y,
        width: width,
        height: height,
        circular: _preset.isCircular,
      );
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _statusMessage = result == null ? 'Crop failed.' : widget.successMessage;
      _showCompletedPage = result != null;
    });
  }, failureMessage: 'Crop failed. Try another image.');

  bool _handleBack() {
    if (isBusy) return false;
    if (_showCompletedPage) {
      final previousResult = _result;
      setState(() {
        _showCompletedPage = false;
        _result = null;
        _statusMessage = null;
      });
      unawaited(workspace.discard(previousResult?.processedFilePath));
      return false;
    }
    return true;
  }

  Future<void> _saveOne() => runToolAction(() async {
    final result = _result;
    if (result == null) return;
    final path = await _service.saveProcessedCopy(result.processedFilePath);
    if (!mounted) return;
    setState(() {
      _result = result.copyWith(savedCopyPath: path);
      _statusMessage = 'Saved cropped image.';
    });
  }, failureMessage: 'Unable to save the cropped image.');

  Future<void> _shareOne() => runToolAction(() async {
    final result = _result;
    if (result == null) return;
    await Share.shareXFiles([XFile(result.processedFilePath)]);
  }, failureMessage: 'Unable to share the cropped image.');

  void _onViewportChanged(Size viewportSize) {
    final selectedImage = _selectedImage;
    final imageSize = _imageSize;
    if (imageSize == null) return;

    final nextFrame = _fitRect(
      viewportSize: viewportSize,
      imageSize: imageSize,
    );
    final currentFrame = _imageFrame;

    if (currentFrame == nextFrame && _cropRect != null) {
      return;
    }

    final normalizedCrop = currentFrame != null && _cropRect != null
        ? Rect.fromLTWH(
            (_cropRect!.left - currentFrame.left) / currentFrame.width,
            (_cropRect!.top - currentFrame.top) / currentFrame.height,
            _cropRect!.width / currentFrame.width,
            _cropRect!.height / currentFrame.height,
          )
        : null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selectedImage != _selectedImage) return;
      setState(() {
        _imageFrame = nextFrame;
        _cropRect = normalizedCrop == null
            ? _initialCropRect(nextFrame, _preset)
            : Rect.fromLTWH(
                nextFrame.left + (normalizedCrop.left * nextFrame.width),
                nextFrame.top + (normalizedCrop.top * nextFrame.height),
                normalizedCrop.width * nextFrame.width,
                normalizedCrop.height * nextFrame.height,
              );
      });
    });
  }

  void _onPresetSelected(CropPreset preset) {
    setState(() {
      _preset = preset;
      if (preset == CropPreset.free) {
        _fitToAspectRatio = false;
      }
      if (_imageFrame != null) {
        _cropRect = _rectForPreset(
          frame: _imageFrame!,
          preset: preset,
          current: preset == CropPreset.free ? _cropRect : null,
        );
      }
    });
  }

  void _onFitToAspectRatioChanged(bool? value) {
    setState(() => _fitToAspectRatio = value ?? false);
  }

  Widget _buildFitPreview() {
    final preview = ColoredBox(
      color: _backgroundColor,
      child: ImageFilePreview(_selectedImage!, fit: BoxFit.contain),
    );

    return Center(
      child: AspectRatio(
        aspectRatio: _preset.aspectRatio!,
        child: _preset.isCircular ? ClipOval(child: preview) : preview,
      ),
    );
  }

  void _moveCropRect(Offset delta) {
    final imageFrame = _imageFrame;
    final cropRect = _cropRect;
    if (imageFrame == null || cropRect == null) return;

    final nextRect = cropRect.shift(delta);
    final dx = nextRect.left < imageFrame.left
        ? imageFrame.left - nextRect.left
        : nextRect.right > imageFrame.right
        ? imageFrame.right - nextRect.right
        : 0.0;
    final dy = nextRect.top < imageFrame.top
        ? imageFrame.top - nextRect.top
        : nextRect.bottom > imageFrame.bottom
        ? imageFrame.bottom - nextRect.bottom
        : 0.0;

    setState(() {
      final moved = nextRect.shift(Offset(dx, dy));
      _cropRect = _clampRectPositionToBounds(moved, bounds: imageFrame);
    });
  }

  void _resizeCropRect(_CropHandle handle, Offset delta) {
    final imageFrame = _imageFrame;
    final cropRect = _cropRect;
    if (imageFrame == null || cropRect == null) return;

    final currentPreset = _preset;
    final aspectRatio = currentPreset.aspectRatio;
    final minSize = math.min(
      72.0,
      math.min(imageFrame.width, imageFrame.height) * 0.25,
    );
    final nextRect = _buildResizedRect(
      current: cropRect,
      bounds: imageFrame,
      handle: handle,
      delta: delta,
      aspectRatio: aspectRatio,
      minSize: minSize,
    );

    setState(() {
      // When dragging to extreme edges, floating point math can allow a tiny
      // overflow outside the image frame; clamp to keep the overlay consistent.
      final clamped = _clampRectToBounds(
        nextRect,
        bounds: imageFrame,
        minSize: minSize,
        aspectRatio: aspectRatio,
      );
      _cropRect = clamped;

      // Aspect-ratio resizing is locked to the selected preset; avoid
      // re-detecting a different preset after the clamp.
      if (currentPreset == CropPreset.free) {
        _preset = _presetForRect(clamped, currentPreset: currentPreset);
      } else {
        _preset = currentPreset.isCircular ? CropPreset.circle : currentPreset;
      }
    });
  }

  Rect _clampRectToBounds(
    Rect rect, {
    required Rect bounds,
    required double minSize,
    required double? aspectRatio,
  }) {
    // Keep size within bounds and prevent overlay from leaking outside.
    // If aspectRatio is locked, enforce it to keep circles round.
    late final double width;
    late final double height;

    if (aspectRatio != null && aspectRatio > 0) {
      // height = width / aspectRatio
      final widthUpperBound = math.min(
        bounds.width,
        bounds.height * aspectRatio,
      );
      width = rect.width.clamp(minSize, widthUpperBound).toDouble();
      height = (width / aspectRatio).toDouble();
    } else {
      width = rect.width.clamp(minSize, bounds.width).toDouble();
      height = rect.height.clamp(minSize, bounds.height).toDouble();
    }

    final maxLeft = bounds.right - width;
    final maxTop = bounds.bottom - height;

    final left = rect.left
        .clamp(bounds.left, math.max(bounds.left, maxLeft))
        .toDouble();
    final top = rect.top
        .clamp(bounds.top, math.max(bounds.top, maxTop))
        .toDouble();

    return Rect.fromLTWH(left, top, width, height);
  }

  Rect _clampRectPositionToBounds(Rect rect, {required Rect bounds}) {
    final maxLeft = bounds.right - rect.width;
    final maxTop = bounds.bottom - rect.height;

    final left = rect.left
        .clamp(bounds.left, math.max(bounds.left, maxLeft))
        .toDouble();
    final top = rect.top
        .clamp(bounds.top, math.max(bounds.top, maxTop))
        .toDouble();

    return Rect.fromLTWH(left, top, rect.width, rect.height);
  }

  CropPreset _presetForRect(Rect rect, {required CropPreset currentPreset}) {
    if (currentPreset == CropPreset.free) {
      return CropPreset.free;
    }

    final ratio = rect.width / rect.height;
    const tolerance = 0.03;

    for (final preset in CropPreset.values) {
      final presetRatio = preset.aspectRatio;
      if (presetRatio == null || preset.isCircular) {
        continue;
      }
      if ((ratio - presetRatio).abs() <= tolerance) {
        return preset;
      }
    }

    return CropPreset.free;
  }

  Rect _fitRect({required Size viewportSize, required Size imageSize}) {
    final scale = math.min(
      viewportSize.width / imageSize.width,
      viewportSize.height / imageSize.height,
    );
    final width = imageSize.width * scale;
    final height = imageSize.height * scale;
    return Rect.fromLTWH(
      (viewportSize.width - width) / 2,
      (viewportSize.height - height) / 2,
      width,
      height,
    );
  }

  Rect _initialCropRect(Rect frame, CropPreset preset) {
    if (preset == CropPreset.free) {
      return frame;
    }

    return _largestRectForAspectRatio(frame, preset.aspectRatio ?? 1);
  }

  Rect _rectForPreset({
    required Rect frame,
    required CropPreset preset,
    required Rect? current,
  }) {
    if (current == null || preset != CropPreset.free) {
      return _initialCropRect(frame, preset);
    }

    return Rect.fromLTWH(
      current.left.clamp(frame.left, frame.right - 1),
      current.top.clamp(frame.top, frame.bottom - 1),
      current.width.clamp(1, frame.width),
      current.height.clamp(1, frame.height),
    );
  }

  Rect _largestRectForAspectRatio(Rect frame, double ratio) {
    const visualInset = 2.0;
    final safeFrame = frame.deflate(visualInset);
    final frameRatio = safeFrame.width / safeFrame.height;
    final width = frameRatio > ratio
        ? safeFrame.height * ratio
        : safeFrame.width;
    final height = frameRatio > ratio
        ? safeFrame.height
        : safeFrame.width / ratio;

    return Rect.fromLTWH(
      safeFrame.center.dx - (width / 2),
      safeFrame.center.dy - (height / 2),
      width,
      height,
    );
  }

  Rect _buildResizedRect({
    required Rect current,
    required Rect bounds,
    required _CropHandle handle,
    required Offset delta,
    required double? aspectRatio,
    required double minSize,
  }) {
    if (aspectRatio == null) {
      switch (handle) {
        case _CropHandle.topLeft:
          return Rect.fromLTRB(
            (current.left + delta.dx).clamp(
              bounds.left,
              current.right - minSize,
            ),
            (current.top + delta.dy).clamp(
              bounds.top,
              current.bottom - minSize,
            ),
            current.right,
            current.bottom,
          );
        case _CropHandle.topRight:
          return Rect.fromLTRB(
            current.left,
            (current.top + delta.dy).clamp(
              bounds.top,
              current.bottom - minSize,
            ),
            (current.right + delta.dx).clamp(
              current.left + minSize,
              bounds.right,
            ),
            current.bottom,
          );
        case _CropHandle.bottomLeft:
          return Rect.fromLTRB(
            (current.left + delta.dx).clamp(
              bounds.left,
              current.right - minSize,
            ),
            current.top,
            current.right,
            (current.bottom + delta.dy).clamp(
              current.top + minSize,
              bounds.bottom,
            ),
          );
        case _CropHandle.bottomRight:
          return Rect.fromLTRB(
            current.left,
            current.top,
            (current.right + delta.dx).clamp(
              current.left + minSize,
              bounds.right,
            ),
            (current.bottom + delta.dy).clamp(
              current.top + minSize,
              bounds.bottom,
            ),
          );
      }
    }

    final anchor = switch (handle) {
      _CropHandle.topLeft => current.bottomRight,
      _CropHandle.topRight => current.bottomLeft,
      _CropHandle.bottomLeft => current.topRight,
      _CropHandle.bottomRight => current.topLeft,
    };
    final movedPoint = switch (handle) {
      _CropHandle.topLeft => current.topLeft + delta,
      _CropHandle.topRight => current.topRight + delta,
      _CropHandle.bottomLeft => current.bottomLeft + delta,
      _CropHandle.bottomRight => current.bottomRight + delta,
    };

    final maxWidth = switch (handle) {
      _CropHandle.topLeft || _CropHandle.bottomLeft => anchor.dx - bounds.left,
      _CropHandle.topRight ||
      _CropHandle.bottomRight => bounds.right - anchor.dx,
    };
    final maxHeight = switch (handle) {
      _CropHandle.topLeft || _CropHandle.topRight => anchor.dy - bounds.top,
      _CropHandle.bottomLeft ||
      _CropHandle.bottomRight => bounds.bottom - anchor.dy,
    };

    var width = (anchor.dx - movedPoint.dx).abs().clamp(minSize, maxWidth);
    var height = width / aspectRatio;
    if (height > maxHeight) {
      height = maxHeight;
      width = height * aspectRatio;
    }

    if (height < minSize) {
      height = minSize;
      width = height * aspectRatio;
    }

    if (width < minSize) {
      width = minSize;
      height = width / aspectRatio;
    }

    return switch (handle) {
      _CropHandle.topLeft => Rect.fromLTWH(
        anchor.dx - width,
        anchor.dy - height,
        width,
        height,
      ),
      _CropHandle.topRight => Rect.fromLTWH(
        anchor.dx,
        anchor.dy - height,
        width,
        height,
      ),
      _CropHandle.bottomLeft => Rect.fromLTWH(
        anchor.dx - width,
        anchor.dy,
        width,
        height,
      ),
      _CropHandle.bottomRight => Rect.fromLTWH(
        anchor.dx,
        anchor.dy,
        width,
        height,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_showCompletedPage,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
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
          title: Text(
            _showCompletedPage ? widget.completedTitle : widget.screenTitle,
          ),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _showCompletedPage
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                        child: _result == null
                            ? const ToolPlaceholder(title: 'Crop failed.')
                            : ListView(
                                children: [
                                  ProcessedImageRow(
                                    item: _result!,
                                    onSave: isBusy ? null : _saveOne,
                                    onShare: isBusy ? null : _shareOne,
                                  ),
                                ],
                              ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Card(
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
                                const SizedBox(height: 14),
                                Text(
                                  widget.description,
                                  style: TextStyle(
                                    color: Color(0xFF475569),
                                    fontWeight: FontWeight.w500,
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
                      Expanded(
                        child: _selectedImage == null
                            ? ToolPlaceholder(title: widget.emptyTitle)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Card(
                                      clipBehavior: Clip.antiAlias,
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: LayoutBuilder(
                                          builder: (context, constraints) {
                                            _onViewportChanged(
                                              constraints.biggest,
                                            );

                                            final imageFrame = _imageFrame;
                                            final cropRect = _cropRect;
                                            if (imageFrame == null ||
                                                cropRect == null) {
                                              return const SizedBox.shrink();
                                            }

                                            return Stack(
                                              children: [
                                                if (!_fitToAspectRatio)
                                                  Positioned.fromRect(
                                                    rect: imageFrame,
                                                    child: ImageFilePreview(
                                                      _selectedImage!,
                                                      fit: BoxFit.fill,
                                                    ),
                                                  ),
                                                if (_fitToAspectRatio &&
                                                    _preset.aspectRatio != null)
                                                  Positioned.fill(
                                                    child: _buildFitPreview(),
                                                  ),
                                                if (!_fitToAspectRatio) ...[
                                                  Positioned.fill(
                                                    child: IgnorePointer(
                                                      child: CustomPaint(
                                                        painter:
                                                            _CropOverlayPainter(
                                                              cropRect:
                                                                  cropRect,
                                                              isCircular: _preset
                                                                  .isCircular,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                  Positioned.fromRect(
                                                    rect: cropRect,
                                                    child: GestureDetector(
                                                      onPanUpdate: (details) {
                                                        if (!isBusy) {
                                                          _moveCropRect(
                                                            details.delta,
                                                          );
                                                        }
                                                      },
                                                      child: Container(
                                                        decoration: BoxDecoration(
                                                          border: Border.all(
                                                            color: Colors.white,
                                                            width: 2,
                                                          ),
                                                          shape:
                                                              _preset.isCircular
                                                              ? BoxShape.circle
                                                              : BoxShape
                                                                    .rectangle,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  ..._CropHandle.values.map(
                                                    (
                                                      handle,
                                                    ) => _CropHandleWidget(
                                                      handle: handle,
                                                      rect: cropRect,
                                                      onPanUpdate: (details) {
                                                        if (isBusy) return;
                                                        _resizeCropRect(
                                                          handle,
                                                          details.delta,
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'Aspect Ratio',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    height: 44,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: CropPreset.values.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 8),
                                      itemBuilder: (context, index) {
                                        final preset = CropPreset.values[index];
                                        final isSelected = preset == _preset;
                                        return ChoiceChip(
                                          label: Text(preset.label),
                                          selected: isSelected,
                                          onSelected: isBusy
                                              ? null
                                              : (_) =>
                                                    _onPresetSelected(preset),
                                          showCheckmark: false,
                                        );
                                      },
                                    ),
                                  ),
                                  if (_preset.aspectRatio != null) ...[
                                    const SizedBox(height: 12),
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      value: _fitToAspectRatio,
                                      onChanged: isBusy
                                          ? null
                                          : _onFitToAspectRatioChanged,
                                      title: const Text(
                                        'Fit to aspect ratio',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (_fitToAspectRatio) ...[
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Background color',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        height: 40,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: _backgroundColors.length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(width: 10),
                                          itemBuilder: (context, index) {
                                            final color =
                                                _backgroundColors[index];
                                            final isSelected =
                                                color == _backgroundColor;
                                            return GestureDetector(
                                              onTap: isBusy
                                                  ? null
                                                  : () => setState(
                                                      () => _backgroundColor =
                                                          color,
                                                    ),
                                              child: Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  color: color,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: isSelected
                                                        ? Theme.of(
                                                            context,
                                                          ).colorScheme.primary
                                                        : const Color(
                                                            0xFFCBD5E1,
                                                          ),
                                                    width: isSelected ? 3 : 1.5,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton(
                                      onPressed: isBusy ? null : _cropImage,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child: Text(
                                          isBusy
                                              ? widget.processingLabel
                                              : widget.actionLabel,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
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

enum _CropHandle { topLeft, topRight, bottomLeft, bottomRight }

class _CropHandleWidget extends StatelessWidget {
  const _CropHandleWidget({
    required this.handle,
    required this.rect,
    required this.onPanUpdate,
  });

  final _CropHandle handle;
  final Rect rect;
  final GestureDragUpdateCallback onPanUpdate;

  static const double _handleSize = 34;
  static const double _handleRadius = _handleSize / 2;

  @override
  Widget build(BuildContext context) {
    final position = switch (handle) {
      _CropHandle.topLeft => rect.topLeft,
      _CropHandle.topRight => rect.topRight,
      _CropHandle.bottomLeft => rect.bottomLeft,
      _CropHandle.bottomRight => rect.bottomRight,
    };

    return Positioned(
      left: position.dx - _handleRadius,
      top: position.dy - _handleRadius,
      child: GestureDetector(
        onPanUpdate: onPanUpdate,
        child: Container(
          width: _handleSize,
          height: _handleSize,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(_handleRadius),
            border: Border.all(color: const Color(0xFF0F172A), width: 1.5),
          ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({required this.cropRect, required this.isCircular});

  final Rect cropRect;
  final bool isCircular;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect ||
        oldDelegate.isCircular != isCircular;
  }
}
