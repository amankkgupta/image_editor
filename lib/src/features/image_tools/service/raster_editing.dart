import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'package:imageeditor/src/core/image/geometry.dart';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';
import 'package:pdf/pdf.dart' show PdfJpegInfo;

typedef EditSource = ({Size size, bool multipleFrames});
typedef RasterResult = ({OutputFormat format, PixelSize size, int sourceBytes});

sealed class RasterEdit {
  const RasterEdit();

  img.Image render(img.Image source);
}

class ResizeEdit extends RasterEdit {
  const ResizeEdit(this.width, this.height, this.mode);

  final int? width;
  final int? height;
  final ResizeMode mode;

  @override
  img.Image render(img.Image source) {
    final target = resizeDimensions(
      _sizeOf(source),
      width: width,
      height: height,
      mode: mode,
    );
    if (target == null) throw ConversionInputIssue.invalidDimensions;
    if (mode == ResizeMode.fill) {
      final size = _sizeOf(source);
      final crop = largestCrop(size, target.width / target.height);
      source = _crop(source, cropPixels(crop, size));
    }
    return _resize(source, target);
  }
}

class CropEdit extends RasterEdit {
  const CropEdit({this.bounds, this.aspectRatio});

  final PixelCrop? bounds;
  final double? aspectRatio;

  @override
  img.Image render(img.Image source) {
    final size = _sizeOf(source);
    final crop = bounds ?? cropPixels(largestCrop(size, aspectRatio), size);
    if (!isValidOutputSize(crop.width, crop.height)) {
      throw ConversionInputIssue.invalidDimensions;
    }
    return _crop(source, crop);
  }
}

class PassportPhotoEdit extends RasterEdit {
  const PassportPhotoEdit(this.bounds);

  final Rect bounds;

  @override
  img.Image render(img.Image source) {
    final frame = Offset.zero & _sizeOf(source);
    // Allow for floating-point rounding at the edges of a dragged crop.
    const tolerance = 1e-6;
    if (!bounds.isFinite ||
        bounds.isEmpty ||
        bounds.left < -tolerance ||
        bounds.top < -tolerance ||
        bounds.right > frame.right + tolerance ||
        bounds.bottom > frame.bottom + tolerance) {
      throw ConversionInputIssue.invalidCrop;
    }
    final crop = frame.intersect(bounds);
    if (crop.isEmpty) throw ConversionInputIssue.invalidCrop;
    final scale = math.min(
      crop.width / passportPhotoWidth,
      crop.height / passportPhotoHeight,
    );
    // Sample the pixel centers with the same scale on both axes.
    final firstX = crop.center.dx - (passportPhotoWidth - 1) * scale / 2 - 0.5;
    final firstY = crop.center.dy - (passportPhotoHeight - 1) * scale / 2 - 0.5;
    final hasAlpha = source.hasAlpha;
    if (source.hasPalette || source.numChannels < 3) {
      source = source.convert(
        format: img.Format.uint8,
        numChannels: hasAlpha ? 4 : 3,
      );
    }
    final output = img.Image(
      width: passportPhotoWidth,
      height: passportPhotoHeight,
      numChannels: 3,
    );
    for (var y = 0; y < output.height; y++) {
      final sourceY = (firstY + y * scale).clamp(0.0, source.height - 1.0);
      for (var x = 0; x < output.width; x++) {
        final sourceX = (firstX + x * scale).clamp(0.0, source.width - 1.0);
        final pixel = source.getPixelLinear(sourceX, sourceY);
        final opacity = hasAlpha ? pixel.aNormalized.clamp(0, 1) * 255 : 255;
        final white = 255 - opacity;
        output.setPixelRgb(
          x,
          y,
          (pixel.rNormalized * opacity + white).clamp(0, 255).round(),
          (pixel.gNormalized * opacity + white).clamp(0, 255).round(),
          (pixel.bNormalized * opacity + white).clamp(0, 255).round(),
        );
      }
    }
    return output;
  }
}

class RoundedCornersEdit extends RasterEdit {
  const RoundedCornersEdit(this.radiusFraction);

  final double radiusFraction;

