import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  const gallery = MethodChannel('com.fluttercandies/saver_gallery');
  late Directory directory;
  late File source;
  late ImageWorkspace workspace;
  late ImageToolsService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('imageutil_tools_');
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    final image = img.Image(width: 160, height: 100);
    img.fill(image, color: img.ColorRgb8(200, 80, 50));
    source = await File(
      '${directory.path}/source.png',
    ).writeAsBytes(img.encodePng(image));
    workspace = ImageWorkspace();
    service = ImageToolsService(workspace: workspace);
  });

  tearDown(() async {
    await workspace.close();
    messenger.setMockMethodCallHandler(pathProvider, null);
    messenger.setMockMethodCallHandler(gallery, null);
    await directory.delete(recursive: true);
  });

  Future<img.Image> pixels(ProcessedImageItem? result) async {
    expect(result, isNotNull);
    final file = File(result!.processedFilePath);
    expect(await file.length(), result.processedSizeBytes);
    expect(file.path, contains('/imageutil-work-v1/session_'));
    return img.decodeImage(await file.readAsBytes())!;
  }

  test(
    'image conversion and resize write full-resolution file-backed results',
    () async {
      for (final format in [
        OutputFormat.png,
        OutputFormat.jpeg,
        OutputFormat.gif,
      ]) {
        final converted = await service.convertImage(
          imageFile: source,
          format: format,
        );
        final image = await pixels(converted);
        expect((image.width, image.height), (160, 100));
        expect(converted!.processedFilePath, endsWith('.${format.extension}'));
      }
      final resized = await pixels(
        await service.resizeImage(imageFile: source, width: 40, height: 30),
      );
      expect((resized.width, resized.height), (40, 30));
    },
  );

  test(
    'animated conversion keeps frames while JPEG uses the first frame',
    () async {
      final animation = img.Image(width: 40, height: 20);
      img.fill(animation, color: img.ColorRgb8(255, 0, 0));
      final second = img.Image(width: 40, height: 20);
      img.fill(second, color: img.ColorRgb8(0, 0, 255));
      animation.addFrame(second);
      final file = await File(
        '${directory.path}/animated.gif',
      ).writeAsBytes(img.encodeGif(animation));
      final gif = await pixels(
        await service.convertImage(imageFile: file, format: OutputFormat.gif),
      );
      expect(gif.numFrames, 2);
      final jpeg = await pixels(
        await service.convertImage(imageFile: file, format: OutputFormat.jpeg),
      );
      expect(jpeg.numFrames, 1);
      expect(jpeg.getPixel(10, 10).r, greaterThan(200));
    },
  );

  test('metadata dimensions match the display orientation', () async {
    expect(await service.getImageDimensions(source), const Size(160, 100));
    final image = img.Image(width: 140, height: 80);
    image.exif.imageIfd.orientation = 6;
    final rotated = await File(
      '${directory.path}/rotated.jpg',
    ).writeAsBytes(img.encodeJpg(image));
    expect(await service.getImageDimensions(rotated), const Size(80, 140));
    final bad = await File(
      '${directory.path}/bad.png',
    ).writeAsString('not an image');
    expect(await service.getImageDimensions(bad), isNull);
  });

  test(
    'regular, circular and fit crops preserve dimensions and transparency',
    () async {
      final preset = await pixels(
        await service.cropImage(imageFile: source, preset: CropPreset.square),
      );
      expect((preset.width, preset.height), (100, 100));
      final cropped = await pixels(
        await service.cropImageByBounds(
          imageFile: source,
          x: 10,
          y: 20,
          width: 60,
          height: 40,
        ),
      );
      expect((cropped.width, cropped.height), (60, 40));
      final circle = await pixels(
        await service.cropImageByBounds(
          imageFile: source,
          x: 0,
          y: 0,
          width: 60,
          height: 60,
          circular: true,
        ),
      );
      expect(circle.getPixel(0, 0).a, 0);
      expect(circle.getPixel(30, 30).a, 255);
      final fitted = await pixels(
        await service.cropImageFitToAspectRatio(
          imageFile: source,
          aspectRatio: 1,
          backgroundColor: const Color(0xFF00FF00),
        ),
      );
      expect((fitted.width, fitted.height), (100, 100));
      expect(fitted.getPixel(50, 0).g, greaterThan(180));
    },
  );

  test(
    'rounded corners retain source dimensions and transparent corners',
    () async {
      final rounded = await pixels(
        await service.roundCornersImage(imageFile: source, radiusPercent: 1),
      );
      expect((rounded.width, rounded.height), (160, 100));
      expect(rounded.getPixel(0, 0).a, 0);
      expect(rounded.getPixel(80, 50).a, 255);
    },
  );

  test('batch PDF retains the input order and page count', () async {
    final second = await File(
      '${directory.path}/second.png',
    ).writeAsBytes(img.encodePng(img.Image(width: 80, height: 40)));
    final result = await service.convertImagesToPdf(
      imageFiles: [source, second],
    );
    expect(result, isNotNull);
    expect(result!.sourceFiles, [source, second]);
    expect(
      result.originalSizeBytes,
      await source.length() + await second.length(),
    );
    final file = File(result.processedFilePath);
    final bytes = await file.readAsBytes();
    expect(bytes.length, result.processedSizeBytes);
    final pdfText = latin1.decode(bytes);
    expect(pdfText, startsWith('%PDF-'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdfText).length, 2);
  });

  test('invalid image does not leave a partial generated file', () async {
    final bad = await File('${directory.path}/bad.png').writeAsString('bad');
    expect(
      await service.convertImage(imageFile: bad, format: OutputFormat.jpeg),
      isNull,
    );
    final generated = directory
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) =>
              f.path.contains('/imageutil-work-v1/') &&
              !f.path.endsWith('/.active'),
        );
    expect(generated, isEmpty);
  });

  test('discard and close only remove workspace-owned intermediates', () async {
    final staged = await service.stagePickedImage(source);
    final result = await service.resizeImage(
      imageFile: staged!,
      width: 40,
      height: 30,
    );
    messenger.setMockMethodCallHandler(
      gallery,
      (_) async => {'isSuccess': false},
    );
    final exported = File(
      await service.saveProcessedCopy(result!.processedFilePath),
    );
    final secondWorkspace = ImageWorkspace();
    try {
      final other = await secondWorkspace.stage(source, 'other');
      await workspace.discard(source.path);
      await workspace.discard(other.path);
      await workspace.discard(staged.path);
      expect(await staged.exists(), isFalse);
      expect(await source.exists(), isTrue);
      expect(await other.exists(), isTrue);
      await workspace.close();
      expect(await File(result.processedFilePath).exists(), isFalse);
      expect(await source.exists(), isTrue);
      expect(await exported.exists(), isTrue);
      expect(await other.exists(), isTrue);
    } finally {
      await secondWorkspace.close();
    }
  });

  test(
    'stale-session sweep skips active workspaces and unrelated directories',
    () async {
      final staged = await workspace.stage(source, 'current');
      final root = File(staged.path).parent.parent;
      final abandoned = await Directory(
        '${root.path}/session_abandoned',
      ).create();
      await File('${abandoned.path}/partial.jpg').writeAsString('partial');
      final unrelated = await Directory('${root.path}/unrelated').create();
      await File('${unrelated.path}/keep').writeAsString('keep');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await ImageWorkspace.cleanAbandoned(maxAge: Duration.zero);
      expect(await abandoned.exists(), isFalse);
      expect(await staged.exists(), isTrue);
      expect(await unrelated.exists(), isTrue);
      expect(await source.exists(), isTrue);
    },
  );
}
