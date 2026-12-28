# Compressor

Open **Compress** from Home, select up to 20 images, then choose **Smart compression** (default) or **Target size**. The view model processes images sequentially and publishes results after the batch succeeds. Results show file sizes, dimensions, format, and savings. Users can save or share individual files or the batch.

## Smart compression

Each candidate uses the source format, with orientation corrected and EXIF removed. For JPEG, Smart prefers native encoding and uses Dart as a fallback. The JPEG search runs all three attempts when a reference preview is available.

| Attempt | JPEG quality | Dimensions |
| --- | --- | --- |
| 1 | 80 | Original |
| 2 | 65 if attempt 1 passes, otherwise 90 | Original |
| 3 | 80 if resizing. At original size, use 55 if both pass, 72 if only attempt 1 passes, 85 if only attempt 2 passes, or 95 if both fail. | Resize proportionally to a 1280 px longest edge only if the source exceeds 1280 px and the best eligible result so far saves less than 50%. Otherwise use original dimensions. |

For PNG and other formats without a quality search, Smart tries the original dimensions first and may resize to a 1280 px longest edge using the same savings threshold. Animated images are copied with all frames intact.

A candidate passes when it decodes at the expected dimensions and meets all three thresholds on matched previews capped at 512 px on the longest edge:

- Average luminance SSIM is at least 0.98.
- At least 95% of non-overlapping 8 × 8 blocks have luminance SSIM of at least 0.93.
- Mean absolute RGB error is at most 4 on the 0–255 scale.

The smallest passing candidate strictly smaller than the original wins. Ties keep the earlier candidate. If none qualify, the result is a copy of the original, including its format and metadata. The preview checks can miss detail loss visible at full-size zoom.

## Target size

The entered limit applies to each image independently. Target size uses decimal units (1 KB = 1,000 bytes and 1 MB = 1,000,000 bytes) and rounds fractional bytes down. The results use the same units.

A readable original at or below the limit is staged as a byte-identical copy, preserving the format, dimensions, and metadata. The result shows **Already within limit**. When Dart cannot read the original, the native codec provides a temporary JPEG to verify readability and obtain the dimensions.

Larger originals are encoded in their source format in the worker isolate. The search tries the original dimensions, then makes up to four proportional resize attempts. JPEG tries quality 35 for these probes. PNG uses lossless encoding at each size. Each resize starts from the decoded original and uses a scale of 0.9 × √(limit ÷ measured bytes), clamped to 0.10–0.80. Resizing stops at 1 × 1.

For JPEG, the search tries quality 65 at the first dimensions that fit. If it fits, the search tries 95 and probes 80 if 95 exceeds the limit. If 65 exceeds the limit, the search makes up to two binary search probes between 35 and 65. The highest tested quality that fits wins. If every regular candidate exceeds the limit, the search tries a 1 × 1 image in the source format, using quality 1 for JPEG. Animated files and formats without an encoder can only be copied when already within the limit.

The worker writes only the winning image. It checks the winner once against the same three quality thresholds as Smart compression, using matched previews with a longest edge of at most 512 px. An image below the thresholds shows **Visible quality loss may occur at this size** beside its dimensions and remains saveable and shareable. The service checks the staged file size before publishing a result. Unreadable or oversized outputs fail, and the workspace discards files from failed attempts.

## Code and checks

- [Screen](../lib/src/features/compressor/view/compressor_screen.dart) and [view model](../lib/src/features/compressor/view_model/compressor_view_model.dart) handle selection, batch progress, and results.
- [Compressor service](../lib/src/features/compressor/service/image_compressor_service.dart) handles encoding and [quality checks](../lib/src/features/compressor/service/compression_quality.dart) run in a worker isolate. `ImageWorkspace` owns temporary outputs and `PublicFileSaver` handles exports.
- Run `flutter test` and `flutter analyze` after compressor changes.
- On a physical Android device, compare both versions using the same 20-image batch of photos and text-heavy screenshots, in the same order and with the same Target size cap. Record batch elapsed time, peak process memory, output dimensions per image, and screenshot readability at full size.
