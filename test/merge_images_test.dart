import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/service/image_tools_service.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/merge/model/merge_direction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const gallery = MethodChannel('com.fluttercandies/saver_gallery');
  const sharing = MethodChannel('dev.fluttercommunity.plus/share');
  late Directory directory;
  late ImageWorkspace workspace;
  late ImageToolsService service;
  late File red;
  late File blue;

  File writePng(String name, img.Image image) =>
      File('${directory.path}/$name.png')
        ..writeAsBytesSync(img.encodePng(image));

  (int, int, int) rgbAt(img.Image image, int x, int y) {
    final pixel = image.getPixel(x, y);
    return (pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt());
  }

  setUp(() {
    directory = Directory.systemTemp.createTempSync('imageutil_merge_');
    workspace = ImageWorkspace();
    service = ImageToolsService(workspace: workspace);
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
    red = writePng(
      'red',
      img.Image(width: 20, height: 40)..clear(img.ColorRgb8(255, 0, 0)),
    );
    blue = writePng(
      'blue',
      img.Image(width: 40, height: 20, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255))
        ..setPixelRgba(10, 10, 0, 0, 255, 0)
        ..setPixelRgba(11, 10, 0, 0, 255, 128),
    );
  });

  tearDown(() async {
    await workspace.close();
    for (final channel in [picker, paths, gallery, sharing]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    directory.deleteSync(recursive: true);
  });

  test(
    'vertical merge centers input pixels and flattens alpha onto white',
    () async {
      final result = await service.mergeImages(
        imageFiles: [red, blue],
        direction: MergeDirection.vertical,
        format: OutputFormat.png,
      );
      expect(result.dimensions, (width: 40, height: 60));
      expect(result.fileName, endsWith('.png'));
      expect(result.originalSizeBytes, red.lengthSync() + blue.lengthSync());
      final image = img.decodePng(
        File(result.processedFilePath).readAsBytesSync(),
      )!;
      expect((image.width, image.height), (40, 60));
      expect(rgbAt(image, 9, 0), (255, 255, 255));
      expect(rgbAt(image, 10, 0), (255, 0, 0));
      expect(rgbAt(image, 29, 39), (255, 0, 0));
      expect(rgbAt(image, 30, 39), (255, 255, 255));
      expect(rgbAt(image, 0, 40), (0, 0, 255));
      expect(rgbAt(image, 10, 50), (255, 255, 255));
      expect(rgbAt(image, 11, 50), (127, 127, 255));
      expect(image.hasAlpha, isFalse);
    },
  );

  test('horizontal merge writes JPEG in the requested order', () async {
    final result = await service.mergeImages(
      imageFiles: [blue, red],
      direction: MergeDirection.horizontal,
      format: OutputFormat.jpeg,
    );
    expect(result.sourceFiles, [blue, red]);
    expect(result.fileName, endsWith('.jpg'));
    final image = img.decodeJpg(
      File(result.processedFilePath).readAsBytesSync(),
    )!;
    expect((image.width, image.height), (60, 40));
    expect(image.getPixel(20, 20).b, greaterThan(240));
    expect(image.getPixel(50, 20).r, greaterThan(240));
    expect(rgbAt(image, 20, 2), (255, 255, 255));
  });

  test(
    'merge uses displayed orientation and the first animation frame',
    () async {
      final rotated = img.Image(width: 18, height: 12)
        ..clear(img.ColorRgb8(255, 0, 0));
      rotated.exif.imageIfd.orientation = 6;
      final photo = File('${directory.path}/rotated.jpg')
        ..writeAsBytesSync(img.encodeJpg(rotated));
      final animation = img.Image(width: 32, height: 10)
        ..clear(img.ColorRgb8(0, 255, 0))
        ..addFrame(
          img.Image(width: 32, height: 10)..clear(img.ColorRgb8(0, 0, 255)),
        );
      final animated = File('${directory.path}/animated.gif')
        ..writeAsBytesSync(img.encodeGif(animation));

      final result = await service.mergeImages(
        imageFiles: [photo, animated],
        direction: MergeDirection.horizontal,
        format: OutputFormat.png,
      );
      final image = img.decodePng(
        File(result.processedFilePath).readAsBytesSync(),
      )!;
      expect((image.width, image.height), (44, 18));
      expect(image.getPixel(11, 17).r, greaterThan(240));
      expect(rgbAt(image, 12, 3), (255, 255, 255));
      expect(rgbAt(image, 12, 4), (0, 255, 0));
    },
  );

  test('invalid input or oversized canvas leaves no output file', () async {
    final bad = File('${directory.path}/broken.png')..writeAsStringSync('bad');
    Future<void> merge(List<File> files) => service.mergeImages(
      imageFiles: files,
      direction: MergeDirection.horizontal,
      format: OutputFormat.png,
    );

    await expectLater(
      merge([red, bad]),
      throwsA(
        isA<MergeInputIssue>().having((e) => e.fileName, 'name', 'broken.png'),
      ),
    );
    final wide = writePng('wide', img.Image(width: 5100, height: 1));
    final tall = writePng('tall', img.Image(width: 1, height: 5100));
    for (final sources in [
      [wide, wide],
      [wide, tall],
    ]) {
      await expectLater(
        merge(sources),
        throwsA(ConversionInputIssue.invalidDimensions),
      );
    }
    expect(
      directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.uri.pathSegments.last.startsWith('merged_')),
      isEmpty,
    );
  });

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(finder, findsOneWidget);
  }

  Future<void> pick(WidgetTester tester, List<File> files) async {
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickMultiImage');
      expect(call.arguments['limit'], maxMergeImages);
      return [for (final file in files) file.path];
    });
    await tester.tap(find.text('Choose images'));
    await tester.pumpAndSettle();
  }

  testWidgets('home tool supports drag, export, and returning to edit', (
    tester,
  ) async {
    final savedFiles = <String>[];
    final sharedFiles = <String>[];
    messenger.setMockMethodCallHandler(gallery, (call) async {
      savedFiles.add(call.arguments['fileName'] as String);
      return {'isSuccess': true};
    });
    messenger.setMockMethodCallHandler(sharing, (call) async {
      sharedFiles.addAll((call.arguments['paths'] as List).cast<String>());
      return 'dev.fluttercommunity.plus/share/unavailable';
    });

    await tester.pumpWidget(const ImageCompressorApp());
    await tester.ensureVisible(find.text('Merge Images'));
    await tester.tap(find.text('Merge Images'));
    await tester.pumpAndSettle();
    final merge = find.widgetWithText(FilledButton, 'Merge');
    expect(tester.widget<FilledButton>(merge).onPressed, isNull);
    await pick(tester, [red]);
    expect(tester.widget<FilledButton>(merge).onPressed, isNull);
    await pick(tester, [red, blue]);
    await pick(tester, []);
    expect(find.text('2 images selected'), findsOneWidget);

    final firstHandle = find.byTooltip('Reorder red.png');
    final drag = await tester.startGesture(tester.getCenter(firstHandle));
    for (var step = 0; step < 8; step++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('blue.png')).dy,
      lessThan(tester.getTopLeft(find.text('red.png')).dy),
    );

    await tester.tap(find.text('Horizontal'));
    await tester.tap(find.text('PNG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JPEG').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(merge));
    await waitFor(tester, find.text('60 × 40 px · JPEG'));
    expect(find.byType(ImageResultCard), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('Save')));
    await waitFor(tester, find.textContaining('Saved to:'));
    await tester.runAsync(() => tester.tap(find.text('Share')));
    await tester.pumpAndSettle();
    expect(savedFiles.single, endsWith('.jpg'));
    final shared = File(sharedFiles.single);
    expect(shared.uri.pathSegments.last, savedFiles.single);
    final image = img.decodeJpg(shared.readAsBytesSync())!;
    expect(image.getPixel(20, 20).b, greaterThan(240));

    await tester.runAsync(() => tester.tap(find.byTooltip('Back')));
    await tester.pumpAndSettle();
    expect(find.text('2 images selected'), findsOneWidget);
    expect(find.text('JPEG'), findsOneWidget);
    final direction = tester.widget<SegmentedButton<MergeDirection>>(
      find.byType(SegmentedButton<MergeDirection>),
    );
    expect(direction.selected, {MergeDirection.horizontal});
    expect(
      tester.getTopLeft(find.text('blue.png')).dy,
      lessThan(tester.getTopLeft(find.text('red.png')).dy),
    );
    await tester.tap(find.byTooltip('Remove blue.png'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(merge).onPressed, isNull);
  });

  testWidgets('drawer opens Merge Images and input errors keep the selection', (
    tester,
  ) async {
    final bad = File('${directory.path}/broken.png')..writeAsStringSync('bad');
    await tester.pumpWidget(const ImageCompressorApp());
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Merge Images'));
    await tester.pumpAndSettle();
    await pick(tester, [red, bad]);
    await tester.runAsync(() => tester.tap(find.text('Merge')));
    await waitFor(
      tester,
      find.text('broken.png\nUnsupported or damaged image.'),
    );
    expect(find.text('2 images selected'), findsOneWidget);
    expect(find.text('Merged Image'), findsNothing);
    await tester.runAsync(() => tester.tap(find.byTooltip('Back')));
    await tester.pumpAndSettle();
    expect(find.text('Image Utils'), findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).drawer, isNotNull);
    expect(
      tester.state<ScaffoldState>(find.byType(Scaffold)).isDrawerOpen,
      isFalse,
    );
  });
}
