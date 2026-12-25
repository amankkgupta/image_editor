import 'dart:math' as math;

// The standalone processing worker has no Flutter engine. These value types
// implement the geometry used by the shared image algorithms.
class Size {
  const Size(this.width, this.height);

  final double width;
  final double height;

  double get shortestSide => math.min(width.abs(), height.abs());

  Offset center(Offset origin) =>
      Offset(origin.dx + width / 2, origin.dy + height / 2);
}

class Offset {
  const Offset(this.dx, this.dy);

  static const zero = Offset(0, 0);

  final double dx;
  final double dy;

  Rect operator &(Size size) =>
      Rect.fromLTRB(dx, dy, dx + size.width, dy + size.height);
}

class Rect {
  const Rect.fromLTRB(this.left, this.top, this.right, this.bottom);

  factory Rect.fromCenter({
    required Offset center,
    required double width,
    required double height,
  }) => Rect.fromLTRB(
    center.dx - width / 2,
    center.dy - height / 2,
    center.dx + width / 2,
    center.dy + height / 2,
  );

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;
  bool get isFinite =>
      left.isFinite && top.isFinite && right.isFinite && bottom.isFinite;
  bool get isEmpty => width <= 0 || height <= 0;
  Offset get center => Offset(left + width / 2, top + height / 2);

  Rect intersect(Rect other) => Rect.fromLTRB(
    math.max(left, other.left),
    math.max(top, other.top),
    math.min(right, other.right),
    math.min(bottom, other.bottom),
  );
}
