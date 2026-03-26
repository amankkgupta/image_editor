import 'package:flutter/material.dart';
import 'package:imageeditor/src/features/compressor/view/compressor_screen.dart';
import 'package:imageeditor/src/features/convert/view/convert_screen.dart';
import 'package:imageeditor/src/features/crop/view/crop_screen.dart';
import 'package:imageeditor/src/features/home/view/home_screen.dart';
import 'package:imageeditor/src/features/passport_size/view/passport_size_screen.dart';
import 'package:imageeditor/src/features/round_corners/view/round_corners_screen.dart';
import 'package:imageeditor/src/features/resize/view/resize_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class AppRoutes {
  static const home = '/';
  static const compress = '/compress';
  static const convert = '/convert';
  static const crop = '/crop';
  static const resize = '/resize';
  static const roundCorners = '/round-corners';
  static const passportSize = '/passport-size';
}

class ImageCompressorApp extends StatelessWidget {
  const ImageCompressorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0E7490);
    const surface = Color(0xFFF6FBFC);
    const ink = Color(0xFF0F172A);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Image Utils',
      initialRoute: AppRoutes.home,
      routes: {
        AppRoutes.home: (_) => const HomeScreen(),
        AppRoutes.compress: (_) => const CompressorScreen(),
        AppRoutes.convert: (_) => const ConvertScreen(),
        AppRoutes.crop: (_) => const CropScreen(),
        AppRoutes.resize: (_) => const ResizeScreen(),
        AppRoutes.roundCorners: (_) => const RoundCornersScreen(),
        AppRoutes.passportSize: (_) => const PassportSizeScreen(),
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
