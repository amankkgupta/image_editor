import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/service/image_compressor_service.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  const gallery = MethodChannel('com.fluttercandies/saver_gallery');
  late Directory directory;
  late File source;
  late ImageCompressorService compressor;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('imageutil_test_');
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    final image = img.Image(width: 320, height: 200);
    final random = Random(42);
    for (final pixel in image) {
      pixel.setRgb(
        random.nextInt(256),
        random.nextInt(256),
        random.nextInt(256),
      );
    }
    source = await File(
      '${directory.path}/source.png',
    ).writeAsBytes(img.encodePng(image));
    compressor = ImageCompressorService();
  });

  tearDown(() async {
    await compressor.workspace.close();
    messenger.setMockMethodCallHandler(pathProvider, null);
    messenger.setMockMethodCallHandler(gallery, null);
    await directory.delete(recursive: true);
  });

  test('target compression satisfies the byte limit', () async {
    final result = await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.targetSize,
      targetBytes: 3000,
    );
    expect(result, isNotNull);
    expect(result!.compressedSizeBytes, lessThanOrEqualTo(3000));
    expect(
      await File(result.savedFilePath).length(),
      result.compressedSizeBytes,
    );
    final decoded = img.decodeJpg(
      await File(result.savedFilePath).readAsBytes(),
    )!;
    expect(decoded.width / decoded.height, closeTo(320 / 200, 0.1));
  });

  test('impossible target returns failure without an output file', () async {
    final result = await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.targetSize,
      targetBytes: 1,
    );
    expect(result, isNull);
    expect(
      directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => !file.path.endsWith('/.active'))
          .map((file) => file.path),
      [source.path],
    );
  });

  test('quality mode preserves dimensions', () async {
    final result = await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.quality,
      quality: 60,
    );
    final decoded = img.decodeJpg(
      await File(result!.savedFilePath).readAsBytes(),
    )!;
    expect((decoded.width, decoded.height), (320, 200));
  });

  test('quality mode respects an EXIF-rotated JPEG', () async {
    final image = img.Image(width: 100, height: 60);
    image.exif.imageIfd.orientation = 6;
    final rotated = await File(
      '${directory.path}/rotated.jpg',
    ).writeAsBytes(img.encodeJpg(image));
    final result = await compressor.compressImage(
      imageFile: rotated,
      mode: CompressionMode.quality,
      quality: 70,
    );
    final decoded = img.decodeJpg(
      await File(result!.savedFilePath).readAsBytes(),
    )!;
    expect((decoded.width, decoded.height), (60, 100));
  });

  test('resolution mode produces exact requested dimensions', () async {
    final result = await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.resolution,
      targetWidth: 101,
      targetHeight: 79,
    );
    final decoded = img.decodeJpg(
      await File(result!.savedFilePath).readAsBytes(),
    )!;
    expect((decoded.width, decoded.height), (101, 79));
  });

  test('unbounded output dimensions are rejected', () async {
    expect(
      await compressor.compressImage(
        imageFile: source,
        mode: CompressionMode.resolution,
        targetWidth: 10000,
        targetHeight: 10000,
      ),
      isNull,
    );
    expect(
      await ImageToolsService().resizeImage(
        imageFile: source,
        width: 10000,
        height: 10000,
      ),
      isNull,
    );
  });

  test(
    'gallery rejection copies the image to the actual fallback path',
    () async {
      messenger.setMockMethodCallHandler(
        gallery,
        (_) async => {'isSuccess': false, 'errorMessage': 'Permission denied'},
      );
      final path = await PublicFileSaver.saveCopy(
        sourceFile: source,
        fileName: 'saved.png',
      );
      expect(path, '${directory.path}/Image Utils/saved.png');
      expect(await File(path).readAsBytes(), await source.readAsBytes());
    },
  );

  test('successful gallery save skips fallback storage', () async {
    messenger.setMockMethodCallHandler(gallery, (call) async {
      expect(call.method, 'saveFileToGallery');
      expect(call.arguments['albumPath'], 'Image Utils');
      expect(call.arguments['relativePath'], 'Pictures/Image Utils');
      return {'isSuccess': true};
    });
    final destination = await PublicFileSaver.saveCopy(
      sourceFile: source,
      fileName: 'saved.png',
    );
    expect(destination, 'Photos');
    expect(directory.listSync().map((file) => file.path), [source.path]);
  });

  test('PDF export bypasses the gallery', () async {
    var galleryCalled = false;
    messenger.setMockMethodCallHandler(gallery, (_) async {
      galleryCalled = true;
      return {'isSuccess': true};
    });
    final pdf = await File(
      '${directory.path}/source.pdf',
    ).writeAsString('%PDF-1.4');
    final path = await PublicFileSaver.saveCopy(
      sourceFile: pdf,
      fileName: 'saved.pdf',
    );
    expect(galleryCalled, isFalse);
    expect(await File(path).readAsString(), '%PDF-1.4');
  });

  test('all export destinations failing surfaces the failure', () async {
    messenger.setMockMethodCallHandler(
      gallery,
      (_) async => {'isSuccess': false, 'errorMessage': 'Permission denied'},
    );
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    await expectLater(
      PublicFileSaver.saveCopy(sourceFile: source, fileName: 'saved.png'),
      throwsA(isA<PlatformException>()),
    );
  });
}
