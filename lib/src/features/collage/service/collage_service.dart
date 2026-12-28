import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/collage/model/collage_layout.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_format.dart';

import 'collage_processing.dart';
export 'collage_processing.dart' show CollageStyle, CollageInputIssue;

class CollageService {
  const CollageService({required this.workspace});

  final ImageWorkspace workspace;

  Future<Map<CollageStyle, Uint8List>> buildThumbnails(
    List<File> photos,
  ) async {
    final paths = _inputPaths(photos);
    if (kIsWeb) {
      final response = await _runBrowser('collageThumbnails', photos);
      return {
        for (final entry in (response[1] as List).cast<List<Object?>>())
          (
            size: CollageSize.values[entry[0] as int],
            layout: CollageLayout.values[entry[1] as int],
          ): entry[2] as Uint8List,
      };
    }
    return compute(renderCollageThumbnails, paths);
  }

  Future<ProcessedImageItem> createCollage(
    List<File> photos,
    CollageStyle style,
  ) async {
    final sources = List<File>.unmodifiable(photos);
    final paths = _inputPaths(sources);
    final pending = await workspace.allocate('collage', 'tmp');
    File? output;
    var succeeded = false;
    try {
      final result = kIsWeb
          ? await _renderBrowser(sources, style, pending)
          : await compute(renderCollage, (
              paths: paths,
              style: style,
              output: pending.path,
            ));
      output = await workspace.allocate(
        'collage',
        result.format.extensionFor(sources.first.uri.pathSegments.last),
      );
      await pending.rename(output.path);
      final item = ProcessedImageItem(
        originalFile: sources.first,
        sourceFiles: sources,
        originalSizeBytes: result.sourceBytes,
        processedFilePath: output.path,
        processedSizeBytes: await output.length(),
        outputFormat: result.format.label,
        fileName: output.uri.pathSegments.last,
        dimensions: result.size,
      );
      succeeded = true;
      return item;
    } finally {
      await workspace.discard(pending.path);
      if (!succeeded) await workspace.discard(output?.path);
    }
  }

  Future<List<Object?>> _runBrowser(
    String job,
    List<File> photos, [
    CollageStyle? style,
  ]) async {
    final response = await workspace.worker.run([
      job,
      [
        for (final file in photos)
          [file.readAsBytesSync(), file.uri.pathSegments.last],
      ],
      style?.size.index,
      style?.layout.index,
    ]);
    if (response.first case final int issue) {
      final problem = issue < 0
          ? ConversionInputIssue.encodingFailed
          : ConversionInputIssue.values[issue];
      if (response.length > 1) {
        throw CollageInputIssue(response[1] as String, problem);
      }
      throw problem;
    }
    return response;
  }

  Future<RasterResult> _renderBrowser(
    List<File> photos,
    CollageStyle style,
    File output,
  ) async {
    final response = await _runBrowser('collage', photos, style);
    final bytes = response[1] as Uint8List;
    output.writeAsBytesSync(bytes);
    return (
      sourceBytes: response[2] as int,
      format: RasterFormat.values[response[5] as int],
      size: (width: response[3] as int, height: response[4] as int),
    );
  }

  static List<String> _inputPaths(List<File> photos) {
    RangeError.checkValueInInterval(
      photos.length,
      minCollagePhotos,
      maxCollagePhotos,
      'photos.length',
    );
    return [for (final photo in photos) photo.path];
  }
}
