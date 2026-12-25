import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/processing_file.dart';

import 'compression_quality.dart';
import 'target_jpeg_search.dart';

img.Image? _readOrientedImage(String path) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(File(path).readAsBytesSync(), frame: 0);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  final image = orientation == 1 ? decoded : img.bakeOrientation(decoded);
  image.exif = img.ExifData();
  return image;
}

typedef SmartJpegRequest = ({
  String input,
  String output,
  int quality,
  (int, int)? dimensions,
});

bool encodeSmartJpeg(SmartJpegRequest request) {
  var image = _readOrientedImage(request.input);
  if (image == null) return false;
  final dimensions = request.dimensions;
  if (dimensions != null) {
    image = img.copyResize(
      image,
      width: dimensions.$1,
      height: dimensions.$2,
      interpolation: img.Interpolation.average,
    );
  }
  image.backgroundColor = img.ColorRgb8(255, 255, 255);
  final bytes = img.encodeJpg(
    image,
    quality: request.quality,
    chroma: img.JpegChroma.yuv420,
  );
  if (bytes.isEmpty) return false;
  File(request.output).writeAsBytesSync(bytes, flush: true);
  return true;
}

enum JpegOutcome { unsupported, impossible, success }

typedef TargetJpegResult = ({
  JpegOutcome outcome,
  (int, int)? originalDimensions,
  (int, int)? outputDimensions,
  CompressionQuality? quality,
});

/// Runs decoding, resizing and repeated JPEG encoding in a worker isolate.
TargetJpegResult encodeTargetJpeg(
  ({String input, String output, int targetBytes}) request,
) {
  final image = _readOrientedImage(request.input);
  if (image == null) {
    return (
      outcome: JpegOutcome.unsupported,
      originalDimensions: null,
      outputDimensions: null,
      quality: null,
    );
  }
  image.backgroundColor = img.ColorRgb8(255, 255, 255);
  final encoder = img.JpegEncoder();
  final bytes = fitTargetJpeg(image, request.targetBytes, (candidate, quality) {
    encoder.setQuality(quality);
    return encoder.encode(candidate, chroma: img.JpegChroma.yuv420);
  });
  const failed = (
    outcome: JpegOutcome.impossible,
    originalDimensions: null,
    outputDimensions: null,
    quality: null,
  );
  if (bytes == null || bytes.isEmpty) return failed;
  final evaluation = evaluateTargetCompression(image, bytes);
  if (evaluation == null) return failed;
  File(request.output).writeAsBytesSync(bytes, flush: true);
  return (
    outcome: JpegOutcome.success,
    originalDimensions: (image.width, image.height),
    outputDimensions: evaluation.dimensions,
    quality: evaluation.quality,
  );
}
