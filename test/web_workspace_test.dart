@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/processing_file.dart';

void main() {
  test('web workspace retains filenames and releases session files', () async {
    final workspace = ImageWorkspace();
    addTearDown(workspace.close);
    final bytes = img.encodePng(img.Image(width: 32, height: 24));
    final source = await workspace.picked(
      XFile.fromData(bytes, name: 'local preview.png'),
    );
    final output = await workspace.allocateNamed('result.png');
    await source.copy(output.path);

    expect(source.uri.pathSegments.last, 'local preview.png');
    expect(output.uri.pathSegments.last, 'result.png');
    expect(output.readAsBytesSync(), bytes);

    await workspace.discard(source.path);
    expect(await source.exists(), isFalse);
    expect(await output.exists(), isTrue);
    await workspace.close();
    expect(await output.exists(), isFalse);
  });

  test('web workspace rejects oversized picks before staging', () async {
    final workspace = ImageWorkspace();
    addTearDown(workspace.close);
    final source = XFile.fromData(
      Uint8List(20 * 1024 * 1024 + 1),
      name: 'large.png',
    );

    await expectLater(
      workspace.picked(source),
      throwsA(isA<FileSystemException>()),
    );
  });
}
