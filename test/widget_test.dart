// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:imageeditor/src/app.dart';

void main() {
  testWidgets('Compressor screen loads', (WidgetTester tester) async {
    await tester.pumpWidget(const ImageCompressorApp());

    expect(find.text('Image Compressor'), findsOneWidget);
    expect(find.text('Choose image from device'), findsOneWidget);
    expect(find.text('Compression settings'), findsOneWidget);
    expect(find.text('Auto resize'), findsOneWidget);
    expect(find.text('Compress image'), findsOneWidget);
  });
}
