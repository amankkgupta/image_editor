import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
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
    'GIF conversion keeps transparent pixels and animation timing',
    () async {
      final animation = img.Image(
        width: 32,
        height: 32,
        numChannels: 4,
        frameDuration: 120,
        loopCount: 3,
      );
      animation.setPixelRgba(6, 6, 0, 0, 0, 255);
      final second = img.Image(
        width: 32,
        height: 32,
        numChannels: 4,
        frameDuration: 250,
      );
      second.setPixelRgba(12, 12, 255, 0, 0, 255);
      animation.addFrame(second);
      final file = await File(
        '${directory.path}/alpha.png',
      ).writeAsBytes(img.encodePng(animation));

      final gif = await pixels(
        await service.convertImage(imageFile: file, format: OutputFormat.gif),
      );
      expect(gif.frames.map((frame) => frame.frameDuration), [120, 250]);
      expect(gif.loopCount, 3);
      expect(gif.frames.first.getPixel(0, 0).a, 0);
      expect(gif.frames.first.getPixel(6, 6).a, 255);
      expect(gif.frames.last.getPixel(6, 6).a, 0);
      expect(gif.frames.last.getPixel(12, 12).r, 255);
    },
  );

  test(
    'JPG, PNG, and PDF strip GPS and keep upright image dimensions',
    () async {
      final photo = img.Image(width: 16, height: 24);
      photo.exif.imageIfd.orientation = 6;
      photo.exif.gpsIfd.setGpsLocation(latitude: 18.5, longitude: 44);
      final file = await File(
        '${directory.path}/photo.jpg',
      ).writeAsBytes(img.encodeJpg(photo));
      for (final format in [OutputFormat.jpeg, OutputFormat.png]) {
        final result = await pixels(
          await service.convertImage(imageFile: file, format: format),
        );
        expect((result.width, result.height), (24, 16));
        expect(result.exif.gpsIfd.hasGPSLatitude, isFalse);
        expect(result.exif.gpsIfd.hasGPSLongitude, isFalse);
      }

      final result = await service.convertImagesToPdf(imageFiles: [file]);
      final pdf = latin1.decode(
        File(result!.processedFilePath).readAsBytesSync(),
      );
      final jpegStart = pdf.indexOf('\xff\xd8');
      final jpegEnd = pdf.indexOf('\xff\xd9', jpegStart) + 2;
      final embedded = img.decodeJpg(
        latin1.encode(pdf.substring(jpegStart, jpegEnd)),
      )!;
      expect((embedded.width, embedded.height), (24, 16));
      expect(embedded.exif.gpsIfd.hasGPSLatitude, isFalse);
      expect(embedded.exif.gpsIfd.hasGPSLongitude, isFalse);
      expect(pdf, isNot(contains('Exif\x00\x00')));
      expect(
        directory
            .listSync(recursive: true)
            .whereType<File>()
            .map((file) => file.path),
        everyElement(isNot(contains('/pdf_page_'))),
      );
    },
  );

  test('PDF assembly consumes prepared pages in the requested order', () async {
    final second = await File(
      '${directory.path}/second.png',
    ).writeAsBytes(img.encodePng(img.Image(width: 80, height: 40)));
    final firstPage = await service.preparePdfPage(source);
    final secondPage = await service.preparePdfPage(second);
    final result = await service.assemblePdf([secondPage, firstPage]);
    final pdf = latin1.decode(
      File(result!.processedFilePath).readAsBytesSync(),
    );
    final firstImage = latin1.decode(File(firstPage.path).readAsBytesSync());
    final secondImage = latin1.decode(File(secondPage.path).readAsBytesSync());
    expect(pdf.indexOf(secondImage), greaterThan(0));
    expect(pdf.indexOf(firstImage), greaterThan(pdf.indexOf(secondImage)));
    expect(result.sourceFiles, [second, source]);
  });

  test(
    'oversized files and unsupported HEIC report specific failures',
    () async {
      final large = File('${directory.path}/large.png');
      large.openSync(mode: FileMode.write)
        ..truncateSync(64 * 1024 * 1024 + 1)
        ..closeSync();
      final heic = await File(
        '${directory.path}/photo.heic',
      ).writeAsBytes([0, 0, 0, 12, ...'ftypheic'.codeUnits]);
      await expectLater(
        service.convertRasterImage(imageFile: large, format: OutputFormat.png),
        throwsA(ConversionInputIssue.tooLarge),
      );
      await expectLater(
        service.preparePdfPage(heic),
        throwsA(ConversionInputIssue.heic),
      );
    },
  );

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
      expect((fitted.width, fitted.height), (160, 160));
      expect(fitted.getPixel(80, 0).g, greaterThan(180));
      expect(fitted.getPixel(80, 80).r, greaterThan(180));
    },
  );

  test(
    'edits preserve PNG alpha and flatten only explicit JPEG output',
    () async {
      final raster = img.Image(width: 40, height: 24, numChannels: 4);
      final transparent = await File(
        '${directory.path}/logo.png',
      ).writeAsBytes(img.encodePng(raster));

      final crop = await service.cropImageByBounds(
        imageFile: transparent,
        x: 0,
        y: 0,
        width: 20,
        height: 12,
        originalName: 'Brand Logo.png',
      );
      expect(crop!.fileName, 'Brand Logo_cropped.png');
      expect((await pixels(crop)).getPixel(5, 5).a, 0);

      final resize = await service.resizeImage(
        imageFile: transparent,
        width: 20,
        height: null,
        mode: ResizeMode.fit,
      );
      expect(resize!.fileName, 'logo_20x12.png');
      expect((await pixels(resize)).getPixel(5, 5).a, 0);

      final padded = await pixels(
        await service.cropImageFitToAspectRatio(
          imageFile: transparent,
          aspectRatio: 1,
          backgroundColor: const Color(0xFFFF0000),
        ),
      );
      expect(padded.getPixel(20, 0).r, 255);
      expect(padded.getPixel(20, 20).a, 0);

      final jpeg = await pixels(
        await service.resizeImage(
          imageFile: transparent,
          width: 20,
          height: 12,
          jpeg: true,
          background: const Color(0xFFFF0000),
        ),
      );
      expect(jpeg.hasAlpha, isFalse);
      expect(jpeg.getPixel(5, 5).r, greaterThan(240));
      expect(jpeg.getPixel(5, 5).g, lessThan(10));
    },
  );

  test('resize fit, fill and stretch keep their output contracts', () async {
    final stripes = img.Image(width: 120, height: 80);
    for (final pixel in stripes) {
      pixel.setRgb(pixel.x < 20 || pixel.x >= 100 ? 255 : 0, 0, 0);
    }
    final file = await File(
      '${directory.path}/stripes.png',
    ).writeAsBytes(img.encodePng(stripes));
    Future<img.Image> resize(ResizeMode mode) async => pixels(
      await service.resizeImage(
        imageFile: file,
        width: 60,
        height: 60,
        mode: mode,
      ),
    );
    final fitted = await resize(ResizeMode.fit);
    final filled = await resize(ResizeMode.fill);
    final stretched = await resize(ResizeMode.stretch);
    expect((fitted.width, fitted.height), (60, 40));
    expect((filled.width, filled.height), (60, 60));
    expect((stretched.width, stretched.height), (60, 60));
    expect(filled.getPixel(3, 30).r, lessThan(10));
    expect(stretched.getPixel(3, 30).r, greaterThan(240));
  });

  test(
    'large edit input headers and out-of-bounds crops are rejected',
    () async {
      final bytes = img.encodeJpg(img.Image(width: 16, height: 16));
      final sof = List.generate(
        bytes.length - 1,
        (index) => index,
      ).firstWhere((index) => bytes[index] == 0xff && bytes[index + 1] == 0xc0);
      const dimension = 6000;
      for (final offset in [sof + 5, sof + 7]) {
        bytes[offset] = dimension >> 8;
        bytes[offset + 1] = dimension & 0xff;
      }
      final oversized = await File(
        '${directory.path}/oversized.jpg',
      ).writeAsBytes(bytes);
      await expectLater(
        service.inspectForEditing(oversized),
        throwsA(ConversionInputIssue.editInputTooLarge),
      );
      await expectLater(
        service.resizeImage(imageFile: oversized, width: 20, height: 20),
        throwsA(ConversionInputIssue.editInputTooLarge),
      );
      await expectLater(
        service.cropImageByBounds(
          imageFile: source,
          x: 150,
          y: 0,
          width: 20,
          height: 20,
        ),
        throwsA(ConversionInputIssue.invalidCrop),
      );
      expect(
        directory
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (file) =>
                  file.path.endsWith('.tmp') || file.path.contains('/cropped_'),
            ),
        isEmpty,
      );
    },
  );

  test(
    'padding keeps the source resolution when possible and caps the canvas',
    () {
      expect(paddedDimensions(const Size(4000, 1000), 1), (
        canvas: (width: 4000, height: 4000),
        content: (width: 4000, height: 1000),
      ));
      expect(paddedDimensions(const Size(10000, 2000), 1).canvas, (
        width: 5000,
        height: 5000,
      ));
      final canvas = paddedDimensions(const Size(12000, 1500), 16 / 9).canvas;
      expect(canvas.width * canvas.height, lessThanOrEqualTo(25000000));
      expect(canvas.width / canvas.height, closeTo(16 / 9, 0.001));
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

  test('named edit exports do not overwrite earlier copies', () async {
    messenger.setMockMethodCallHandler(
      gallery,
      (_) async => {'isSuccess': false},
    );
    final first = await service.saveProcessedCopy(
      source.path,
      fileName: 'photo_cropped.png',
      preserveExisting: true,
    );
    final replacement = await File(
      '${directory.path}/replacement.png',
    ).writeAsBytes(img.encodePng(img.Image(width: 30, height: 20)));
    final second = await service.saveProcessedCopy(
      replacement.path,
      fileName: 'photo_cropped.png',
      preserveExisting: true,
    );
    expect(second, endsWith('photo_cropped_2.png'));
    expect(await File(first).readAsBytes(), await source.readAsBytes());
    expect(await File(second).readAsBytes(), await replacement.readAsBytes());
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
