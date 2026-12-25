import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/compressor/model/compression_quality.dart';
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
  });

  final (int, int) dimensions;
  final int width;
  final int height;
  final Uint8List rgb;
  final bool hasAlpha;
  final bool hasMirroredOrientation;
}

typedef _DecodedPreview = ({
  img.Image upright,
  (int, int) dimensions,
  int orientation,
});

/// Read a bounded preview in a worker. JPEG's scaled decoder avoids allocating
/// the full decoded photograph just to compare it at screen size.
CompressionPreview? readCompressionPreview(String path) {
  try {
    final decoded = _decodePreview(path);
    if (decoded == null) return null;
    return _preview(decoded.upright, decoded.dimensions, decoded.orientation);
  } catch (_) {
    return null;
  }
}

/// Verify an exact copy decodes and return its upright dimensions.
(int, int)? readCompressionDimensions(String path) {
  try {
    return _decodePreview(path)?.dimensions;
  } catch (_) {
    return null;
  }
}

_DecodedPreview? _decodePreview(String path) {
  final bytes = File(path).readAsBytesSync();
  final decoder = img.findDecoderForData(bytes);
  if (decoder is img.JpegDecoder) return _decodeJpegPreview(bytes);
  final decoded = decoder?.decode(bytes, frame: 0);
  if (decoded == null) return null;
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  final upright = orientation == 1 ? decoded : img.bakeOrientation(decoded);
  return (
    upright: upright,
    dimensions: (upright.width, upright.height),
    orientation: orientation,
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
      : (upright: upright, dimensions: dimensions, orientation: orientation);
}

CompressionPreview _preview(
  img.Image upright,
  (int, int) dimensions,
  int orientation,
) {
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

// JPEG has no alpha. Compare the visible result against the same white
// background used by the Dart JPEG encoder.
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

/// Decode and score the candidate in the same worker, returning just its
/// dimensions and scores instead of another pixel buffer.
({CompressionQuality quality, (int, int) dimensions})? evaluateCompression(
  QualityComparison request,
) {
  final candidate = readCompressionPreview(request.candidatePath);
  if (candidate == null) return null;
  return (
    quality: _comparePreviews(request.reference, candidate),
    dimensions: candidate.dimensions,
  );
}

/// Score the winning JPEG using the already decoded, upright source.
({CompressionQuality quality, (int, int) dimensions})?
evaluateTargetCompression(img.Image source, Uint8List jpeg) {
  final _DecodedPreview? decoded;
  try {
    decoded = _decodeJpegPreview(jpeg);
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
];

CompressionPreview decodeCompressionPreview(List<Object?> data) =>
    CompressionPreview(
      dimensions: (data[0] as int, data[1] as int),
      width: data[2] as int,
      height: data[3] as int,
      rgb: data[4] as Uint8List,
      hasAlpha: data[5] as bool,
      hasMirroredOrientation: data[6] as bool,
    );
