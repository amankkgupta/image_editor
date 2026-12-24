# ImageUtil — Project Review

The project has seven image tools, batch processing, feature-based organization, and native file-saving support. Prioritize output accuracy, reliability, and performance before expanding the feature set.

## Critical improvements

| Rank | Improvement | Current issue and proposed solution | Impact | Effort |
| --- | --- | --- | --- | --- |
| 1 | Fix file saving | Failed gallery saves can incorrectly report success. Use the plugin's typed `isSuccess` response and handle fallback storage correctly. | Critical | Low |
| 2 | Improve target-size compression | An output can exceed the requested size and report success. Adapt quality and resolution and verify the output size. | Critical | Medium |
| 3 | Prevent crashes and stuck loading states | Add consistent exception handling, lifecycle checks, and state management for asynchronous operations. | Critical | Medium |
| 4 | Fix resolution and quality compression | Explicitly control and verify output dimensions. | High | Medium |
| 5 | Improve memory management | Use file-backed results and smaller thumbnails to avoid retaining full-size images throughout batches. | High | Medium |
| 6 | Move image processing off the UI thread | Run CPU-intensive Dart image operations in isolates. | High | Medium |

## Architecture and code quality

| Rank | Improvement | Recommended approach | Impact |
| --- | --- | --- | --- |
| 7 | Centralized file management | Share temporary file, export, unique filename, and cleanup logic. | High |
| 8 | Automated testing | Cover compression accuracy, dimensions, cropping, navigation, and file-saving failures. | High |
| 9 | Consistent state management | Extend the existing `ChangeNotifier` view model pattern to other tools. | High |
| 10 | Shared UI components | Reuse image selection, progress, results, and save/share actions. | Medium |
| 11 | Simplify large files | Extract specialized widgets and controllers from the crop and compressor screens. | Medium |
| 12 | Continuous integration | Automatically run formatting checks, static analysis, tests, and Android debug builds. | Medium |

Retain the existing feature-based architecture and improve it incrementally.

## New feature priorities

| Feature | Priority | Effort |
| --- | --- | --- |
| Aspect ratio lock and proportional resizing | High | Low |
| Batch progress, cancellation, and individual retry | High | Medium |
| WebP conversion and HEIC input support | High | Medium |
| Before-and-after comparison with zoom | High | Medium |
| Custom output filenames | High | Low |
| PDF reordering, page sizes, and margins | High | Medium |
| Rotation and flipping | Medium | Low |
| Actual passport photo dimensions and printable layouts | Medium | Medium |
| EXIF metadata viewer and removal | Medium | Medium |
| Dark mode | Medium | Low |
| Background removal | Low | High |
| Image editing history | Low | Medium |

## Initial verification findings

- Static analysis reported 12 informational deprecation notices from the installed Flutter SDK.
- The only Flutter widget test failed because its expectations predate the current home screen and compressor workflow.
- Native device performance and plugin integration require device testing.

## Development roadmap

| Phase | Focus |
| --- | --- |
| P0 | File saving, compression accuracy, and asynchronous operation reliability |
| P1 | Processing speed, memory usage, and storage management |
| P2 | Architecture improvements and automated test coverage |
| P3 | High-priority features and user experience improvements |

Start with the compression engine and file-saving system. These changes benefit the core tools and user trust.

## P0 implementation status — 2026-12-23

| Improvement | Status |
| --- | --- |
| Reliable file saving | Implemented shared export handling, typed gallery success checks, actual fallback paths, and per-file save results. PDFs bypass gallery export. |
| Target-size compression | Implemented adaptive JPEG quality search and proportional resolution reduction. A result must fit the requested byte budget, otherwise the operation reports failure. |
| Resolution and quality compression | Implemented exact requested dimensions, preserved display dimensions in quality mode, and clarified maximum-quality mode. Explicit resize requests are limited to 10,000 pixels per dimension and 25 megapixels. |
| Async reliability | Implemented operation guards, lifecycle checks, recovery after picker/processing/save/share exceptions, and failure feedback across the tools. |
| Regression testing | Updated the navigation smoke test and added compression, export, and asynchronous-state regression tests. |

JPEG compression and resizing within the compressor now run in a worker isolate. Performance and storage improvements for the remaining image tools are tracked in P1.

### P0 verification

- `flutter test --no-pub --reporter expanded` passed all 15 tests.
- `dart analyze lib test` reported no errors or warnings and 12 informational Flutter Material import deprecations.
- Native gallery/export and unsupported-format decoding still require Android/iOS device verification. No Android device was connected during this review.

## P1 implementation status — 2026-12-23

| Improvement | Status |
| --- | --- |
| File-backed results | Completed. Compression and other image result models retain file paths and size metadata. Native compression writes directly to a file, and Dart worker isolates read input paths and write encoded output paths. |
| Low-memory previews | Completed. File previews decode to display-sized pixel bounds with a 2,048-pixel maximum per axis and preserve the source aspect ratio. Full-resolution files remain available for exports. |
| Background processing | Completed. Conversion, resizing, cropping, rounded corners, PDF generation, and image dimension inspection run in worker isolates. Static image operations decode only the first frame while animated PNG/GIF conversion preserves animation. JPEG metadata supplies oriented image dimensions without full pixel decoding. |
| Compression efficiency | Completed. Target-size compression reuses its JPEG encoder and skips high-quality encoding at resolutions that exceed the byte budget even at lower quality. |
| Temporary file management | Completed. Each editing session uses a uniquely named, locked directory in the platform cache. Superseded and incomplete outputs are removed, and sessions close after active processing or sharing finishes. Startup reclaims unlocked abandoned sessions older than seven days. Original files, explicit exports, and pre-existing application-document files are preserved. |
| Android file export | Completed. Downloads copies run on a background method-channel task queue. MediaStore publication failures are reported. |

PDF generation still assembles the document in memory inside its worker using the existing PDF dependency. Peak-memory and throughput measurements on physical Android and iOS devices remain pending.

### P1 verification

- `flutter test --no-pub --reporter expanded` passed all 26 tests, including P0 regression coverage, output dimensions and formats, animated conversion, PDF page count, preview decode bounds, and cache ownership and lifecycle.
- `dart analyze lib test` reported no errors or warnings and 13 informational Material import deprecation notices, including one in the new widget test.
- The updated Android `MainActivity.kt` compiled successfully using the installed Kotlin 2.3.20 compiler, Flutter embedding, and Android SDK. The full APK build was blocked by an automatic permission review timeout and has not been verified.
