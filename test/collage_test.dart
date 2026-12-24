import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/collage/model/collage_layout.dart';
import 'package:imageeditor/src/features/collage/service/collage_service.dart';
import 'package:imageeditor/src/features/collage/view/collage_screen.dart';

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
  late CollageService service;
  late File red;
  late File blue;
  late File broken;

  File writePhoto(String name, img.Image image) =>
      File('${directory.path}/$name.png')
        ..writeAsBytesSync(img.encodePng(image));

  setUp(() {
    directory = Directory.systemTemp.createTempSync('imageutil_collage_');
    workspace = ImageWorkspace();
    service = CollageService(workspace: workspace);
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
    // Only the center of this wide image is red. The collage should crop it.
    red = writePhoto(
      'red',
      img.fillRect(
        img.Image(width: 90, height: 30)..clear(img.ColorRgb8(0, 255, 0)),
        x1: 24,
        y1: 0,
        x2: 65,
        y2: 29,
        color: img.ColorRgb8(255, 0, 0),
      ),
    );
    blue = writePhoto(
      'blue',
      img.Image(width: 30, height: 90)..clear(img.ColorRgb8(0, 0, 255)),
    );
    broken = File('${directory.path}/broken.png')..writeAsStringSync('bad');
  });

  tearDown(() async {
    await workspace.close();
    for (final channel in [picker, paths, gallery, sharing]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    directory.deleteSync(recursive: true);
  });

  test('all layouts fit 2–12 photos without overlap and remain distinct', () {
    for (final size in CollageSize.values) {
      for (var count = minCollagePhotos; count <= maxCollagePhotos; count++) {
        final firstTiles = <Object>{};
        for (final layout in CollageLayout.values) {
          final tiles = layout.tiles(size, count);
          expect(tiles, hasLength(count));
          firstTiles.add(tiles.first);
          for (final (i, tile) in tiles.indexed) {
            expect(tile.width, greaterThan(0));
            expect(tile.height, greaterThan(0));
            expect(tile.x, greaterThanOrEqualTo(3));
            expect(tile.y, greaterThanOrEqualTo(3));
            expect(tile.x + tile.width, lessThanOrEqualTo(267));
            expect(tile.y + tile.height, lessThanOrEqualTo(size.height - 3));
            for (final other in tiles.skip(i + 1)) {
              expect(
                tile.x + tile.width + 3 <= other.x ||
                    other.x + other.width + 3 <= tile.x ||
                    tile.y + tile.height + 3 <= other.y ||
                    other.y + other.height + 3 <= tile.y,
                isTrue,
              );
            }
          }
        }
        expect(firstTiles, hasLength(3));
      }
    }
  });

  test('renders photo-filled thumbnails and JPEGs in both sizes', () async {
    final thumbnails = await service.buildThumbnails([red, blue]);
    expect(thumbnails, hasLength(6));
    for (final size in CollageSize.values) {
      for (final layout in CollageLayout.values) {
        final thumb = img.decodeJpg(thumbnails[(size: size, layout: layout)]!)!;
        expect((thumb.width, thumb.height), (270, size.height));
      }
      final style = (size: size, layout: CollageLayout.grid);
      final result = await service.createCollage([red, blue], style);
      expect(result.dimensions, (width: 1080, height: size.height * 4));
      expect(result.fileName, endsWith('.jpg'));
      final jpeg = img.decodeJpg(
        File(result.processedFilePath).readAsBytesSync(),
      )!;
      expect((jpeg.width, jpeg.height), (1080, size.height * 4));
      expect(jpeg.getPixel(40, jpeg.height ~/ 2).r, greaterThan(240));
      expect(jpeg.getPixel(40, jpeg.height ~/ 2).g, lessThan(15));
      expect(jpeg.getPixel(800, jpeg.height ~/ 2).b, greaterThan(240));
      final border = jpeg.getPixel(2, 2);
      expect([border.r, border.g, border.b], everyElement(greaterThan(240)));
    }
  });

  test('invalid source and selection counts leave no collage export', () async {
    const style = (size: CollageSize.square, layout: CollageLayout.grid);
    await expectLater(service.createCollage([red], style), throwsRangeError);
    await expectLater(
      service.createCollage(List.filled(13, red), style),
      throwsRangeError,
    );
    await expectLater(
      service.createCollage([red, broken], style),
      throwsA(
        isA<CollageInputIssue>().having(
          (e) => e.fileName,
          'name',
          'broken.png',
        ),
      ),
    );
    expect(
      directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.uri.pathSegments.last.startsWith('collage_')),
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

  testWidgets('the Tools drawer opens Collage', (tester) async {
    await tester.pumpWidget(const ImageCompressorApp());
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Collage'));
    await tester.pumpAndSettle();
    expect(find.byType(CollageScreen), findsOneWidget);
  });

  testWidgets('selects photos, previews Story, saves and shares the preview', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 740);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var selection = [red.path];
    String? savedFile;
    String? sharedFile;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickMultiImage');
      expect(call.arguments['limit'], maxCollagePhotos);
      return selection;
    });
    messenger.setMockMethodCallHandler(gallery, (call) async {
      savedFile = call.arguments['filePath'] as String;
      return {'isSuccess': true};
    });
    messenger.setMockMethodCallHandler(sharing, (call) async {
      sharedFile = (call.arguments['paths'] as List).single as String;
      return 'dev.fluttercommunity.plus/share/unavailable';
    });

    await tester.pumpWidget(const ImageCompressorApp());
    await tester.ensureVisible(find.text('Collage'));
    await tester.tap(find.text('Collage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose photos'));
    await tester.pumpAndSettle();
    expect(find.text('Choose at least 2 photos.'), findsOneWidget);

    selection = [red.path, ...List.filled(11, blue.path), broken.path];
    await tester.runAsync(() => tester.tap(find.text('Choose photos')));
    await waitFor(tester, find.text('12 photos selected'));
    for (final layout in CollageLayout.values) {
      expect(find.text(layout.label), findsOneWidget);
    }
    selection = [red.path, broken.path];
    await tester.runAsync(() => tester.tap(find.text('Change photos')));
    await waitFor(tester, find.textContaining('broken.png'));
    expect(find.text('12 photos selected'), findsOneWidget);

    await tester.tap(find.text('Story (9:16)'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Featured'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Featured')));
    await waitFor(tester, find.text('1080 × 1920 px · JPEG'));

    await tester.ensureVisible(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Share')));
    await tester.pumpAndSettle();
    expect(sharedFile, endsWith('.jpg'));

    await tester.runAsync(() => tester.tap(find.text('Save')));
    await waitFor(tester, find.textContaining('Saved to:'));
    expect(savedFile, sharedFile);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('12 photos selected'), findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<CollageSize>>(
            find.byType(SegmentedButton<CollageSize>),
          )
          .selected,
      {CollageSize.story},
    );
  });
}
