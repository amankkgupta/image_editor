import 'dart:async';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/collage/view/collage_screen.dart';
import 'package:imageeditor/src/features/compressor/view/compressor_screen.dart';
import 'package:imageeditor/src/features/convert/view/convert_screen.dart';
import 'package:imageeditor/src/features/crop/view/crop_screen.dart';
import 'package:imageeditor/src/features/home/view/home_screen.dart';
import 'package:imageeditor/src/features/image_info/view/image_info_screen.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/merge/view/merge_screen.dart';
import 'package:imageeditor/src/features/round_corners/view/round_corners_screen.dart';
import 'package:imageeditor/src/features/resize/view/resize_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class AppRoutes {
  static const home = '/';
  static const compress = '/compress';
  static const convert = '/convert';
  static const imageToPdf = '/image-to-pdf';
  static const crop = '/crop';
  static const imageInfo = '/image-info';
  static const resize = '/resize';
  static const mergeImages = '/merge-images';
  static const collage = '/collage';
  static const roundCorners = '/round-corners';
  static const passportSize = '/passport-size';
}

class ImageCompressorApp extends StatelessWidget {
  const ImageCompressorApp({super.key, this.navigatorObservers = const []});

  static const appName = 'ImageUtils';

  final List<NavigatorObserver> navigatorObservers;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0E7490);
    const surface = Color(0xFFF6FBFC);
    const ink = Color(0xFF0F172A);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: appName,
      initialRoute: AppRoutes.home,
      navigatorObservers: navigatorObservers,
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case AppRoutes.home:
            return MaterialPageRoute<void>(
              builder: (_) => const HomeScreen(),
              settings: settings,
            );
          case AppRoutes.compress:
            return MaterialPageRoute<void>(
              builder: (_) => const CompressorScreen(),
              settings: settings,
            );
          case AppRoutes.convert:
            final initialFormat = settings.arguments is OutputFormat
                ? settings.arguments as OutputFormat
                : OutputFormat.png;
            return MaterialPageRoute<void>(
              builder: (_) => ConvertScreen(initialFormat: initialFormat),
              settings: settings,
            );
          case AppRoutes.imageToPdf:
            return MaterialPageRoute<void>(
              builder: (_) =>
                  const ConvertScreen(initialFormat: OutputFormat.pdf),
              settings: settings,
            );
          case AppRoutes.imageInfo:
            return MaterialPageRoute<void>(
              builder: (_) => const ImageInfoScreen(),
              settings: settings,
            );
          case AppRoutes.crop:
            return MaterialPageRoute<void>(
              builder: (_) => const CropScreen(),
              settings: settings,
            );
          case AppRoutes.resize:
            return MaterialPageRoute<void>(
              builder: (_) => const ResizeScreen(),
              settings: settings,
            );
          case AppRoutes.mergeImages:
            return MaterialPageRoute<void>(
              builder: (_) => const MergeScreen(),
              settings: settings,
            );
          case AppRoutes.collage:
            return MaterialPageRoute<void>(
              builder: (_) => const CollageScreen(),
              settings: settings,
            );
          case AppRoutes.roundCorners:
            return MaterialPageRoute<void>(
              builder: (_) => const RoundCornersScreen(),
              settings: settings,
            );
          case AppRoutes.passportSize:
            return MaterialPageRoute<void>(
              builder: (_) => const CropScreen.passport(),
              settings: settings,
            );
        }
        return null;
      },
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          primary: accent,
          surface: surface,
        ),
        scaffoldBackgroundColor: const Color(0xFFEAF5F7),
        textTheme: ThemeData.light().textTheme.apply(
              bodyColor: ink,
              displayColor: ink,
            ),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: Color(0xFFEAF5F7),
          surfaceTintColor: Colors.transparent,
          foregroundColor: ink,
          titleTextStyle: TextStyle(
            color: ink,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(
              color: accent,
              width: 1.5,
            ),
          ),
          labelStyle: const TextStyle(
            color: Color(0xFF475569),
            fontWeight: FontWeight.w600,
          ),
          hintStyle: const TextStyle(
            color: Color(0xFF94A3B8),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
      ),
    );
  }
}

class LandingPageBackObserver extends NavigatorObserver {
  LandingPageBackObserver(this._returnToLandingPage);

  final VoidCallback _returnToLandingPage;
  Route<dynamic>? _entryTool;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    if (previousTopRoute == null && !topRoute.isFirst) {
      _entryTool = topRoute;
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route != _entryTool) return;
    _entryTool = null;
    // Wait for Flutter to finish reporting the route change to the browser.
    scheduleMicrotask(_returnToLandingPage);
  }
}

enum AppMenuAction {
  privacyPolicy,
  moreApps,
}

class AppBarMenuButton extends StatelessWidget {
  const AppBarMenuButton({super.key});

  static final Uri _privacyPolicyUri = Uri.parse(
    'https://devhopperspolicy.blogspot.com/2026/03/privacy-policy-for-image-utils.html?m=1',
  );
  static final Uri _moreAppsUri = Uri.parse(
    'https://play.google.com/store/apps/dev?id=5368714668166621010',
  );

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<AppMenuAction>(
      onSelected: (value) => _handleSelection(context, value),
      itemBuilder: (context) => const [
        PopupMenuItem<AppMenuAction>(
          value: AppMenuAction.privacyPolicy,
          child: Text('Privacy Policy'),
        ),
        PopupMenuItem<AppMenuAction>(
          value: AppMenuAction.moreApps,
          child: Text('More Apps'),
        ),
      ],
    );
  }

  Future<void> _handleSelection(
    BuildContext context,
    AppMenuAction action,
  ) async {
    final uri = switch (action) {
      AppMenuAction.privacyPolicy => _privacyPolicyUri,
      AppMenuAction.moreApps => _moreAppsUri,
    };

    var launched = await launchUrl(
      uri,
      mode: LaunchMode.platformDefault,
    );

    if (!launched) {
      launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
    }

    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open the link.')),
      );
    }
  }
}
