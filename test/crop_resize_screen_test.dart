import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const gallery = MethodChannel('com.fluttercandies/saver_gallery');
  const sharing = MethodChannel('dev.fluttercommunity.plus/share');
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('imageutil_crop_resize_');
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
  });

  tearDown(() {
    for (final channel in [picker, paths, gallery, sharing]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    directory.deleteSync(recursive: true);
  });

  File png(String name, int width, int height) => File(
    '${directory.path}/$name.png',
  )..writeAsBytesSync(img.encodePng(img.Image(width: width, height: height)));

  void setViewport(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> waitFor(WidgetTester tester, String label) async {
    final finder = find.text(label);
    for (
      var attempt = 0;
      attempt < 200 && finder.evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(finder, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final finder = find.text(label);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(finder));
  }

  Future<void> select(
    WidgetTester tester,
    String tool,
    List<File> files,
  ) async {
    messenger.setMockMethodCallHandler(
      picker,
      (call) async => call.method == 'pickImage'
          ? files.single.path
          : files.map((file) => file.path).toList(),
    );
    await tester.pumpWidget(const ImageCompressorApp());
    await tester.ensureVisible(find.text(tool));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tool));
    await tester.pumpAndSettle();
    await tap(tester, tool == 'Resize' ? 'Choose images' : 'Choose image');
    await waitFor(tester, switch (tool) {
      'Resize' => '${files.length} selected',
      'Crop' => 'Crop image',
      _ => 'Generate',
    });
  }

  Future<void> closeTool(WidgetTester tester) async {
    await tester.runAsync(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpAndSettle();
  }

  for (final (width, height, expected) in [(640, 640, 640), (1600, 8, 8)]) {
    testWidgets(
      'Square crop keeps the full ${expected}px square for ${width}x$height',
      (tester) async {
        setViewport(tester, const Size(390, 700));
        await select(tester, 'Crop', [png('photo', width, height)]);
        await tap(tester, 'Crop image');
        await waitFor(tester, 'Cropped Image');
        final card = tester.widget<ImageResultCard>(
          find.byType(ImageResultCard),
        );
        final raster = img.decodeImage(card.file.readAsBytesSync())!;
        expect((raster.width, raster.height), (expected, expected));
        expect(card.fileName, 'photo_cropped.jpg');
        await closeTool(tester);
      },
    );
  }

  testWidgets(
    'Vertical crop drag updates source pixels and survives rotation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      setViewport(tester, const Size(390, 700));
      await select(tester, 'Crop', [png('photo', 640, 480)]);
      final handle = find.bySemanticsLabel('Bottom right crop handle');
      await tester.dragFrom(tester.getCenter(handle), const Offset(0, -55));
      await tester.pumpAndSettle();
      final sizeText = find.textContaining(RegExp(r'^Output \d+ × \d+ px'));
      final label = tester.widget<Text>(sizeText).data!;
      expect(label, isNot('Output 480 × 480 px'));

      tester.view.physicalSize = const Size(700, 390);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      final padding = find.text('Pad to aspect ratio');
      await tester.ensureVisible(padding);
      await tester.pumpAndSettle();
      await tester.tap(padding);
      await tester.pumpAndSettle();
      expect(
        find.text('Canvas 640 × 640 px · Image 640 × 480 px'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await closeTool(tester);
    },
  );

  testWidgets('Crop rotates a full image and keeps edits on return', (
    tester,
  ) async {
    setViewport(tester, const Size(390, 700));
    await select(tester, 'Crop', [png('rotate', 160, 100)]);
    await tester.tap(find.byTooltip('Rotate right'));
    await tester.pumpAndSettle();
    await tap(tester, 'Free');
    await tester.pumpAndSettle();
    await tap(tester, 'Use full image');
    await waitFor(tester, 'Output 100 × 160 px');
    await tap(tester, 'Crop image');
    await waitFor(tester, 'Cropped Image');
    final card = tester.widget<ImageResultCard>(find.byType(ImageResultCard));
    final image = img.decodeImage(card.file.readAsBytesSync())!;
    expect((image.width, image.height), (100, 160));
    await tester.tap(find.byTooltip('Back'));
    await waitFor(tester, 'Output 100 × 160 px');
    await closeTool(tester);
  });

  testWidgets('Image Info opens from home and keeps details on invalid input', (
    tester,
  ) async {
    setViewport(tester, const Size(390, 700));
    var input = png('details', 160, 100);
    messenger.setMockMethodCallHandler(picker, (_) async => input.path);
    await tester.pumpWidget(const ImageCompressorApp());
    await tap(tester, 'Image Info');
    await tester.pumpAndSettle();
    await tap(tester, 'Choose image');
    await waitFor(tester, 'EXIF');
    expect(find.text('160 × 100 px'), findsOneWidget);
    expect(find.text('No supported EXIF details found.'), findsOneWidget);

    input = File('${directory.path}/broken.png')..writeAsStringSync('invalid');
    await tap(tester, 'Choose another image');
    await waitFor(tester, 'Unsupported or damaged image.');
    expect(find.text('160 × 100 px'), findsOneWidget);
    await closeTool(tester);
  });

  testWidgets('Passport Size locks the editor and saves and shares the JPG', (
    tester,
  ) async {
    setViewport(tester, const Size(390, 700));
    final input = png('portrait', 160, 100);
    await select(tester, 'Passport Size', [input]);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byTooltip('Rotate right'), findsNothing);
    expect(find.text('Pad to aspect ratio'), findsNothing);
    expect(find.text('Output format'), findsNothing);
    expect(find.text('630 × 810 px · JPG'), findsOneWidget);

    await tap(tester, 'Generate');
    await waitFor(tester, 'Passport Image');
    final card = tester.widget<ImageResultCard>(find.byType(ImageResultCard));
    expect(card.fileName, 'portrait_passport.jpg');
    final output = img.decodeJpg(card.file.readAsBytesSync())!;
    expect((output.width, output.height), (630, 810));

    String? savedName;
    String? sharedPath;
    messenger.setMockMethodCallHandler(gallery, (call) async {
      savedName = call.arguments['fileName'] as String;
      return {'isSuccess': true};
    });
    messenger.setMockMethodCallHandler(sharing, (call) async {
      sharedPath = (call.arguments['paths'] as List).single as String;
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    await tap(tester, 'Save');
    await waitFor(tester, 'Saved passport image.');
    expect(savedName, card.fileName);
    await tap(tester, 'Share');
    await tester.pumpAndSettle();
    expect(sharedPath, card.file.path);

    await tester.tap(find.byTooltip('Back'));
    await waitFor(tester, 'Generate');
    expect(find.text('Choose another image'), findsOneWidget);
    await closeTool(tester);
  });

  testWidgets(
    'Round Corners previews the radius and exports a transparent PNG',
    (tester) async {
      setViewport(tester, const Size(390, 700));
      final source = png('landscape', 160, 100);
      await select(tester, 'Round Corners', [source]);
      final slider = find.byType(Slider);
      expect(tester.widget<Slider>(slider).max, 0.5);
      final track = tester.getRect(slider);
      await tester.tapAt(Offset(track.right - 5, track.center.dy));
      await tester.pumpAndSettle();
      expect(
        find.text('Corner radius: 50% of the shorter side'),
        findsOneWidget,
      );

      await tap(tester, 'Generate');
      await waitFor(tester, 'Rounded Image');
      final card = tester.widget<ImageResultCard>(find.byType(ImageResultCard));
      expect(card.fileName, 'landscape_rounded.png');
      expect(card.showTransparency, isTrue);
      final output = img.decodePng(card.file.readAsBytesSync())!;
      expect((output.width, output.height), (160, 100));
      expect(output.getPixel(0, 0).a, 0);
      expect(output.getPixel(80, 50).a, 255);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      await closeTool(tester);
    },
  );

  testWidgets('Resize scrolls with a compact viewport and an open keyboard', (
    tester,
  ) async {
    setViewport(tester, const Size(390, 600));
    await select(tester, 'Resize', [png('photo', 120, 80)]);
    await tester.tap(find.byType(TextField).first);
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '60');
    final action = find.text('Resize images');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    expect(action.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeTool(tester);
  });

  testWidgets('Resize names failed files and only retries failed saves', (
    tester,
  ) async {
    setViewport(tester, const Size(460, 900));
    final broken = File('${directory.path}/broken.heic')
      ..writeAsStringSync('broken');
    await select(tester, 'Resize', [
      png('wide', 120, 80),
      png('tall', 80, 120),
      broken,
    ]);
    final saveNames = <String>[];
    final shareNames = <String>[];
    messenger.setMockMethodCallHandler(paths, (call) async {
      if (call.method == 'getTemporaryDirectory') return directory.path;
      throw PlatformException(code: 'storage_unavailable');
    });
    messenger.setMockMethodCallHandler(gallery, (call) async {
      saveNames.add(call.arguments['fileName'] as String);
      return {'isSuccess': saveNames.length != 2};
    });
    messenger.setMockMethodCallHandler(sharing, (call) async {
      for (final path in (call.arguments['paths'] as List).cast<String>()) {
        shareNames.add(File(path).uri.pathSegments.last);
      }
      return 'dev.fluttercommunity.plus/share/unavailable';
    });

    await tester.enterText(find.byType(TextField).first, '60');
    await tester.enterText(find.byType(TextField).last, '60');
    await tap(tester, 'Resize images');
    await waitFor(tester, 'Resized Images');
    expect(find.text('broken.heic'), findsOneWidget);
    expect(find.textContaining('HEIC/HEIF is unsupported'), findsOneWidget);
    expect(find.text('wide_60x40.jpg'), findsOneWidget);
    expect(find.text('tall_40x60.jpg'), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('Save').first));
    await waitFor(tester, 'Saved to Photos');
    await tap(tester, 'Save all');
    await waitFor(tester, 'Saved 0 images. 1 failed. Try saving again.');
    await tap(tester, 'Save all');
    await waitFor(tester, 'All saved');
    expect(saveNames, ['wide_60x40.jpg', 'tall_40x60.jpg', 'tall_40x60.jpg']);

    await tap(tester, 'Share all');
    await tester.pumpAndSettle();
    expect(shareNames, ['wide_60x40.jpg', 'tall_40x60.jpg']);
    await closeTool(tester);
  });
}