  @override
  img.Image render(img.Image source) {
    final format = source.format == img.Format.uint16
        ? img.Format.uint16
        : img.Format.uint8;
    final output =
        !source.hasPalette && source.numChannels == 4 && source.format == format
        ? source
        : source.convert(format: format, numChannels: 4);
    final radius = cornerRadius(_sizeOf(source), radiusFraction);
    final extent = radius.ceil();
    final radiusSquared = radius * radius;

    for (var y = 0; y < extent; y++) {
      final bottom = output.height - 1 - y;
      for (var x = 0; x < extent; x++) {
        final farX = radius - x;
        final farY = radius - y;
        if (farX * farX + farY * farY <= radiusSquared) continue;

        final nearX = math.max(0.0, farX - 1);
        final nearY = math.max(0.0, farY - 1);
        final coverage = nearX * nearX + nearY * nearY >= radiusSquared
            ? 0.0
            : _cornerCoverage(output, x, y, radius, radiusSquared);
        final right = output.width - 1 - x;
        _applyCoverage(output.getPixel(x, y), coverage);
        if (right != x) _applyCoverage(output.getPixel(right, y), coverage);
        if (bottom != y) {
          _applyCoverage(output.getPixel(x, bottom), coverage);
          if (right != x) {
            _applyCoverage(output.getPixel(right, bottom), coverage);
          }
        }
      }
    }
    return output;
  }

  double _cornerCoverage(
    img.Image image,
    int x,
    int y,
    double radius,
    double radiusSquared,
  ) {
    // Sample the curved boundary on a subpixel grid. Measuring from the
    // nearest edge also covers pixels on the centerline of odd-sized images.
    const samples = 4;
    var inside = 0;
    for (var row = 0; row < samples; row++) {
      final py = y + (row + 0.5) / samples;
      final dy = math.max(0.0, radius - math.min(py, image.height - py));
      for (var column = 0; column < samples; column++) {
        final px = x + (column + 0.5) / samples;
        final dx = math.max(0.0, radius - math.min(px, image.width - px));
        if (dx * dx + dy * dy <= radiusSquared) inside++;
      }
    }
    return inside / (samples * samples);
  }

  void _applyCoverage(img.Pixel pixel, double coverage) {
    final alpha = (pixel.a * coverage).round();
    if (alpha == 0) {
      pixel.setRgba(0, 0, 0, 0);
    } else {
      pixel.a = alpha;
    }
  }
}

class PadEdit extends RasterEdit {
  const PadEdit(this.aspectRatio, this.backgroundArgb);

  final double aspectRatio;
  final int backgroundArgb;

  @override
  img.Image render(img.Image source) {
    final sizes = paddedDimensions(_sizeOf(source), aspectRatio);
    final resized = _resize(source, sizes.content);
    final canvas = _background(
      sizes.canvas,
      backgroundArgb,
      alpha: resized.hasAlpha,
    );
    img.compositeImage(
      canvas,
      resized,
      dstX: (canvas.width - resized.width) ~/ 2,
      dstY: (canvas.height - resized.height) ~/ 2,
      blend: img.BlendMode.direct,
    );
    return canvas;
  }
}

EditSource inspectEditSource(String path) {
  final (bytes, decoder, info) = readImageInput(path, forEditing: true);
  if (decoder is img.JpegDecoder) {
    final rotated = PdfJpegInfo(bytes).orientation.index >= 4;
    return (
      size: rotated
          ? Size(info.height.toDouble(), info.width.toDouble())
          : Size(info.width.toDouble(), info.height.toDouble()),
      multipleFrames: false,
    );
  }
  // Container entries can have dimensions of their own.
  final size = switch (info) {
    img.GifInfo() ||
    img.WebPInfo() => Size(info.width.toDouble(), info.height.toDouble()),
    img.PngInfo() when (info.exif?.imageIfd.orientation ?? 1) < 5 => Size(
      info.width.toDouble(),
      info.height.toDouble(),
    ),
    _ => _sizeOf(decodeFirstEditFrame(decoder, info)),
  };
  return (size: size, multipleFrames: info.numFrames > 1);
}

RasterResult renderRasterEdit(
  ({
    String input,
    String output,
    RasterEdit edit,
    EditOrientation orientation,
    bool circular,
    bool jpeg,
    int backgroundArgb,
  })
  job,
) {
  final (bytes, decoder, info) = readImageInput(job.input, forEditing: true);
  try {
    var source = decodeFirstEditFrame(decoder, info);
    final orientation = job.orientation;
    if (orientation.quarterTurns % 4 != 0) {
      source = img.copyRotate(source, angle: orientation.quarterTurns * 90);
    }
    if (orientation.flipHorizontal) img.flipHorizontal(source);
    if (orientation.flipVertical) img.flipVertical(source);
    var edited = job.edit.render(source);
    if (job.circular) {
      if (edited.width != edited.height) throw ConversionInputIssue.invalidCrop;
      edited = _applyCircle(edited);
    }
    final format = !job.jpeg && edited.hasAlpha
        ? OutputFormat.png
        : OutputFormat.jpeg;
    if (format == OutputFormat.jpeg && edited.hasAlpha) {
      final opaque = _background((
        width: edited.width,
        height: edited.height,
      ), job.backgroundArgb);
      img.compositeImage(opaque, edited);
      edited = opaque;
    }
    final encoded = format == OutputFormat.png
        ? img.encodePng(edited)
        : img.encodeJpg(edited, quality: job.edit is ResizeEdit ? 92 : 94);
    if (encoded.isEmpty) throw ConversionInputIssue.encodingFailed;
    File(job.output).writeAsBytesSync(encoded);
    return (
      format: format,
      size: (width: edited.width, height: edited.height),
      sourceBytes: bytes.length,
    );
  } on img.ImageException {
    throw ConversionInputIssue.encodingFailed;
  }
}

