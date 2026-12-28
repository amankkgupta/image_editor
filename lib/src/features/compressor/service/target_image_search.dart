import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

typedef TargetImageEncoder = Uint8List Function(img.Image image, int quality);

/// Finds the highest tested quality that fits at the first usable dimensions.
/// There are up to five dimension probes, followed by up to three quality
/// probes or a single 1×1 fallback.
Uint8List? fitTargetImage(
  img.Image original,
  int targetBytes,
  TargetImageEncoder encode, {
  bool refineQuality = true,
}) {
  var image = original;
  for (var resizeCount = 0; ; resizeCount++) {
    final candidate = encode(image, 35);
    if (candidate.lengthInBytes <= targetBytes) {
      return refineQuality
          ? _refineQuality(image, targetBytes, candidate, encode)
          : candidate;
    }
    if (resizeCount == 4 || (image.width == 1 && image.height == 1)) break;

    final scale = (0.9 * math.sqrt(targetBytes / candidate.lengthInBytes))
        .clamp(0.10, 0.80);
    image = _resize(
      original,
      math.max(1, (image.width * scale).floor()),
      math.max(1, (image.height * scale).floor()),
    );
  }

  final smallestImage = image.width == 1 && image.height == 1
      ? image
      : _resize(original, 1, 1);
  final smallest = encode(smallestImage, 1);
  return smallest.lengthInBytes <= targetBytes ? smallest : null;
}

Uint8List _refineQuality(
  img.Image image,
  int targetBytes,
  Uint8List best,
  TargetImageEncoder encode,
) {
  var candidate = encode(image, 65);
  if (candidate.lengthInBytes <= targetBytes) {
    best = candidate;
    candidate = encode(image, 95);
    if (candidate.lengthInBytes <= targetBytes) return candidate;
    candidate = encode(image, 80);
    return candidate.lengthInBytes <= targetBytes ? candidate : best;
  }

  var low = 35;
  var high = 65;
  for (var attempt = 0; attempt < 2; attempt++) {
    final quality = (low + high) ~/ 2;
    candidate = encode(image, quality);
    if (candidate.lengthInBytes <= targetBytes) {
      best = candidate;
      low = quality;
    } else {
      high = quality;
    }
  }
  return best;
}

img.Image _resize(img.Image original, int width, int height) => img.copyResize(
  original,
  width: width,
  height: height,
  interpolation: img.Interpolation.average,
);
