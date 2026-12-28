import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/compressor/model/compression_quality.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_format.dart';
import 'package:pdf/pdf.dart' show PdfJpegInfo;

export 'package:imageeditor/src/features/compressor/model/compression_quality.dart';

const compressionPreviewEdge = 512;

/// Only the small RGB preview crosses isolates. Dimensions describe the
/// upright source before sampling.
class CompressionPreview {
  const CompressionPreview({
    required this.dimensions,
    required this.width,
    required this.height,
    required this.rgb,
    required this.hasAlpha,
    required this.hasMirroredOrientation,
    this.format,
    this.animated = false,
  });

  final (int, int) dimensions;
  final int width;
  final int height;
  final Uint8List rgb;
  final bool hasAlpha;
  final bool hasMirroredOrientation;
  final RasterFormat? format;
  final bool animated;
}

typedef _DecodedPreview = ({
  img.Image upright,
  (int, int) dimensions,
  int orientation,
  RasterFormat? format,
  bool animated,
});

/// Read a bounded preview in a worker. JPEG's scaled decoder avoids allocating
/// the full decoded photograph just to compare it at screen size.
CompressionPreview? readCompressionPreview(String path) {
  try {
    final decoded = _decodePreview(File(path).readAsBytesSync());
    if (decoded == null) return null;
    return _preview(
      decoded.upright,
      decoded.dimensions,
      decoded.orientation,
      format: decoded.format,
      animated: decoded.animated,
    );
  } catch (_) {
    return null;
  }
}

typedef CompressionInfo = ({(int, int) dimensions, RasterFormat? format});

CompressionInfo? readCompressionInfo(String path) {
  try {
    final decoded = _decodePreview(File(path).readAsBytesSync());
    if (decoded == null) return null;
    return (dimensions: decoded.dimensions, format: decoded.format);
  } catch (_) {
    return null;
  }
}

_DecodedPreview? _decodePreview(Uint8List bytes) {
  final decoder = img.findDecoderForData(bytes);
  if (decoder is img.JpegDecoder) return _decodeJpegPreview(bytes);
  final info = decoder?.startDecode(bytes);
  if (decoder == null || info == null) return null;
  final decoded = decoder.decodeFrame(0);
  if (decoded == null) return null;
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  final upright = orientation == 1 ? decoded : img.bakeOrientation(decoded);
  final animated = info.numFrames > 1;
  final dimensions = animated && (info is img.GifInfo || info is img.WebPInfo)
      ? (info.width, info.height)
      : (upright.width, upright.height);
  return (
    upright: upright,
    dimensions: dimensions,
    orientation: orientation,
    format: RasterFormat.forCodec(decoder.format),
    animated: animated,
  );
}

_DecodedPreview? _decodeJpegPreview(Uint8List bytes) {
  final info = PdfJpegInfo(bytes);
  final rawWidth = info.width;
  if (rawWidth == null || rawWidth <= 0 || info.height <= 0) return null;
  final orientation = info.orientation.index + 1;
  final dimensions = orientation >= 5
      ? (info.height, rawWidth)
      : (rawWidth, info.height);
  var scale = 1;
  final edge = math.max(dimensions.$1, dimensions.$2);
  while (scale < 8 && edge / (scale * 2) >= compressionPreviewEdge) {
    scale *= 2;
  }
  // The JPEG decoder bakes orientation as it writes the sampled pixels.
  final upright = img.JpegDecoder(scale: scale).decode(bytes, frame: 0);
  return upright == null
      ? null
      : (
          upright: upright,
          dimensions: dimensions,
          orientation: orientation,
          format: RasterFormat.jpeg,
          animated: false,
        );
}

CompressionPreview _preview(
  img.Image upright,
  (int, int) dimensions,
  int orientation, {
  RasterFormat? format,
  bool animated = false,
}) {
  final (width, height) = dimensions;
  final ratio = math.min(1.0, compressionPreviewEdge / math.max(width, height));
  final previewWidth = math.max(1, (width * ratio).round());
  final previewHeight = math.max(1, (height * ratio).round());
  final preview = _resize(upright, previewWidth, previewHeight);
  return CompressionPreview(
    dimensions: dimensions,
    width: previewWidth,
    height: previewHeight,
    rgb: _rgbOnWhite(preview),
    hasAlpha: upright.hasAlpha,
    hasMirroredOrientation: const {2, 4, 5, 7}.contains(orientation),
    format: format,
    animated: animated,
  );
}

img.Image _resize(img.Image image, int width, int height) {
  if (image.width == width && image.height == height) return image;
  return img.copyResize(
    image,
    width: width,
    height: height,
    interpolation: width < image.width || height < image.height
        ? img.Interpolation.average
        : img.Interpolation.linear,
  );
}

// Compare both previews over a consistent background.
Uint8List _rgbOnWhite(img.Image image) {
  if (image.format == img.Format.uint8 &&
      image.numChannels == 3 &&
      !image.hasPalette) {
    return image.getBytes(order: img.ChannelOrder.rgb);
  }
  final hasAlpha = image.hasAlpha;
  final bytes = Uint8List(image.width * image.height * 3);
  var index = 0;
  for (final pixel in image) {
    final alpha = hasAlpha ? pixel.aNormalized : 1.0;
    final offset = 255 * (1 - alpha);
    bytes[index++] = (pixel.rNormalized * 255 * alpha + offset).round().clamp(
      0,
      255,
    );
    bytes[index++] = (pixel.gNormalized * 255 * alpha + offset).round().clamp(
      0,
      255,
    );
    bytes[index++] = (pixel.bNormalized * 255 * alpha + offset).round().clamp(
      0,
      255,
    );
  }
  return bytes;
}

