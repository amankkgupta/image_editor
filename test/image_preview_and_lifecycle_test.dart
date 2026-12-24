import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_action_state.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';

class _Owner extends StatefulWidget {
  const _Owner({super.key, required this.session});
  final ImageWorkspace session;

  @override
  State<_Owner> createState() => _OwnerState();
}

class _OwnerState extends State<_Owner> with ToolActionState<_Owner> {
  @override
  ImageWorkspace createWorkspace() => widget.session;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  testWidgets('thumbnail uses a bounded aspect-preserving decode', (
    tester,
  ) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('imageutil_preview_'),
    );
    final file = await tester.runAsync(
      () => File(
        '${directory!.path}/preview.png',
      ).writeAsBytes(img.encodePng(img.Image(width: 640, height: 320))),
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: ImageFilePreview(file!, width: 72, height: 72)),
          ),
        ),
      );
      final widget = tester.widget<Image>(find.byType(Image));
      final provider = widget.image as ResizeImage;
      expect(provider.policy, ResizeImagePolicy.fit);
      expect(provider.width, lessThan(640));
      expect(provider.height, lessThan(320));
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(() => directory!.delete(recursive: true));
    }
  });

  testWidgets(
    'route disposal keeps workspace files until its running action finishes',
    (tester) async {
      final directory = await tester.runAsync(
        () => Directory.systemTemp.createTemp('imageutil_lifecycle_'),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory!.path);
      final workspace = ImageWorkspace();
      final release = Completer<void>.sync();
      try {
        final file = await tester.runAsync(() async {
          final file = await workspace.allocate('result', 'jpg');
          return file.writeAsString('result');
        });
        final key = GlobalKey<_OwnerState>();
        await tester.pumpWidget(_Owner(key: key, session: workspace));
        late Future<void> action;
        await tester.runAsync(() async {
          action = key.currentState!.runToolAction(
            () => release.future,
            failureMessage: 'failed',
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        expect(file!.existsSync(), isTrue);
        await tester.runAsync(() async {
          release.complete();
          await action.timeout(const Duration(seconds: 5));
        });
        expect(file.existsSync(), isFalse);
      } finally {
        if (!release.isCompleted) release.complete();
        await tester.runAsync(() async {
          await workspace.close();
          await directory!.delete(recursive: true);
        });
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
}
