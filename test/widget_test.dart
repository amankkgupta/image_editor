import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageeditor/src/app.dart';

void main() {
  testWidgets('Home screen opens the compressor', (tester) async {
    await tester.pumpWidget(const ImageCompressorApp());
    expect(find.text('Image Utils'), findsOneWidget);
    await tester.tap(find.text('Compress'));
    await tester.pumpAndSettle();
    expect(find.text('Select images'), findsOneWidget);
    expect(find.text('Choose images'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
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
