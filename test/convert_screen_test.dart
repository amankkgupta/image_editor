import 'dart:async';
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
  late File first;
  late File second;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('imageutil_convert_');
    first = File('${directory.path}/first.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 16, height: 24)));
    second = File('${directory.path}/second.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 24, height: 16)));
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
  });

  tearDown(() {
    for (final channel in [picker, paths, gallery, sharing]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    directory.deleteSync(recursive: true);
  });

  Future<void> choose(
    WidgetTester tester,
    List<File> files, {
    String tool = 'Convert',
  }) async {
    messenger.setMockMethodCallHandler(
      picker,
      (_) async => files.map((file) => file.path).toList(),
    );
    await tester.pumpWidget(const ImageCompressorApp());
    await tester.tap(find.text(tool));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose images'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAsync(WidgetTester tester, String text) =>
      tester.runAsync(() => tester.tap(find.text(text)));

  Future<void> waitFor(WidgetTester tester, String text) async {
    final label = find.text(text);
    for (
      var attempt = 0;
      attempt < 300 && label.evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(label, findsOneWidget);
  }

  testWidgets('PDF pages can be reordered and bad pages require a decision', (
    tester,
  ) async {
    final bad = File('${directory.path}/broken.heic')..writeAsStringSync('bad');
    await choose(tester, [first, second, bad], tool: 'Image to PDF');
    final handle = find.byTooltip('Reorder page 1');
    final drag = await tester.startGesture(tester.getCenter(handle));
    await drag.moveBy(const Offset(0, 10));
    await tester.pump();
    await drag.moveBy(const Offset(0, 55));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'second.png'),
        matching: find.text('Page 1'),
      ),
      findsOneWidget,
    );

    await tapAsync(tester, 'Create PDF');
    await waitFor(tester, 'Some pages could not be added');
    await tester.pumpAndSettle();
    expect(find.text('broken.heic'), findsWidgets);
    await tester.tap(find.text('Review selection'));
    await tester.pumpAndSettle();
    await waitFor(tester, 'Create PDF');
    expect(find.textContaining('HEIC/HEIF is unsupported'), findsOneWidget);
    expect(find.text('PDF ready'), findsNothing);

    await tapAsync(tester, 'Create PDF');
    await waitFor(tester, 'Some pages could not be added');
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Create PDF'),
        ),
      ),
    );
    await waitFor(tester, 'PDF ready');
    expect(find.text('PDF created with 2 pages.'), findsOneWidget);
  });

  testWidgets(
    'Back stays on an active conversion and Cancel removes its output',
    (tester) async {
      await choose(tester, [first]);
      final workspaceRequest = Completer<String>();
      messenger.setMockMethodCallHandler(paths, (_) => workspaceRequest.future);

      await tapAsync(tester, 'Convert images');
      await tester.pump();
      expect(find.text('Converting · 0 of 1'), findsOneWidget);
      final back = tester.widget<IconButton>(
        find.ancestor(
          of: find.byType(BackButtonIcon),
          matching: find.byType(IconButton),
        ),
      );
      expect(back.onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Converting · 0 of 1'), findsOneWidget);

      await tester.tap(find.text('Cancel conversion'));
      await tester.pump();
      expect(find.text('Cancelling…'), findsOneWidget);
      await tester.runAsync(
        () async => workspaceRequest.complete(directory.path),
      );
      await waitFor(tester, 'Conversion cancelled.');
      expect(find.byType(ImageResultCard), findsNothing);
      expect(
        directory
            .listSync(recursive: true)
            .whereType<File>()
            .map((file) => file.path)
            .where((path) => !path.endsWith('/.active')),
        everyElement(isNot(contains('/imageutil-work-v1/session_'))),
      );
    },
  );

  testWidgets(
    'Save all retries only failed files and Share uses result names',
    (tester) async {
      await choose(tester, [first, second]);
      messenger.setMockMethodCallHandler(paths, (call) async {
        if (call.method == 'getTemporaryDirectory') return directory.path;
        throw PlatformException(code: 'storage_unavailable');
      });
      final saveNames = <String>[];
      messenger.setMockMethodCallHandler(gallery, (call) async {
        saveNames.add(call.arguments['fileName'] as String);
        return {'isSuccess': saveNames.length != 2};
      });
      final shareNames = <String>[];
      messenger.setMockMethodCallHandler(sharing, (call) async {
        final files = (call.arguments['paths'] as List).cast<String>();
        shareNames.addAll(
          files.map((path) => File(path).uri.pathSegments.last),
        );
        return 'dev.fluttercommunity.plus/share/unavailable';
      });

      await tapAsync(tester, 'Convert images');
      await waitFor(tester, 'Converted Images');
      final names = tester
          .widgetList<ImageResultCard>(find.byType(ImageResultCard))
          .map((card) => card.fileName)
          .toList();
      expect(names, hasLength(2));
      expect(names.first, startsWith('first_'));
      expect(names.last, startsWith('second_'));

      await tapAsync(tester, 'Save all');
      await waitFor(tester, 'Saved 1 file. 1 failed. Try saving again.');
      expect(saveNames, names);
      await tapAsync(tester, 'Save all');
      await waitFor(tester, 'Saved 1 file.');
      expect(saveNames, [...names, names.last]);

      await tapAsync(tester, 'Share all');
      await tester.pumpAndSettle();
      expect(shareNames, names);
    },
  );
}