Size _sizeOf(img.Image image) =>
    Size(image.width.toDouble(), image.height.toDouble());

img.Image _crop(img.Image source, PixelCrop bounds) {
  if (bounds.x < 0 ||
      bounds.y < 0 ||
      bounds.x > source.width - bounds.width ||
      bounds.y > source.height - bounds.height) {
    throw ConversionInputIssue.invalidCrop;
  }
  if (bounds.width == source.width && bounds.height == source.height) {
    return source;
  }
  return img.copyCrop(
    source,
    x: bounds.x,
    y: bounds.y,
    width: bounds.width,
    height: bounds.height,
  );
}

img.Image _resize(img.Image source, PixelSize output) {
  if (source.width == output.width && source.height == output.height) {
    return source;
  }
  return img.copyResize(
    source,
    width: output.width,
    height: output.height,
    interpolation: img.Interpolation.average,
  );
}

img.Image _background(PixelSize size, int argb, {bool alpha = false}) {
  final canvas = img.Image(
    width: size.width,
    height: size.height,
    numChannels: alpha ? 4 : 3,
  );
  return img.fill(
    canvas,
    color: img.ColorRgba8(
      (argb >> 16) & 0xff,
      (argb >> 8) & 0xff,
      argb & 0xff,
      255,
    ),
  );
}

img.Image _applyCircle(img.Image source) {
  final size = source.width;
  final output = img.Image(width: size, height: size, numChannels: 4);
  final radius = size / 2;
  final center = radius - 0.5;
  for (var y = 0; y < size; y++) {
    final dy = y - center;
    final extent = math.sqrt(radius * radius - dy * dy);
    for (
      var x = (center - extent).ceil();
      x <= (center + extent).floor();
      x++
    ) {
      final pixel = source.getPixel(x, y);
      output.setPixelRgba(
        x,
        y,
        (pixel.rNormalized * 255).round(),
        (pixel.gNormalized * 255).round(),
        (pixel.bNormalized * 255).round(),
        (pixel.aNormalized * 255).round(),
      );
    }
  }
  return output;
}

List<Object?> encodeRasterEdit(RasterEdit edit) => switch (edit) {
  ResizeEdit(:final width, :final height, :final mode) => [
    'resize',
    width,
    height,
    mode.index,
  ],
  CropEdit(:final bounds, :final aspectRatio) => [
    'crop',
    aspectRatio,
    if (bounds != null) ...[bounds.x, bounds.y, bounds.width, bounds.height],
  ],
  PassportPhotoEdit(:final bounds) => [
    'passport',
    bounds.left,
    bounds.top,
    bounds.right,
    bounds.bottom,
  ],
  RoundedCornersEdit(:final radiusFraction) => ['round', radiusFraction],
  PadEdit(:final aspectRatio, :final backgroundArgb) => [
    'pad',
    aspectRatio,
    backgroundArgb,
  ],
};

RasterEdit decodeRasterEdit(List<Object?> edit) => switch (edit[0]) {
  'resize' => ResizeEdit(
    edit[1] as int?,
    edit[2] as int?,
    ResizeMode.values[edit[3] as int],
  ),
  'crop' => CropEdit(
    aspectRatio: (edit[1] as num?)?.toDouble(),
    bounds: edit.length == 2
        ? null
        : (
            x: edit[2] as int,
            y: edit[3] as int,
            width: edit[4] as int,
            height: edit[5] as int,
          ),
  ),
  'passport' => PassportPhotoEdit(
    Rect.fromLTRB(
      (edit[1] as num).toDouble(),
      (edit[2] as num).toDouble(),
      (edit[3] as num).toDouble(),
      (edit[4] as num).toDouble(),
    ),
  ),
  'round' => RoundedCornersEdit((edit[1] as num).toDouble()),
  'pad' => PadEdit((edit[1] as num).toDouble(), edit[2] as int),
  _ => throw ArgumentError('Unknown image edit'),
};
