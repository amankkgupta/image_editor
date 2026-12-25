# imageeditor

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Build the website

Run `./scripts/build_site.sh` from the repository root. Serve `build/site/` as
the static site root. The landing page is at `/` and the Flutter editor is at
`/app/`. Use `python3 -m http.server 8000 --directory build/site` to preview
both routes locally.
