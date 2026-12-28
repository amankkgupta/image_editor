import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_format.dart';

import 'compression_quality.dart';
import 'target_image_search.dart';

(img.Image, RasterFormat)? _readOrientedImage(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final decoder = img.findDecoderForData(bytes);
    if (decoder == null) return null;
    final format = RasterFormat.forCodec(decoder.format);
    final info = decoder.startDecode(bytes);
    if (format == null || info == null || info.numFrames != 1) return null;
    final decoded = decoder.decodeFrame(0);
    if (decoded == null) return null;
    final orientation = decoded.exif.imageIfd.orientation ?? 1;
    final image = orientation == 1 ? decoded : img.bakeOrientation(decoded);
    image.exif = img.ExifData();
    image.textData = null;
    return (image, format);
  } catch (_) {
    return null;
  }
}

Uint8List _encodeJpeg(img.JpegEncoder encoder, img.Image image, int quality) {
  image.backgroundColor = img.ColorRgb8(255, 255, 255);
  encoder.setQuality(quality);
  return encoder.encode(image, chroma: img.JpegChroma.yuv420);
}

typedef SmartCompressionRequest = ({
  String input,
  String output,
  int quality,
  (int, int)? dimensions,
});

bool encodeSmartImage(SmartCompressionRequest request) {
  final decoded = _readOrientedImage(request.input);
  if (decoded == null) return false;
  var (image, format) = decoded;
  final dimensions = request.dimensions;
  if (dimensions != null) {
    image = img.copyResize(
      image,
      width: dimensions.$1,
      height: dimensions.$2,
      interpolation: img.Interpolation.average,
    );
  }
  final bytes = format == RasterFormat.jpeg
      ? _encodeJpeg(img.JpegEncoder(), image, request.quality)
      : format.encode(image, pngLevel: 9);
  File(request.output).writeAsBytesSync(bytes, flush: true);
  return true;
}

typedef TargetCompressionResult = ({
  RasterFormat format,
  (int, int) originalDimensions,
  (int, int) outputDimensions,
  CompressionQuality quality,
});

TargetCompressionResult? encodeTargetImage(
  ({String input, String output, int targetBytes}) request,
) {
  final decoded = _readOrientedImage(request.input);
  if (decoded == null) return null;
  final (image, format) = decoded;
  final jpegEncoder = format == RasterFormat.jpeg ? img.JpegEncoder() : null;
  final bytes = fitTargetImage(
    image,
    request.targetBytes,
    (candidate, quality) => jpegEncoder == null
        ? format.encode(candidate, pngLevel: 9)
        : _encodeJpeg(jpegEncoder, candidate, quality),
    refineQuality: jpegEncoder != null,
  );
  if (bytes == null || bytes.isEmpty) return null;
  final evaluation = evaluateTargetCompression(image, bytes);
  if (evaluation == null || evaluation.format != format) return null;
  File(request.output).writeAsBytesSync(bytes, flush: true);
  return (
    format: format,
    originalDimensions: (image.width, image.height),
    outputDimensions: evaluation.dimensions,
    quality: evaluation.quality,
  );
}
