import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/compressor/service/target_image_search.dart';

void main() {
  test(
    'quality probes reuse the fifth dimensions and stop at eight encodes',
    () {
      final original = img.Image(width: 100, height: 50);
      final probes = <(img.Image, int)>[];
      final sizes = [120, 120, 120, 120, 90, 95, 120, 100];
      final result = fitTargetImage(original, 100, (image, quality) {
        probes.add((image, quality));
        return Uint8List(sizes[probes.length - 1])..[0] = quality;
      });

      expect(probes.map((probe) => probe.$2), [35, 35, 35, 35, 35, 65, 95, 80]);
      expect(probes.map((probe) => (probe.$1.width, probe.$1.height)), [
        (100, 50),
        (80, 40),
        (64, 32),
        (51, 25),
        (40, 20),
        (40, 20),
        (40, 20),
        (40, 20),
      ]);
      expect(probes.first.$1, same(original));
      for (final (image, _) in probes.skip(5)) {
        expect(image, same(probes[4].$1));
      }
      expect(result?.first, 80);
    },
  );

  test('quality search stops after two probes below a failed quality 65', () {
    final original = img.Image(width: 8, height: 8);
    final qualities = <int>[];
    final result = fitTargetImage(original, 100, (image, quality) {
      expect(image, same(original));
      qualities.add(quality);
      return Uint8List(quality <= 50 ? 100 : 101)..[0] = quality;
    });

    expect(qualities, [35, 65, 50, 57]);
    expect(result?.first, 50);
  });

  test('tries the 1×1 fallback after four unsuccessful resizes', () {
    final original = img.Image(width: 100, height: 50);
    final probes = <(int, int, int)>[];
    final result = fitTargetImage(original, 100, (image, quality) {
      probes.add((image.width, image.height, quality));
      return Uint8List(quality == 1 ? 100 : 120);
    });
    expect(probes, [
      (100, 50, 35),
      (80, 40, 35),
      (64, 32, 35),
      (51, 25, 35),
      (40, 20, 35),
      (1, 1, 1),
    ]);
    expect(result?.lengthInBytes, 100);
  });

  test('stops resizing when it reaches 1×1 and rejects an impossible cap', () {
    final original = img.Image(width: 2, height: 2);
    final probes = <(int, int, int)>[];
    final result = fitTargetImage(original, 1, (image, quality) {
      probes.add((image.width, image.height, quality));
      return Uint8List(120);
    });
    expect(probes, [(2, 2, 35), (1, 1, 35), (1, 1, 1)]);
    expect(result, isNull);
  });
}
