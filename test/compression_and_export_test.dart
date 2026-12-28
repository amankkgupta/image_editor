import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/service/compression_quality.dart';
import 'package:imageeditor/src/features/compressor/service/image_compressor_service.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';

class _FakeNativeEncoder extends FlutterImageCompressPlatform {
  _FakeNativeEncoder(this.encode);

  final List<int> Function(int quality, int width, int height) encode;
  final requests = <(int, int, int)>[];

  @override
  Future<XFile?> compressAndGetFile(
    String path,
    String targetPath, {
    int minWidth = 1920,
    int minHeight = 1080,
    int inSampleSize = 1,
    int quality = 95,
    int rotate = 0,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
    int numberOfRetries = 5,
  }) async {
    requests.add((quality, minWidth, minHeight));
    expect(keepExif, isFalse);
    expect(autoCorrectionAngle, isTrue);
    expect(format, CompressFormat.jpeg);
    await File(targetPath).writeAsBytes(encode(quality, minWidth, minHeight));
    return XFile(targetPath);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OversizedStage extends ImageWorkspace {
  @override
  Future<File> stage(File source, String prefix) async {
    final output = await super.stage(source, prefix);
    return output.writeAsBytes([0], mode: FileMode.append);
  }
}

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

  List<String> filesOnDisk() => directory
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => !file.path.endsWith('/.active'))
      .map((file) => file.path)
      .toList();

  void useNativeEncoder(_FakeNativeEncoder encoder) {
    final previous = FlutterImageCompressPlatform.instance;
    FlutterImageCompressPlatform.instance = encoder;
    addTearDown(() => FlutterImageCompressPlatform.instance = previous);
  }

  test(
    'target compression keeps full dimensions when quality 35 fits',
    () async {
      final image = img.decodePng(source.readAsBytesSync())!;
      final jpeg = File('${directory.path}/source.jpeg')
        ..writeAsBytesSync(img.encodeJpg(image, quality: 100));
      final result = await compressor.compressImage(
        imageFile: jpeg,
        mode: CompressionMode.targetSize,
        targetBytes: 50000,
      );
      expect(result, isNotNull);
      expect(result!.keptOriginal, isFalse);
      expect(result.originalSizeBytes, greaterThan(50000));
      expect(result.compressedSizeBytes, lessThanOrEqualTo(50000));
      expect(result.outputExtension, 'jpeg');
      expect(
        img.decodeJpg(File(result.savedFilePath).readAsBytesSync()),
        isNotNull,
      );
      expect(result.originalDimensions, (320, 200));
      expect(result.outputDimensions, (320, 200));
      expect(result.targetSizeQuality, isNotNull);
    },
  );

  test(
    'target compression resizes PNG proportionally and verifies the cap',
    () async {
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
      expect(result.outputExtension, 'png');
      final decoded = img.decodePng(
        await File(result.savedFilePath).readAsBytes(),
      )!;
      expect(decoded.width / decoded.height, closeTo(320 / 200, 0.1));
      expect(decoded.width, lessThan(320));
      expect(result.originalDimensions, (320, 200));
      expect(result.outputDimensions, (decoded.width, decoded.height));
      expect(result.targetSizeQuality?.passes, isFalse);
      expect(
        filesOnDisk(),
        unorderedEquals([source.path, result.savedFilePath]),
      );
    },
  );

  test('target compression can pass all quality checks', () async {
    final image = img.Image(width: 64, height: 64);
    img.fill(image, color: img.ColorRgb8(130, 130, 130));
    final flat = await File(
      '${directory.path}/flat.png',
    ).writeAsBytes(img.encodePng(image, level: 0));
    final result = await compressor.compressImage(
      imageFile: flat,
      mode: CompressionMode.targetSize,
      targetBytes: 1000,
    );
    expect(result?.keptOriginal, isFalse);
    expect(result?.outputDimensions, (64, 64));
    expect(result?.targetSizeQuality?.passes, isTrue);
  });

  test(
    'a file exactly at the cap is staged with its EXIF and bytes intact',
    () async {
      final image = img.Image(width: 160, height: 100);
      image.exif.imageIfd.orientation = 6;
      image.exif.imageIfd[0x010E] = img.IfdValueAscii(
        'Preserve this description',
      );
      final bytes = img.encodeJpg(image);
      final original = await File(
        '${directory.path}/exif.jpeg',
      ).writeAsBytes(bytes);
      final encoder = _FakeNativeEncoder(
        (_, _, _) => throw StateError('Unexpected encode'),
      );
      useNativeEncoder(encoder);

      final result = await compressor.compressImage(
        imageFile: original,
        mode: CompressionMode.targetSize,
        targetBytes: bytes.length,
      );
      expect(encoder.requests, isEmpty);
      expect(result, isNotNull);
      expect(result!.keptOriginal, isTrue);
      expect(result.targetSizeQuality, isNull);
      expect(result.outputExtension, 'jpeg');
      expect(result.originalDimensions, (100, 160));
      expect(result.outputDimensions, (100, 160));
      expect(result.savedFilePath, isNot(original.path));
      expect(await File(result.savedFilePath).readAsBytes(), bytes);
    },
  );

