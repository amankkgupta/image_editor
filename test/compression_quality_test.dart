import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:imageeditor/src/features/compressor/service/compression_quality.dart';

void main() {
  test('identical images pass even with partial edge blocks', () {
    final pixels = Uint8List.fromList(
      List.generate(19 * 13 * 3, (index) => index % 256),
    );
    final quality = compareCompressionQuality(
      pixels,
      pixels,
      width: 19,
      height: 13,
    );
    expect(quality.averageSsim, closeTo(1, 1e-10));
    expect(quality.passingBlockFraction, 1);
    expect(quality.meanRgbError, 0);
    expect(quality.passes, isTrue);
  });

  test('localized edge damage can fail despite a good average score', () {
    const edge = 32;
    final original = Uint8List(edge * edge * 3)
      ..fillRange(0, edge * edge * 3, 128);
    final candidate = Uint8List.fromList(original);
    // Introduce a pattern in two blocks without changing their mean.
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 16; x++) {
        final index = (y * edge + x) * 3;
        candidate.fillRange(index, index + 3, x.isEven ? 125 : 131);
      }
    }
    final quality = compareCompressionQuality(
      original,
      candidate,
      width: edge,
      height: edge,
    );
    expect(quality.averageSsim, greaterThanOrEqualTo(0.98));
    expect(quality.passingBlockFraction, lessThan(0.95));
    expect(quality.meanRgbError, lessThanOrEqualTo(4));
    expect(quality.passes, isFalse);
  });

  test('RGB error rejects a color shift of similar luminance', () {
    final original = Uint8List.fromList([
      for (var index = 0; index < 64; index++) ...[100, 100, 100],
    ]);
    final candidate = Uint8List.fromList([
      for (var index = 0; index < 64; index++) ...[120, 90, 100],
    ]);
    final quality = compareCompressionQuality(
      original,
      candidate,
      width: 8,
      height: 8,
    );
    expect(quality.averageSsim, closeTo(1, 0.001));
    expect(quality.passingBlockFraction, 1);
    expect(quality.meanRgbError, 10);
    expect(quality.passes, isFalse);
  });
}
