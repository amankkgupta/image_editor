import 'dart:async';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/navigation/landing_page_back.dart'
    if (dart.library.js_interop) 'package:imageeditor/src/core/navigation/landing_page_back_web.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(ImageWorkspace.cleanAbandoned());
  final landingPageBack = createLandingPageBackObserver();
  runApp(ImageCompressorApp(navigatorObservers: [?landingPageBack]));
}