  test('native preview verifies an otherwise unsupported exact copy', () async {
    final original = await File(
      '${directory.path}/native.heic',
    ).writeAsString('Only the native decoder understands this fixture.');
    final bytes = await original.readAsBytes();
    final encoder = _FakeNativeEncoder(
      (_, _, _) => img.encodeJpg(img.Image(width: 640, height: 320)),
    );
    useNativeEncoder(encoder);
    final result = await compressor.compressImage(
      imageFile: original,
      mode: CompressionMode.targetSize,
      targetBytes: bytes.length,
    );
    expect(encoder.requests, [(100, 65535, 65535)]);
    expect(result, isNotNull);
    expect(result!.keptOriginal, isTrue);
    expect(result.targetSizeQuality, isNull);
    expect(result.outputExtension, 'heic');
    expect(result.originalDimensions, (640, 320));
    expect(result.outputDimensions, (640, 320));
    expect(await File(result.savedFilePath).readAsBytes(), bytes);
    expect(
      filesOnDisk(),
      unorderedEquals([source.path, original.path, result.savedFilePath]),
    );
  });

  test(
    'an unreadable staged original and its native preview are discarded',
    () async {
      final original = await File(
        '${directory.path}/unreadable.png',
      ).writeAsString('Invalid image.');
      useNativeEncoder(_FakeNativeEncoder((_, _, _) => [0]));
      expect(
        await compressor.compressImage(
          imageFile: original,
          mode: CompressionMode.targetSize,
          targetBytes: 100,
        ),
        isNull,
      );
      expect(filesOnDisk(), unorderedEquals([source.path, original.path]));
    },
  );

  test('a staged copy above the original limit is discarded', () async {
    compressor = ImageCompressorService(workspace: _OversizedStage());
    expect(
      await compressor.compressImage(
        imageFile: source,
        mode: CompressionMode.targetSize,
        targetBytes: await source.length(),
      ),
      isNull,
    );
    expect(filesOnDisk(), [source.path]);
  });

