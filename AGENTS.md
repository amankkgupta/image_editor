# Repository Guidelines

## Project Structure & Module Organization

ImageUtil (`imageeditor`) is a Flutter application for compressing, converting, cropping, resizing, and exporting images as PDFs.

- `lib/main.dart` starts the app. `lib/src/app.dart` defines the Material theme and routes.
- `lib/src/features/` organizes screens by feature, with `view/`, `model/`, `service/`, and `view_model/` directories where applicable. Compression state uses a `ChangeNotifier` view model.
- `lib/src/features/image_tools/` contains shared image processing services, models, and result widgets. Reuse `lib/src/core/storage/public_file_saver.dart` for public file exports.
- `lib/src/assets/icon.png` is the launcher icon source. Platform runners and resources live in `android/`, `ios/`, `macos/`, `linux/`, `windows/`, and `web/`.
- `test/` contains Flutter tests.

## Build, Test, and Development Commands

Use Flutter with Dart 3.11 or a compatible newer 3.x SDK. Run commands from the repository root.

- `flutter pub get` installs dependencies.
- `flutter devices` lists available devices; `flutter run -d <device_id>` launches the app.
- `dart format lib test` formats Dart source and tests.
- `flutter analyze` checks Dart code using `analysis_options.yaml` and `flutter_lints`.
- `flutter test` runs automated Flutter tests.
- `flutter build apk --debug` builds a debug Android APK.
- `flutter build appbundle` builds an Android release bundle with signing configured for distribution.

## Coding Style & Naming Conventions

Use two-space indentation, `snake_case.dart` filenames, `PascalCase` types, and `lowerCamelCase` members. Use `package:imageeditor/` imports and `const` widgets where practical. Keep image processing in services and presentation in widgets. Follow the existing Material 3 theme and feature organization.

## Testing Guidelines

Use `flutter_test` and `*_test.dart` filenames. Cover changed image operations, invalid inputs, and navigation with unit or widget tests. `test/widget_test.dart` is the existing smoke test. When testing compression, account for the home screen being the initial route. Check native picking, saving, and sharing on a device. No minimum coverage threshold is configured.

## Commit & Pull Request Guidelines

Use short, descriptive commit subjects, consistent with history (`fixed the pdf saving issue`). Keep changes focused. For pull requests, describe the change, link relevant issues, report validation results, and include screenshots for UI changes. Keep signing keys, `android/key.properties`, and build artifacts out of commits.
