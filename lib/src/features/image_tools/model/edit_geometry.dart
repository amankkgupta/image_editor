import 'dart:math' as math;
import 'package:imageeditor/src/core/image/geometry.dart';

import 'package:imageeditor/src/core/image/image_dimensions.dart';

class EditOrientation {
  const EditOrientation({
    this.quarterTurns = 0,
    this.flipHorizontal = false,
    this.flipVertical = false,
  });

  final int quarterTurns;
  final bool flipHorizontal;
  final bool flipVertical;

  bool get isIdentity =>
      quarterTurns % 4 == 0 && !flipHorizontal && !flipVertical;

  Size displaySize(Size source) =>
      quarterTurns.isOdd ? Size(source.height, source.width) : source;

  EditOrientation rotate(int direction) => EditOrientation(
    quarterTurns: (quarterTurns + direction) % 4,
    flipHorizontal: flipVertical,
    flipVertical: flipHorizontal,
  );

  EditOrientation mirror({required bool horizontal}) => EditOrientation(
    quarterTurns: quarterTurns,
    flipHorizontal: horizontal ? !flipHorizontal : flipHorizontal,
    flipVertical: horizontal ? flipVertical : !flipVertical,
  );
}

enum ResizeMode {
  fit('Fit within'),
  fill('Fill and crop'),
  stretch('Stretch');

  const ResizeMode(this.label);

  final String label;
}

typedef PixelSize = ({int width, int height});
typedef PixelCrop = ({int x, int y, int width, int height});

String pixelSizeLabel(PixelSize size) => '${size.width} × ${size.height} px';

const maxCornerRadiusFraction = 0.5;

double cornerRadius(Size size, double fraction) =>
    size.shortestSide * fraction.clamp(0.0, maxCornerRadiusFraction);

bool validResizeInput(int? width, int? height, ResizeMode mode) {
  if (mode != ResizeMode.fit) return isValidOutputSize(width, height);
  if (width == null && height == null) return false;
  return (width == null || (width > 0 && width <= maxOutputEdge)) &&
      (height == null || (height > 0 && height <= maxOutputEdge));
}

Rect largestCrop(Size source, double? aspectRatio) {
  if (aspectRatio == null) return Offset.zero & source;
  final width = math.min(source.width, source.height * aspectRatio);
  return Rect.fromCenter(
    center: source.center(Offset.zero),
    width: width,
    height: width / aspectRatio,
  );
}

PixelCrop cropPixels(Rect rect, Size source) {
  final width = rect.width.round().clamp(1, source.width.toInt());
  final height = rect.height.round().clamp(1, source.height.toInt());
  return (
    x: (rect.center.dx - width / 2).round().clamp(
      0,
      source.width.toInt() - width,
    ),
    y: (rect.center.dy - height / 2).round().clamp(
      0,
      source.height.toInt() - height,
    ),
    width: width,
    height: height,
  );
}

PixelSize? resizeDimensions(
  Size source, {
  required int? width,
  required int? height,
  required ResizeMode mode,
}) {
  if (!validResizeInput(width, height, mode)) return null;
  if (mode != ResizeMode.fit) {
    return (width: width!, height: height!);
  }
  final scale = math.min(
    width == null ? double.infinity : width / source.width,
    height == null ? double.infinity : height / source.height,
  );
  if (scale <= 0) return null;
  final output = (
    width: math.max(1, (source.width * scale).round()),
    height: math.max(1, (source.height * scale).round()),
  );
  return isValidOutputSize(output.width, output.height) ? output : null;
}

({PixelSize canvas, PixelSize content}) paddedDimensions(
  Size source,
  double aspectRatio,
) {
  // Grow the canvas around the source, then scale the entire canvas to its budget.
  final idealWidth = math.max(source.width, source.height * aspectRatio);
  final idealHeight = idealWidth / aspectRatio;
  final scale = math.min(
    1.0,
    math.min(
      maxOutputEdge / math.max(idealWidth, idealHeight),
      math.sqrt(maxOutputPixels / idealWidth / idealHeight),
    ),
  );
  final canvas = (
    width: (idealWidth * scale + 1e-9).floor().clamp(1, maxOutputEdge),
    height: (idealHeight * scale + 1e-9).floor().clamp(1, maxOutputEdge),
  );
  final contentScale = math.min(
    canvas.width / source.width,
    canvas.height / source.height,
  );
  return (
    canvas: canvas,
    content: (
      width: math.max(1, (source.width * contentScale).round()),
      height: math.max(1, (source.height * contentScale).round()),
    ),
  );
}
