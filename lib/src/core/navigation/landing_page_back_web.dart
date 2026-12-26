import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:imageeditor/src/app.dart';
import 'package:web/web.dart' as web;

NavigatorObserver? createLandingPageBackObserver() {
  final referrer = Uri.tryParse(web.document.referrer);
  final appBase = Uri.base.resolve(web.document.baseURI);
  if (referrer == null ||
      !(referrer.isScheme('http') || referrer.isScheme('https')) ||
      referrer.origin != appBase.origin ||
      referrer.path == appBase.path.replaceFirst(RegExp(r'/$'), '') ||
      referrer.path.startsWith(appBase.path)) {
    return null;
  }

  return LandingPageBackObserver(() => unawaited(SystemNavigator.pop()));
}
