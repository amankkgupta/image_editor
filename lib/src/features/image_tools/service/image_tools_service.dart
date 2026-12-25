import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Rect, Size;

import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/public_file_saver.dart';
import 'package:imageeditor/src/features/image_tools/model/crop_preset.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/conversion_processing.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_editing.dart';
import 'package:imageeditor/src/features/merge/model/merge_direction.dart';
import 'package:imageeditor/src/features/merge/service/merge_processing.dart';

export 'conversion_processing.dart' show ConversionInputIssue, PreparedPdfPage;
export 'raster_editing.dart' show EditSource;
export 'package:imageeditor/src/features/merge/service/merge_processing.dart'
    show MergeInputIssue;

class ImageToolsService {
  ImageToolsService({ImageWorkspace? workspace})
    : workspace = workspace ?? ImageWorkspace();

  final ImageWorkspace workspace;
  final _resizeNames = <String>{};

  Future<ProcessedImageItem> mergeImages({
    required List<File> imageFiles,
    required MergeDirection direction,
    required OutputFormat format,
  }) async {
    final sources = List<File>.unmodifiable(imageFiles);
    RangeError.checkValueInInterval(
      sources.length,
      minMergeImages,
      maxMergeImages,
      'imageFiles.length',
    );
    if (format != OutputFormat.png && format != OutputFormat.jpeg) {
      throw ArgumentError.value(format, 'format');
    }

    final output = await workspace.allocate('merged', format.extension);
    var succeeded = false;
    try {
      final result = kIsWeb
          ? await _mergeBrowser(sources, output, direction, format)
          : await compute(renderMerge, (
              inputs: [for (final file in sources) file.path],
              output: output.path,
              direction: direction,
              format: format,
            ));
      final item = ProcessedImageItem(
        originalFile: sources.first,
        sourceFiles: sources,
        originalSizeBytes: result.sourceBytes,
        processedFilePath: output.path,
        processedSizeBytes: await output.length(),
        outputFormat: format == OutputFormat.jpeg ? 'JPEG' : 'PNG',
        fileName: output.uri.pathSegments.last,
        dimensions: result.size,
      );
      succeeded = true;
      return item;
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }

  Future<({PixelSize size, int sourceBytes})> _mergeBrowser(
    List<File> sources,
    File output,
    MergeDirection direction,
    OutputFormat format,
  ) async {
    final response = await workspace.worker.run([
      'merge',
      [
        for (final file in sources)
          [file.readAsBytesSync(), file.uri.pathSegments.last],
      ],
      direction.index,
      format.index,
    ]);
    if (response.first case final int index) {
      final issue = index < 0
          ? ConversionInputIssue.encodingFailed
          : ConversionInputIssue.values[index];
      if (response.length > 1) {
        throw MergeInputIssue(response[1] as String, issue);
      }
      throw issue;
    }
    output.writeAsBytesSync(response[1] as Uint8List);
    return (
      size: (width: response[3] as int, height: response[4] as int),
      sourceBytes: response[2] as int,
    );
  }

  Future<ProcessedImageItem?> convertImage({
    required File imageFile,
    required OutputFormat format,
  }) async {
    try {
      return format == OutputFormat.pdf
          ? await convertImagesToPdf(imageFiles: [imageFile])
          : await convertRasterImage(imageFile: imageFile, format: format);
    } on ConversionInputIssue {
      return null;
    }
  }

  Future<ProcessedImageItem?> convertRasterImage({
    required File imageFile,
    required OutputFormat format,
  }) {
    return _process(
      [imageFile],
      prefix: _conversionPrefix([imageFile]),
      extension: format.extension,
      label: format.label,
      run: (output) async {
        if (kIsWeb) {
          final response = await _runBrowserConversion([
            'convert',
            imageFile.readAsBytesSync(),
            imageFile.uri.pathSegments.last,
            format.index,
          ]);
          File(output).writeAsBytesSync(response[1] as Uint8List);
          return true;
        }
        return compute(convertRaster, (
          input: imageFile.path,
          output: output,
          format: format,
        ));
      },
    );
  }

  Future<ProcessedImageItem?> convertImagesToPdf({
    required List<File> imageFiles,
  }) async {
    final pages = <PreparedPdfPage>[];
    try {
      for (final file in imageFiles.toList()) {
        pages.add(await preparePdfPage(file));
      }
      return await assemblePdf(pages);
    } finally {
      for (final page in pages) {
        await workspace.discard(page.path);
      }
    }
  }

  Future<PreparedPdfPage> preparePdfPage(File source) async {
    final output = await workspace.allocate('pdf_page', 'jpg');
    try {
      if (kIsWeb) {
        final bytes = source.readAsBytesSync();
        final response = await _runBrowserConversion([
          'preparePdf',
          bytes,
          source.uri.pathSegments.last,
        ]);
        final encoded = response[1] as Uint8List;
        output.writeAsBytesSync(encoded);
        return (
          source: source,
          path: output.path,
          width: response[2] as int,
          height: response[3] as int,
          length: encoded.length,
          sourceLength: bytes.length,
        );
      }
      final info = await compute(preparePdfImage, (
        input: source.path,
        output: output.path,
      ));
      return (
        source: source,
        path: output.path,
        width: info.width,
        height: info.height,
        length: info.length,
        sourceLength: info.sourceLength,
      );
    } catch (_) {
      await workspace.discard(output.path);
      rethrow;
    }
  }

  Future<ProcessedImageItem?> assemblePdf(List<PreparedPdfPage> pages) async {
    if (pages.isEmpty) return null;
    final sources = pages.map((page) => page.source).toList();
    return _process(
      sources,
      prefix: _conversionPrefix(sources),
      extension: 'pdf',
      label: OutputFormat.pdf.label,
      sourceSize: pages.fold<int>(0, (sum, page) => sum + page.sourceLength),
      run: (output) async {
        if (kIsWeb) {
          final response = await _runBrowserConversion([
            'pdf',
            [
              for (final page in pages)
                [File(page.path).readAsBytesSync(), page.width, page.height],
            ],
          ]);
          File(output).writeAsBytesSync(response[1] as Uint8List);
          return true;
        }
        return compute(writeImagePdf, (pages: pages, output: output));
      },
    );
  }

  Future<List<Object?>> _runBrowserConversion(List<Object?> request) async {
    final response = await workspace.worker.run(request);
    if (response.first case final int issue) {
      throw issue < 0
          ? ConversionInputIssue.encodingFailed
          : ConversionInputIssue.values[issue];
    }
    return response;
  }

  Future<EditSource> inspectForEditing(File imageFile) async {
    if (!kIsWeb) return compute(inspectEditSource, imageFile.path);
    final response = await _runBrowserConversion([
      'inspectEdit',
      imageFile.readAsBytesSync(),
      imageFile.uri.pathSegments.last,
    ]);
    return (
      size: Size(
        (response[1] as num).toDouble(),
        (response[2] as num).toDouble(),
      ),
      multipleFrames: response[3] as bool,
    );
  }

  Future<ProcessedImageItem?> resizeImage({
    required File imageFile,
    required int? width,
    required int? height,
    ResizeMode mode = ResizeMode.stretch,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
    String? originalName,
  }) async {
    if (!validResizeInput(width, height, mode)) return null;
    return _processEdit(
      imageFile,
      ResizeEdit(width, height, mode),
      originalName: originalName,
      jpeg: jpeg,
      background: background,
    );
  }

  Future<ProcessedImageItem?> cropImage({
    required File imageFile,
    required CropPreset preset,
  }) => _processEdit(
    imageFile,
    CropEdit(aspectRatio: preset.aspectRatio),
    circular: preset.isCircular,
  );

  Future<Size?> getImageDimensions(File imageFile) async {
    try {
      return (await inspectForEditing(imageFile)).size;
    } on ConversionInputIssue {
      return null;
    }
  }

  Future<File?> stagePickedImage(File pickedFile) async {
    try {
      return await workspace.stage(pickedFile, 'edit_pick');
    } on FileSystemException {
      return null;
    }
  }

  Future<ProcessedImageItem?> cropImageFitToAspectRatio({
    required File imageFile,
    required double aspectRatio,
    required Color backgroundColor,
    bool circular = false,
    bool jpeg = false,
    String? originalName,
    EditOrientation orientation = const EditOrientation(),
  }) async {
    if (!aspectRatio.isFinite ||
        aspectRatio < 1 / maxOutputEdge ||
        aspectRatio > maxOutputEdge ||
        (circular && aspectRatio != 1)) {
      return null;
    }
    return _processEdit(
      imageFile,
      PadEdit(aspectRatio, backgroundColor.toARGB32()),
      originalName: originalName,
      orientation: orientation,
      circular: circular,
      jpeg: jpeg,
      background: backgroundColor,
    );
  }

  Future<ProcessedImageItem?> cropImageByBounds({
    required File imageFile,
    required int x,
    required int y,
    required int width,
    required int height,
    bool circular = false,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
    String? originalName,
    EditOrientation orientation = const EditOrientation(),
  }) async {
    if (!isValidOutputSize(width, height) ||
        x < 0 ||
        y < 0 ||
        (circular && width != height)) {
      return null;
    }
    return _processEdit(
      imageFile,
      CropEdit(bounds: (x: x, y: y, width: width, height: height)),
      originalName: originalName,
      orientation: orientation,
      circular: circular,
      jpeg: jpeg,
      background: background,
    );
  }

  Future<ProcessedImageItem> generatePassportPhoto({
    required File imageFile,
    required Rect crop,
    String? originalName,
  }) => _processEdit(
    imageFile,
    PassportPhotoEdit(crop),
    originalName: originalName,
    jpeg: true,
  );

  Future<ProcessedImageItem?> roundCornersImage({
    required File imageFile,
    double? radiusFraction,
    double? radiusPercent,
    String? originalName,
  }) async {
    // The older radiusPercent argument used a scale of 0 to 2.
    final fraction = radiusFraction ?? (radiusPercent ?? double.nan) / 4;
    if (!fraction.isFinite) return null;
    return _processEdit(
      imageFile,
      RoundedCornersEdit(fraction),
      originalName: originalName,
    );
  }

  Future<RasterResult> _renderEditBrowser(
    File source,
    File output,
    RasterEdit edit,
    EditOrientation orientation, {
    required bool circular,
    required bool jpeg,
    required int backgroundArgb,
  }) async {
    final response = await _runBrowserConversion([
      'edit',
      source.readAsBytesSync(),
      source.uri.pathSegments.last,
      encodeRasterEdit(edit),
      orientation.quarterTurns,
      orientation.flipHorizontal,
      orientation.flipVertical,
      circular,
      jpeg,
      backgroundArgb,
    ]);
    output.writeAsBytesSync(response[1] as Uint8List);
    return (
      format: OutputFormat.values[response[2] as int],
      size: (width: response[3] as int, height: response[4] as int),
      sourceBytes: response[5] as int,
    );
  }

  Future<ProcessedImageItem> _processEdit(
    File source,
    RasterEdit edit, {
    EditOrientation orientation = const EditOrientation(),
    String? originalName,
    bool circular = false,
    bool jpeg = false,
    Color background = const Color(0xFFFFFFFF),
  }) async {
    final pending = await workspace.allocate('edit', 'tmp');
    File? output;
    String? fileName;
    var succeeded = false;
    try {
      final result = kIsWeb
          ? await _renderEditBrowser(
              source,
              pending,
              edit,
              orientation,
              circular: circular,
              jpeg: jpeg,
              backgroundArgb: background.toARGB32(),
            )
          : await compute(renderRasterEdit, (
              input: source.path,
              output: pending.path,
              edit: edit,
              orientation: orientation,
              circular: circular,
              jpeg: jpeg,
              backgroundArgb: background.toARGB32(),
            ));
      final resize = edit is ResizeEdit;
      final stem = _editFileStem(originalName ?? source.uri.pathSegments.last);
      final suffix = switch (edit) {
        ResizeEdit() => '${result.size.width}x${result.size.height}',
        PassportPhotoEdit() => 'passport',
        RoundedCornersEdit() => 'rounded',
        CropEdit() || PadEdit() => 'cropped',
      };
      final extension = result.format.extension;
      fileName = resize
          ? _reserveResizeName('${stem}_$suffix', extension)
          : '${stem}_$suffix.$extension';
      output = await workspace.allocateNamed(fileName);
      await pending.rename(output.path);
      final size = await output.length();
      final item = ProcessedImageItem(
        originalFile: source,
        sourceFiles: [source],
        originalSizeBytes: result.sourceBytes,
        processedFilePath: output.path,
        processedSizeBytes: size,
        outputFormat: result.format == OutputFormat.jpeg ? 'JPEG' : 'PNG',
        fileName: fileName,
        dimensions: result.size,
      );
      succeeded = true;
      return item;
    } finally {
      await workspace.discard(pending.path);
      if (!succeeded) {
        if (edit is ResizeEdit && fileName != null) {
          _resizeNames.remove(fileName.toLowerCase());
        }
        await workspace.discard(output?.path);
      }
    }
  }

  String _reserveResizeName(String stem, String extension) {
    var name = '$stem.$extension';
    for (var suffix = 2; !_resizeNames.add(name.toLowerCase()); suffix++) {
      name = '${stem}_$suffix.$extension';
    }
    return name;
  }

  Future<String> saveProcessedCopy(
    String sourcePath, {
    String? fileName,
    bool preserveExisting = false,
  }) {
    return PublicFileSaver.saveCopy(
      sourceFile: File(sourcePath),
      preserveExisting: preserveExisting,
      fileName:
          fileName ??
          ImageWorkspace.uniqueName(
            'saved',
            ImageWorkspace.extensionOf(sourcePath),
          ),
    );
  }

  /// Workers write their encoded output directly into the workspace. Only paths
  /// and sizes are returned to the UI isolate, even for multi-image batches.
  Future<ProcessedImageItem?> _process(
    List<File> sources, {
    required String prefix,
    required String extension,
    required String label,
    required Future<bool> Function(String output) run,
    int? sourceSize,
  }) async {
    final output = await workspace.allocate(prefix, extension);
    var succeeded = false;
    try {
      if (!await run(output.path)) return null;
      final processedSize = await output.length();
      if (processedSize == 0) return null;
      var originalSize = sourceSize ?? 0;
      if (sourceSize == null) {
        for (final source in sources) {
          originalSize += await source.length();
        }
      }
      final result = ProcessedImageItem(
        originalFile: sources.first,
        sourceFiles: List.unmodifiable(sources),
        originalSizeBytes: originalSize,
        processedFilePath: output.path,
        processedSizeBytes: processedSize,
        outputFormat: label,
      );
      succeeded = true;
      return result;
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
  }
}

String _conversionPrefix(List<File> sources) {
  if (sources.length > 1) return '${sources.length}_images';
  final name = sources.single.uri.pathSegments.last;
  final dot = name.lastIndexOf('.');
  final stem = (dot > 0 ? name.substring(0, dot) : name)
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
  return stem.isEmpty
      ? 'converted'
      : stem.substring(0, math.min(64, stem.length));
}

String _editFileStem(String name) {
  final leaf = name.split(RegExp(r'[/\\]')).last;
  final dot = leaf.lastIndexOf('.');
  final stem = (dot > 0 ? leaf.substring(0, dot) : leaf)
      .replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_')
      .trim();
  return stem.isEmpty ? 'image' : String.fromCharCodes(stem.runes.take(48));
}
