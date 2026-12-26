import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

void main() {
  testWidgets('Back from a landing-page tool returns to the website', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.defaultRouteNameTestValue = AppRoutes.imageToPdf;
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    var returnsToWebsite = 0;
    await tester.pumpWidget(
      ImageCompressorApp(
        navigatorObservers: [LandingPageBackObserver(() => returnsToWebsite++)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Image to PDF'), findsOneWidget);

    final navigator = Navigator.of(tester.element(find.text('Image to PDF')));
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('Tool preview')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(returnsToWebsite, 0);
    expect(find.text('Image to PDF'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(returnsToWebsite, 1);
  });

  testWidgets('Back from the Flutter tool menu keeps navigation in Flutter', (
    tester,
  ) async {
    var returnsToWebsite = 0;
    await tester.pumpWidget(
      ImageCompressorApp(
        navigatorObservers: [LandingPageBackObserver(() => returnsToWebsite++)],
      ),
    );
    await tester.tap(find.text('Compress'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Image Utils'), findsOneWidget);
    expect(returnsToWebsite, 0);
  });

  testWidgets('Home screen opens the compressor', (tester) async {
    await tester.pumpWidget(const ImageCompressorApp());
    expect(find.text('Image Utils'), findsOneWidget);
    await tester.tap(find.text('Compress'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Choose images'), findsOneWidget);
    expect(find.byType(EmptyImageSelection), findsOneWidget);
    expect(find.text('0 images selected'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
    final smartChip = find.widgetWithText(ChoiceChip, 'Smart compression');
    expect(tester.widget<ChoiceChip>(smartChip).selected, isTrue);
    expect(find.byType(TextField), findsNothing);
    final compressButton = find.widgetWithText(FilledButton, 'Compress images');
    expect(tester.widget<FilledButton>(compressButton).onPressed, isNull);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Target size'));
    await tester.pumpAndSettle();
    expect(find.text('Maximum file size'), findsOneWidget);
    await tester.tap(smartChip);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('Target size results show decimal sizes, dimensions and status', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final directory = Directory.systemTemp.createTempSync('target_result_');
    final original = File('${directory.path}/copy.png');
    final png = img.encodePng(img.Image(width: 24, height: 16));
    original.writeAsBytesSync([...png, ...List.filled(3000 - png.length, 0)]);
    final noisy = img.Image(width: 320, height: 200);
    final random = Random(42);
    for (final pixel in noisy) {
      pixel.setRgb(
        random.nextInt(256),
        random.nextInt(256),
        random.nextInt(256),
      );
    }
    final source = File('${directory.path}/noisy.png')
      ..writeAsBytesSync(img.encodePng(noisy));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickMultiImage');
      return [original.path, source.path];
    });
    messenger.setMockMethodCallHandler(
      pathProvider,
      (_) async => directory.path,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(picker, null);
      messenger.setMockMethodCallHandler(pathProvider, null);
      directory.deleteSync(recursive: true);
    });

    Future<void> pumpUntilVisible(String label) async {
      final finder = find.text(label);
      for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(finder, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const ImageCompressorApp());
    await tester.tap(find.text('Compress'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Target size'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    final chooseImages = find.widgetWithText(FilledButton, 'Choose images');
    await tester.runAsync(() => tester.tap(chooseImages));
    await pumpUntilVisible('2 images selected');
    expect(find.byType(EmptyImageSelection), findsNothing);
    expect(chooseImages, findsOneWidget);
    final noisyRow = find.widgetWithText(SelectedImageRow, 'noisy.png');
    await tester.scrollUntilVisible(
      noisyRow,
      100,
      scrollable: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: noisyRow, matching: find.byTooltip('Remove image')),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 image selected'), findsOneWidget);
    expect(noisyRow, findsNothing);

    await tester.ensureVisible(chooseImages);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(chooseImages));
    await pumpUntilVisible('2 images selected');
    final compress = find.widgetWithText(FilledButton, 'Compress images');
    await tester.ensureVisible(compress);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(compress));
    await pumpUntilVisible('Compressed Images');

    expect(find.byType(ImageResultCard), findsNWidgets(2));
    expect(find.text('3.0 KB → 3.0 KB'), findsOneWidget);
    expect(find.text('PNG · 24 × 16'), findsOneWidget);
    expect(find.text('Already within limit'), findsOneWidget);
    expect(find.textContaining('320 × 200 → '), findsOneWidget);
    expect(
      find.text('Visible quality loss may occur at this size'),
      findsOneWidget,
    );
    for (final label in ['Save', 'Share']) {
      final buttons = tester.widgetList<ButtonStyleButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        ),
      );
      expect(buttons, hasLength(2));
      expect(
        buttons.map((button) => button.onPressed),
        everyElement(isNotNull),
      );
    }
  });

  testWidgets('Convert picker failure leaves the screen usable', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'picker_failure'),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const ImageCompressorApp());
    await tester.tap(find.text('Convert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose images'));
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to select images. Please try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Choose images'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