  test('impossible target returns failure without an output file', () async {
    final result = await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.targetSize,
      targetBytes: 1,
    );
    expect(result, isNull);
    expect(filesOnDisk(), [source.path]);
  });

  test(
    'smart picks the smallest passing native candidate in three attempts',
    () async {
      final image = img.Image(width: 64, height: 64);
      img.fill(image, color: img.ColorRgb8(130, 130, 130));
      final original = await File(
        '${directory.path}/original.jpg',
      ).writeAsBytes([...img.encodeJpg(image), ...List.filled(300, 0)]);

      final matchingJpeg = img.encodeJpg(image);
      img.fill(image, color: img.ColorRgb8(50, 50, 50));
      final degradedJpeg = img.encodeJpg(image);
      final candidates = {
        80: [...matchingJpeg, ...List.filled(100, 0)],
        65: degradedJpeg,
        72: [...matchingJpeg, ...List.filled(50, 0)],
      };
      final encoder = _FakeNativeEncoder(
        (quality, _, _) => candidates[quality]!,
      );
      final previous = FlutterImageCompressPlatform.instance;
      FlutterImageCompressPlatform.instance = encoder;
      addTearDown(() => FlutterImageCompressPlatform.instance = previous);

      final result = await compressor.compressImage(
        imageFile: original,
        mode: CompressionMode.smart,
      );
      expect(encoder.requests.map((request) => request.$1), [80, 65, 72]);
      expect(result, isNotNull);
      expect(result!.keptOriginal, isFalse);
      expect(result.outputDimensions, (64, 64));
      expect(await File(result.savedFilePath).readAsBytes(), candidates[72]);
    },
  );

  test(
    'smart uses a proportional third attempt when savings are low',
    () async {
      const sourceSize = (1600, 800);
      const resizedSize = (1280, 640);
      List<int> grayJpeg((int, int) size) {
        final image = img.Image(width: size.$1, height: size.$2);
        img.fill(image, color: img.ColorRgb8(130, 130, 130));
        return img.encodeJpg(image, quality: 80);
      }

      final originalBytes = grayJpeg(sourceSize);
      final original = await File(
        '${directory.path}/large.jpg',
      ).writeAsBytes(originalBytes);
      final resized = grayJpeg(resizedSize);
      final encoder = _FakeNativeEncoder(
        (_, width, height) =>
            (width, height) == resizedSize ? resized : originalBytes,
      );
      final previous = FlutterImageCompressPlatform.instance;
      FlutterImageCompressPlatform.instance = encoder;
      addTearDown(() => FlutterImageCompressPlatform.instance = previous);

      final reference = readCompressionPreview(original.path)!;
      expect((reference.width, reference.height), (512, 256));
      final result = await compressor.compressImage(
        imageFile: original,
        mode: CompressionMode.smart,
      );
      expect(encoder.requests, [
        (80, 65535, 65535),
        (65, 65535, 65535),
        (80, 1280, 640),
      ]);
      expect(result?.originalDimensions, sourceSize);
      expect(result?.outputDimensions, resizedSize);
      expect(result!.compressedSizeBytes, resized.length);
    },
  );

  test('smart compression saves an upright JPEG without EXIF', () async {
    final photograph = img.Image(width: 160, height: 100);
    for (final pixel in photograph) {
      final shade = 30 + pixel.x + pixel.y ~/ 2;
      pixel.setRgb(shade, shade, shade);
    }
    photograph.exif.imageIfd.orientation = 6;
    photograph.exif.imageIfd[0x010E] = img.IfdValueAscii('a' * 3000);
    final rotated = await File(
      '${directory.path}/rotated.jpg',
    ).writeAsBytes(img.encodeJpg(photograph, quality: 100));

    final result = await compressor.compressImage(
      imageFile: rotated,
      mode: CompressionMode.smart,
    );
    expect(result, isNotNull);
    expect(result!.keptOriginal, isFalse);
    expect(result.compressedSizeBytes, lessThan(result.originalSizeBytes));
    expect(result.originalDimensions, (100, 160));
    expect(result.outputDimensions, (100, 160));
    final decoded = img.decodeJpg(
      await File(result.savedFilePath).readAsBytes(),
    )!;
    expect((decoded.width, decoded.height), (100, 160));
    expect(decoded.exif.isEmpty, isTrue);
  });

  for (final mode in CompressionMode.values) {
    test(
      '$mode compresses a transparent PNG with a misleading extension',
      () async {
        final image = img.Image(width: 64, height: 48, numChannels: 4)
          ..clear(img.ColorRgba8(20, 40, 60, 128));
        final input = File('${directory.path}/alpha.jpg')
          ..writeAsBytesSync(img.encodePng(image, level: 0));
        final result = (await compressor.compressImage(
          imageFile: input,
          mode: mode,
          targetBytes: mode == CompressionMode.targetSize ? 800 : null,
        ))!;
        expect(result.keptOriginal, isFalse);
        expect(result.outputExtension, 'png');
        expect(result.savedFilePath, endsWith('.png'));
        final output = img.decodePng(
          File(result.savedFilePath).readAsBytesSync(),
        )!;
        expect((output.width, output.height), (64, 48));
        expect(output.getPixel(0, 0).a, 128);
      },
    );
  }

  test('smart compression retains every frame of an animated GIF', () async {
    final image = img.Image(width: 16, height: 16)
      ..addFrame(
        img.Image(width: 16, height: 16)..clear(img.ColorRgb8(255, 0, 0)),
      );
    final bytes = img.encodeGif(image);
    final source = File('${directory.path}/animated.gif')
      ..writeAsBytesSync(bytes);
    final result = (await compressor.compressImage(
      imageFile: source,
      mode: CompressionMode.smart,
    ))!;
    expect(result.keptOriginal, isTrue);
    expect(result.outputExtension, 'gif');
    expect(File(result.savedFilePath).readAsBytesSync(), bytes);
  });

  test(
    'smart compression retains original format and bytes when needed',
    () async {
      final image = img.Image(width: 8, height: 8);
      final original = await File(
        '${directory.path}/tiny.png',
      ).writeAsBytes(img.encodePng(image));
      final result = await compressor.compressImage(
        imageFile: original,
        mode: CompressionMode.smart,
      );
      expect(result, isNotNull);
      expect(result!.keptOriginal, isTrue);
      expect(result.outputExtension, 'png');
      expect(result.savedFilePath, isNot(original.path));
      expect(
        await File(result.savedFilePath).readAsBytes(),
        await original.readAsBytes(),
      );
      expect(
        directory
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => !file.path.endsWith('/.active'))
            .map((file) => file.path),
        unorderedEquals([source.path, original.path, result.savedFilePath]),
      );
    },
  );

  test('unbounded output dimensions are rejected by Resize', () async {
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
