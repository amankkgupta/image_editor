import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_format.dart';
import 'package:imageeditor/src/features/image_tools/view/edit_background_control.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class CropScreen extends StatefulWidget {
  const CropScreen({super.key}) : _passport = false;
  const CropScreen.passport({super.key}) : _passport = true;

  final bool _passport;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

typedef _Selection = ({File file, String name, EditSource source});

class _CropScreenState extends State<CropScreen>
    with ToolActionState<CropScreen> {
  final _picker = ImagePicker();
  late final _service = ImageToolsService(workspace: workspace);
  late CropPreset _preset = widget._passport
      ? CropPreset.passport
      : CropPreset.square;

  _Selection? _selection;
  EditOrientation _orientation = const EditOrientation();
  Size get _sourceSize => _orientation.displaySize(_selection!.source.size);
  Rect? _cropRect;
  ProcessedImageItem? _result;
  String? _statusMessage;
  bool _pad = false;
  Color _background = Colors.white;

  String get _imageLabel =>
      widget._passport ? 'passport image' : 'cropped image';
  String get _successMessage =>
      widget._passport ? 'Passport image ready.' : 'Crop complete.';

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
      _orientation = const EditOrientation();
      _cropRect = largestCrop(source.size, _preset.aspectRatio);
      _statusMessage = null;
    });
    await workspace.discard(previous?.file.path);
  }, failureMessage: 'Unable to select an image.');

  Future<void> _cropImage() => runToolAction(() async {
    final selection = _selection;
    if (selection == null) return;
    final ProcessedImageItem? result;
    try {
      if (widget._passport) {
        result = await _service.generatePassportPhoto(
          imageFile: selection.file,
          crop: _cropRect!,
          originalName: selection.name,
        );
      } else if (_pad) {
        result = await _service.cropImageFitToAspectRatio(
          imageFile: selection.file,
          aspectRatio: _preset.aspectRatio!,
          backgroundColor: _background,
          circular: _preset.isCircular,
          originalName: selection.name,
          orientation: _orientation,
        );
      } else {
        final crop = cropPixels(_cropRect!, _sourceSize);
        result = await _service.cropImageByBounds(
          imageFile: selection.file,
          x: crop.x,
          y: crop.y,
          width: crop.width,
          height: crop.height,
          circular: _preset.isCircular,
          background: _background,
          originalName: selection.name,
          orientation: _orientation,
        );
      }
    } on ConversionInputIssue catch (issue) {
      if (mounted) setState(() => _statusMessage = issue.message);
      return;
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _statusMessage = result == null ? 'Crop failed.' : _successMessage;
    });
  }, failureMessage: 'Unable to create the $_imageLabel. Try another image.');

  void _backToEditor() {
    if (isBusy) return;
    final previous = _result;
    if (previous == null) return;
    setState(() {
      _result = null;
      _statusMessage = null;
    });
    unawaited(workspace.discard(previous.processedFilePath));
  }

  Future<void> _saveOne() => runToolAction(() async {
    final result = _result;
    if (result == null || (!kIsWeb && result.savedCopyPath != null)) return;
    final path = await _service.saveProcessedCopy(
      result.processedFilePath,
      fileName: result.fileName,
      preserveExisting: true,
    );
    if (!mounted) return;
    setState(() {
      _result = result.copyWith(savedCopyPath: path);
      _statusMessage = 'Saved $_imageLabel.';
    });
  }, failureMessage: 'Unable to save the $_imageLabel.');

  void _changeOrientation(EditOrientation orientation, {bool recenter = true}) {
    setState(() {
      _orientation = orientation;
      if (recenter) _cropRect = largestCrop(_sourceSize, _preset.aspectRatio);
      _statusMessage = null;
    });
  }

  void _selectPreset(CropPreset preset) {
    if (_preset == preset) return;
    setState(() {
      _preset = preset;
      _statusMessage = null;
      if (preset == CropPreset.free) {
        _pad = false;
      } else {
        _cropRect = largestCrop(_sourceSize, preset.aspectRatio);
      }
    });
  }

  void _moveCrop(Offset delta) {
    final source = _sourceSize;
    final crop = _cropRect!;
    setState(
      () => _cropRect = Rect.fromLTWH(
        (crop.left + delta.dx).clamp(0, math.max(0, source.width - crop.width)),
        (crop.top + delta.dy).clamp(
          0,
          math.max(0, source.height - crop.height),
        ),
        crop.width,
        crop.height,
      ),
    );
  }

  void _dragCorner(_CropCorner corner, Offset delta) {
    final source = _sourceSize;
    final crop = _cropRect!;
    final anchor = corner.opposite.point(crop);
    final moved = corner.point(crop) + delta;
    final direction = corner.direction;
    final availableWidth = math.max(
      0.0,
      direction.dx < 0 ? anchor.dx : source.width - anchor.dx,
    );
    final availableHeight = math.max(
      0.0,
      direction.dy < 0 ? anchor.dy : source.height - anchor.dy,
    );
    final requestedWidth = (moved.dx - anchor.dx) * direction.dx;
    final requestedHeight = (moved.dy - anchor.dy) * direction.dy;
    final ratio = _preset.aspectRatio;
    final double width;
    final double height;
    if (ratio == null) {
      width = requestedWidth.clamp(math.min(1, availableWidth), availableWidth);
      height = requestedHeight.clamp(
        math.min(1, availableHeight),
        availableHeight,
      );
    } else {
      final maximum = math.min(availableWidth / ratio, availableHeight);
      final projected =
          (requestedWidth * ratio + requestedHeight) / (ratio * ratio + 1);
      height = projected.clamp(
        math.min(maximum, math.max(1, 1 / ratio)),
        maximum,
      );
      width = height * ratio;
    }
    final next = anchor + Offset(width * direction.dx, height * direction.dy);
    setState(() => _cropRect = Rect.fromPoints(anchor, next));
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final selection = _selection;
    final padding = selection != null && _pad
        ? paddedDimensions(_sourceSize, _preset.aspectRatio!)
        : null;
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
          title: Text(
            widget._passport
                ? (result == null ? 'Passport Size' : 'Passport Image')
                : (result == null ? 'Crop' : 'Cropped Image'),
          ),
          actions: const [AppBarMenuButton()],
        ),
        body: SafeArea(
          child: result == null ? _buildEditor(padding) : _buildResult(result),
        ),
        bottomNavigationBar: result == null && selection != null
            ? _buildCropAction(padding)
            : null,
      ),
    );
  }

  Widget _buildEditor(({PixelSize canvas, PixelSize content})? padding) {
    final selection = _selection;
    if (selection == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ToolSettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _chooseImage(),
                if (_statusMessage case final message?) ...[
                  const SizedBox(height: 8),
                  Text(message),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          EmptyImageSelection(
            message: widget._passport
                ? 'Choose a photo for a $passportPhotoWidth × $passportPhotoHeight px image.'
                : 'Choose one image to start cropping',
          ),
        ],
      );
    }
    final preview = _buildPreview(selection, padding);
    final controls = _buildControls(selection);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: preview),
              SizedBox(width: 336, child: controls),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: preview),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.58,
              ),
              child: controls,
            ),
          ],
        );
      },
    );
  }

  Widget _chooseImage() => FilledButton.icon(
    onPressed: isBusy ? null : _pickImage,
    icon: const Icon(Icons.add_photo_alternate_outlined),
    label: Text(_selection == null ? 'Choose image' : 'Choose another image'),
  );

  Widget _buildCropAction(({PixelSize canvas, PixelSize content})? padding) {
    final PixelSize size;
    if (widget._passport) {
      size = (width: passportPhotoWidth, height: passportPhotoHeight);
    } else if (padding != null) {
      size = padding.canvas;
    } else {
      final crop = cropPixels(_cropRect!, _sourceSize);
      size = (width: crop.width, height: crop.height);
    }
    final validSize = isValidOutputSize(size.width, size.height);
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget._passport
                ? '${pixelSizeLabel(size)} · ${_selection!.source.format.label}'
                : padding == null
                ? 'Output ${pixelSizeLabel(size)}'
                : 'Canvas ${pixelSizeLabel(size)} · Image ${pixelSizeLabel(padding.content)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (!validSize) const Text(outputSizeHelp),
          if (_statusMessage case final message?) Text(message),
          const SizedBox(height: 4),
          FilledButton(
            onPressed: isBusy || !validSize ? null : _cropImage,
            child: Text(
              widget._passport
                  ? (isBusy ? 'Generating…' : 'Generate')
                  : (isBusy ? 'Cropping...' : 'Crop image'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls(_Selection selection) {
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        ToolSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _chooseImage(),
              const SizedBox(height: 8),
              Text(
                selection.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (selection.source.multipleFrames)
                const Text('Only the first frame will be exported.'),
              const SizedBox(height: 12),
              if (widget._passport)
                const Text(
                  'Drag the frame to move it. Drag a corner to resize it.',
                )
              else ...[
                _buildOrientationControls(),
                ..._buildCropOptions(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrientationControls() => Wrap(
    children: [
      IconButton(
        tooltip: 'Rotate left',
        onPressed: isBusy
            ? null
            : () => _changeOrientation(_orientation.rotate(-1)),
        icon: const Icon(Icons.rotate_left),
      ),
      IconButton(
        tooltip: 'Rotate right',
        onPressed: isBusy
            ? null
            : () => _changeOrientation(_orientation.rotate(1)),
        icon: const Icon(Icons.rotate_right),
      ),
      IconButton(
        tooltip: 'Flip horizontally',
        onPressed: isBusy
            ? null
            : () => _changeOrientation(
                _orientation.mirror(horizontal: true),
                recenter: false,
              ),
        icon: const Icon(Icons.flip),
      ),
      IconButton(
        tooltip: 'Flip vertically',
        onPressed: isBusy
            ? null
            : () => _changeOrientation(
                _orientation.mirror(horizontal: false),
                recenter: false,
              ),
        icon: const RotatedBox(quarterTurns: 1, child: Icon(Icons.flip)),
      ),
      IconButton(
        tooltip: 'Reset orientation',
        onPressed: isBusy || _orientation.isIdentity
            ? null
            : () => _changeOrientation(const EditOrientation()),
        icon: const Icon(Icons.restart_alt),
      ),
    ],
  );

  List<Widget> _buildCropOptions() => [
    const Text('Aspect ratio', style: TextStyle(fontWeight: FontWeight.w600)),
    SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: CropPreset.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final preset = CropPreset.values[index];
          return ChoiceChip(
            label: Text(preset.label),
            selected: preset == _preset,
            onSelected: isBusy ? null : (_) => _selectPreset(preset),
            showCheckmark: false,
          );
        },
      ),
    ),
    if (_preset.aspectRatio != null)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Pad to aspect ratio'),
        value: _pad,
        onChanged: isBusy
            ? null
            : (value) => setState(() {
                _pad = value ?? false;
                _statusMessage = null;
              }),
      ),
    if (_preset == CropPreset.free)
      TextButton(
        onPressed: isBusy
            ? null
            : () => setState(() {
                _cropRect = largestCrop(_sourceSize, null);
                _statusMessage = null;
              }),
        child: const Text('Use full image'),
      ),
    if (_pad ||
        (_preset.isCircular && _selection!.source.format == RasterFormat.jpeg))
      EditBackgroundControl(
        background: _background,
        onBackgroundChanged: isBusy
            ? null
            : (value) => setState(() => _background = value),
      ),
  ];

  Widget _buildPreview(
    _Selection selection,
    ({PixelSize canvas, PixelSize content})? padding,
  ) {
    final source = _sourceSize;
    final canvas = padding?.canvas;
    final displaySize = canvas == null
        ? source
        : Size(canvas.width.toDouble(), canvas.height.toDouble());

    return ColoredBox(
      color: const Color(0xFF172030),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          if (viewport.isEmpty) return const SizedBox.shrink();
          const handleRoom = 54.0;
          final scale = math.min(
            math.max(1, viewport.width - 2 * handleRoom) / displaySize.width,
            math.max(1, viewport.height - 2 * handleRoom) / displaySize.height,
          );
          final frame = Rect.fromCenter(
            center: viewport.center(Offset.zero),
            width: displaySize.width * scale,
            height: displaySize.height * scale,
          );
          final preview = TickerMode(
            enabled: !selection.source.multipleFrames,
            child: Transform.scale(
              scaleX: _orientation.flipHorizontal ? -1 : 1,
              scaleY: _orientation.flipVertical ? -1 : 1,
              child: RotatedBox(
                quarterTurns: _orientation.quarterTurns,
                child: ImageFilePreview(selection.file, fit: BoxFit.fill),
              ),
            ),
          );
          final opaque = selection.source.format == RasterFormat.jpeg;
          final image = widget._passport
              ? ColoredBox(color: _background, child: preview)
              : preview;
          if (padding != null) {
            final width = padding.content.width * scale;
            final height = padding.content.height * scale;
            final fitted = DecoratedBox(
              decoration: BoxDecoration(
                border: Border.symmetric(
                  horizontal: BorderSide(
                    color: _background,
                    width: (frame.height - height) / 2,
                    style: frame.height > height
                        ? BorderStyle.solid
                        : BorderStyle.none,
                  ),
                  vertical: BorderSide(
                    color: _background,
                    width: (frame.width - width) / 2,
                    style: frame.width > width
                        ? BorderStyle.solid
                        : BorderStyle.none,
                  ),
                ),
              ),
              child: Center(
                child: SizedBox(width: width, height: height, child: image),
              ),
            );
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: frame,
                  child: _preset.isCircular
                      ? ColoredBox(
                          color: opaque ? _background : Colors.transparent,
                          child: ClipOval(child: fitted),
                        )
                      : fitted,
                ),
              ],
            );
          }

          final crop = _cropRect!;
          final cropFrame = Rect.fromLTWH(
            frame.left + crop.left * scale,
            frame.top + crop.top * scale,
            crop.width * scale,
            crop.height * scale,
          );
          return Stack(
            children: [
              Positioned.fromRect(rect: frame, child: image),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _CropOverlay(frame, cropFrame, _preset.isCircular),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: cropFrame.center,
                  width: math.max(18, cropFrame.width),
                  height: math.max(18, cropFrame.height),
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: isBusy
                      ? null
                      : (event) => _moveCrop(event.delta / scale),
                ),
              ),
              for (final corner in _CropCorner.values)
                _CropHandle(
                  corner: corner,
                  crop: cropFrame,
                  onDrag: isBusy
                      ? null
                      : (delta) => _dragCorner(corner, delta / scale),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildResult(ProcessedImageItem result) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text(_statusMessage ?? _successMessage),
      const SizedBox(height: 12),
      Builder(
        builder: (origin) => ProcessedImageRow(
          item: result,
          previewFit: widget._passport ? BoxFit.contain : BoxFit.cover,
          onSave: isBusy || (!kIsWeb && result.savedCopyPath != null)
              ? null
              : _saveOne,
          onShare: isBusy
              ? null
              : () => runToolAction(
                  () => shareEditedImages([result], origin),
                  failureMessage: 'Unable to share the $_imageLabel.',
                ),
        ),
      ),
    ],
  );
}

enum _CropCorner {
  topLeft('Top left', Offset(-1, -1)),
  topRight('Top right', Offset(1, -1)),
  bottomLeft('Bottom left', Offset(-1, 1)),
  bottomRight('Bottom right', Offset(1, 1));

  const _CropCorner(this.label, this.direction);

  final String label;

  final Offset direction;

  _CropCorner get opposite => values[values.length - 1 - index];

  Offset point(Rect rect) => Offset(
    direction.dx < 0 ? rect.left : rect.right,
    direction.dy < 0 ? rect.top : rect.bottom,
  );
}

class _CropHandle extends StatelessWidget {
  const _CropHandle({required this.corner, required this.crop, this.onDrag});

  final _CropCorner corner;
  final Rect crop;
  final ValueChanged<Offset>? onDrag;

  @override
  Widget build(BuildContext context) {
    const hitSize = 44.0;
    final point = corner.point(crop);
    final center =
        point +
        Offset(
          math.max(0, (hitSize + 18 - crop.width) / 2) * corner.direction.dx,
          math.max(0, (hitSize + 18 - crop.height) / 2) * corner.direction.dy,
        );
    return Positioned(
      left: center.dx - hitSize / 2,
      top: center.dy - hitSize / 2,
      width: hitSize,
      height: hitSize,
      child: Semantics(
        label: '${corner.label} crop handle',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: onDrag == null ? null : (event) => onDrag!(event.delta),
          child: Align(
            alignment: Alignment(
              ((point.dx - center.dx) / 16).clamp(-1, 1),
              ((point.dy - center.dy) / 16).clamp(-1, 1),
            ),
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF172030)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CropOverlay extends CustomPainter {
  const _CropOverlay(this.frame, this.crop, this.circular);

  final Rect frame;
  final Rect crop;
  final bool circular;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path();
    if (circular) {
      outline.addOval(crop);
    } else {
      outline.addRect(crop);
    }
    final shade = Path.combine(
      PathOperation.difference,
      Path()..addRect(frame),
      outline,
    );
    canvas.drawPath(shade, Paint()..color = const Color(0x99000000));
    canvas.drawPath(
      outline,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_CropOverlay oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.crop != crop ||
      oldDelegate.circular != circular;
}