typedef QualityComparison = ({
  CompressionPreview reference,
  String candidatePath,
});

typedef CompressionEvaluation = ({
  CompressionQuality quality,
  (int, int) dimensions,
  RasterFormat? format,
});

/// Decode and score the candidate in the same worker, returning just its
/// dimensions and scores instead of another pixel buffer.
CompressionEvaluation? evaluateCompression(QualityComparison request) {
  final candidate = readCompressionPreview(request.candidatePath);
  if (candidate == null) return null;
  return (
    quality: _comparePreviews(request.reference, candidate),
    dimensions: candidate.dimensions,
    format: candidate.format,
  );
}

/// Score the winning image using the already decoded, upright source.
CompressionEvaluation? evaluateTargetCompression(
  img.Image source,
  Uint8List bytes,
) {
  final _DecodedPreview? decoded;
  try {
    decoded = _decodePreview(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final candidate = _preview(
    decoded.upright,
    decoded.dimensions,
    decoded.orientation,
  );
  final reference = _preview(source, (source.width, source.height), 1);
  return (
    quality: _comparePreviews(reference, candidate),
    dimensions: candidate.dimensions,
    format: decoded.format,
  );
}

CompressionQuality _comparePreviews(
  CompressionPreview reference,
  CompressionPreview candidate,
) {
  var rgb = candidate.rgb;
  if (candidate.width != reference.width ||
      candidate.height != reference.height) {
    final image = img.Image.fromBytes(
      width: candidate.width,
      height: candidate.height,
      bytes: rgb.buffer,
      bytesOffset: rgb.offsetInBytes,
      numChannels: 3,
    );
    rgb = _resize(
      image,
      reference.width,
      reference.height,
    ).getBytes(order: img.ChannelOrder.rgb);
  }
  return compareCompressionQuality(
    reference.rgb,
    rgb,
    width: reference.width,
    height: reference.height,
  );
}

/// Compute luminance SSIM on non-overlapping 8x8 blocks (including partial
/// edge blocks) and RGB mean absolute error in one pass.
CompressionQuality compareCompressionQuality(
  Uint8List reference,
  Uint8List candidate, {
  required int width,
  required int height,
}) {
  if (width <= 0 ||
      height <= 0 ||
      reference.length != width * height * 3 ||
      candidate.length != reference.length) {
    throw ArgumentError('Quality comparison requires matching RGB dimensions.');
  }
  const c1 = 6.5025; // (0.01 * 255)^2
  const c2 = 58.5225; // (0.03 * 255)^2
  var weightedSsim = 0.0;
  var passingBlocks = 0;
  var blocks = 0;
  var rgbError = 0;

  for (var top = 0; top < height; top += 8) {
    for (var left = 0; left < width; left += 8) {
      final bottom = math.min(height, top + 8);
      final right = math.min(width, left + 8);
      final count = (bottom - top) * (right - left);
      var sumX = 0.0;
      var sumY = 0.0;
      var sumXX = 0.0;
      var sumYY = 0.0;
      var sumXY = 0.0;
      for (var y = top; y < bottom; y++) {
        var index = (y * width + left) * 3;
        for (var x = left; x < right; x++, index += 3) {
          final r = reference[index];
          final g = reference[index + 1];
          final b = reference[index + 2];
          final cr = candidate[index];
          final cg = candidate[index + 1];
          final cb = candidate[index + 2];
          rgbError += (r - cr).abs() + (g - cg).abs() + (b - cb).abs();

          final luminance = 0.299 * r + 0.587 * g + 0.114 * b;
          final other = 0.299 * cr + 0.587 * cg + 0.114 * cb;
          sumX += luminance;
          sumY += other;
          sumXX += luminance * luminance;
          sumYY += other * other;
          sumXY += luminance * other;
        }
      }
      final meanX = sumX / count;
      final meanY = sumY / count;
      final varianceX = math.max(0.0, sumXX / count - meanX * meanX);
      final varianceY = math.max(0.0, sumYY / count - meanY * meanY);
      final covariance = sumXY / count - meanX * meanY;
      final ssim =
          (((2 * meanX * meanY + c1) * (2 * covariance + c2)) /
                  ((meanX * meanX + meanY * meanY + c1) *
                      (varianceX + varianceY + c2)))
              .clamp(-1.0, 1.0);
      weightedSsim += ssim * count;
      if (ssim >= 0.93) passingBlocks++;
      blocks++;
    }
  }
  return CompressionQuality(
    averageSsim: weightedSsim / (width * height),
    passingBlockFraction: passingBlocks / blocks,
    meanRgbError: rgbError / reference.length,
  );
}

List<Object?> encodeCompressionPreview(CompressionPreview preview) => [
  preview.dimensions.$1,
  preview.dimensions.$2,
  preview.width,
  preview.height,
  preview.rgb,
  preview.hasAlpha,
  preview.hasMirroredOrientation,
  preview.format?.index,
  preview.animated,
];

CompressionPreview decodeCompressionPreview(List<Object?> data) =>
    CompressionPreview(
      dimensions: (data[0] as int, data[1] as int),
      width: data[2] as int,
      height: data[3] as int,
      rgb: data[4] as Uint8List,
      hasAlpha: data[5] as bool,
      hasMirroredOrientation: data[6] as bool,
      format: data[7] == null ? null : RasterFormat.values[data[7] as int],
      animated: data[8] as bool,
    );
