import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';

const minCollagePhotos = 2;
const maxCollagePhotos = 12;
const collageExportScale = 4;

enum CollageSize {
  square('Square', 270),
  story('Story (9:16)', 480);

  const CollageSize(this.label, this.height);

  static const width = 270;
  final String label;
  final int height;

  double get aspectRatio => width / height;
}

enum CollageLayout {
  grid('Grid'),
  featured('Featured'),
  split('Split');

  const CollageLayout(this.label);

  final String label;

  List<PixelCrop> tiles(CollageSize size, int count) {
    RangeError.checkValueInInterval(count, minCollagePhotos, maxCollagePhotos);
    const gap = 3;
    const width = CollageSize.width - 2 * gap;
    final height = size.height - 2 * gap;

    switch (this) {
      case CollageLayout.grid:
        return _grid(
          (x: gap, y: gap, width: width, height: height),
          count,
          columns: count <= 4 ? 2 : 3,
          gap: gap,
        );
      case CollageLayout.featured:
        final heroHeight = ((height - gap) * 0.58).round();
        return [
          (x: gap, y: gap, width: width, height: heroHeight),
          ..._grid(
            (
              x: gap,
              y: heroHeight + 2 * gap,
              width: width,
              height: height - heroHeight - gap,
            ),
            count - 1,
            columns: count <= 5 ? 2 : 3,
            gap: gap,
          ),
        ];
      case CollageLayout.split:
        final heroWidth = ((width - gap) * 0.58).round();
        return [
          (x: gap, y: gap, width: heroWidth, height: height),
          ..._grid(
            (
              x: heroWidth + 2 * gap,
              y: gap,
              width: width - heroWidth - gap,
              height: height,
            ),
            count - 1,
            columns: count <= 5 ? 1 : 2,
            gap: gap,
          ),
        ];
    }
  }
}

List<PixelCrop> _grid(
  PixelCrop bounds,
  int count, {
  required int columns,
  required int gap,
}) {
  final rows = (count + columns - 1) ~/ columns;
  final usableHeight = bounds.height - (rows - 1) * gap;
  return [
    for (var row = 0; row < rows; row++)
      ..._row(
        bounds,
        y: bounds.y + row * gap + row * usableHeight ~/ rows,
        height: (row + 1) * usableHeight ~/ rows - row * usableHeight ~/ rows,
        count: count ~/ rows + (row < count % rows ? 1 : 0),
        gap: gap,
      ),
  ];
}

List<PixelCrop> _row(
  PixelCrop bounds, {
  required int y,
  required int height,
  required int count,
  required int gap,
}) {
  final usableWidth = bounds.width - (count - 1) * gap;
  return [
    for (var column = 0; column < count; column++)
      (
        x: bounds.x + column * gap + column * usableWidth ~/ count,
        y: y,
        width:
            (column + 1) * usableWidth ~/ count - column * usableWidth ~/ count,
        height: height,
      ),
  ];
}
