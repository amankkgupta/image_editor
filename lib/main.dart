import 'dart:async';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(ImageWorkspace.cleanAbandoned());
  runApp(const ImageCompressorApp());
}
