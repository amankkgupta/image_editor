import 'package:imageeditor/src/features/compressor/service/compression_quality.dart';
import 'package:imageeditor/src/features/image_info/service/image_info_processing.dart';
import 'package:imageeditor/src/features/collage/model/collage_layout.dart';
import 'package:imageeditor/src/features/collage/service/collage_processing.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/service/raster_editing.dart';
import 'package:imageeditor/src/features/merge/model/merge_direction.dart';
import 'package:imageeditor/src/features/merge/service/merge_processing.dart';
import 'package:imageeditor/src/features/compressor/service/compression_processing.dart';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'package:imageeditor/src/core/storage/processing_file_web.dart'
    as memory;
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/service/conversion_processing.dart';
import 'package:web/web.dart' as web;

@JS('self')
external web.DedicatedWorkerGlobalScope get _scope;

void main() {
  _scope.onmessage = ((web.MessageEvent event) {
    _handle(event);
  }).toJS;
}

Future<void> _handle(web.MessageEvent event) async {
  final request = event.data.dartify() as List<Object?>;
  final files = <File>[];
  File input(Uint8List bytes, String name) {
    final file = File('job/input/${files.length}/$name');
    files.add(file);
    file.writeAsBytesSync(bytes);
    return file;
  }

  final output = File('job/output/result');
  try {
    final List<Object?> response;
    if (request[0] == 'pdf') {
      final pages = [
        for (final page in (request[1] as List).cast<List<Object?>>())
          (
            source: output,
            path: input(page[0] as Uint8List, 'page.jpg').path,
            width: page[1] as int,
            height: page[2] as int,
            length: (page[0] as Uint8List).length,
            sourceLength: 0,
          ),
      ];
      await writeImagePdf((pages: pages, output: output.path));
      response = [null, output.readAsBytesSync()];
    } else if (['merge', 'collage', 'collageThumbnails'].contains(request[0])) {
      final paths = [
        for (final file in (request[1] as List).cast<List<Object?>>())
          input(file[0] as Uint8List, file[1] as String).path,
      ];
      switch (request[0]) {
        case 'merge':
          final result = renderMerge((
            inputs: paths,
            output: output.path,
            direction: MergeDirection.values[request[2] as int],
          ));
          response = [
            null,
            output.readAsBytesSync(),
            result.sourceBytes,
            result.size.width,
            result.size.height,
            result.format.index,
          ];
        case 'collage':
          final result = renderCollage((
            paths: paths,
            output: output.path,
            style: (
              size: CollageSize.values[request[2] as int],
              layout: CollageLayout.values[request[3] as int],
            ),
          ));
          response = [
            null,
            output.readAsBytesSync(),
            result.sourceBytes,
            result.size.width,
            result.size.height,
            result.format.index,
          ];
        default:
          final thumbnails = renderCollageThumbnails(paths);
          response = [
            null,
            [
              for (final entry in thumbnails.entries)
                [entry.key.size.index, entry.key.layout.index, entry.value],
            ],
          ];
      }
    } else {
      final source = input(request[1] as Uint8List, request[2] as String);
      if (request[0] == 'info') {
        final details = readImageDetails(source.path);
        response = [
          null,
          details.format,
          details.dimensions.width,
          details.dimensions.height,
          details.bytes,
          [
            for (final field in details.exif.entries) [field.key, field.value],
          ],
        ];
      } else if (request[0] == 'inspectEdit') {
        final result = inspectEditSource(source.path);
        response = [
          null,
          result.size.width,
          result.size.height,
          result.multipleFrames,
          result.format.index,
        ];
      } else if (request[0] == 'edit') {
        final result = renderRasterEdit((
          input: source.path,
          output: output.path,
          edit: decodeRasterEdit((request[3] as List).cast<Object?>()),
          orientation: EditOrientation(
            quarterTurns: request[4] as int,
            flipHorizontal: request[5] as bool,
            flipVertical: request[6] as bool,
          ),
          circular: request[7] as bool,
          backgroundArgb: request[8] as int,
        ));
        response = [
          null,
          output.readAsBytesSync(),
          result.format.index,
          result.size.width,
          result.size.height,
          result.sourceBytes,
        ];
      } else if (request[0] == 'compressionPreview') {
        final preview = readCompressionPreview(source.path);
        response = preview == null
            ? [-1]
            : [null, encodeCompressionPreview(preview)];
      } else if (request[0] == 'compressionInfo') {
        final info = readCompressionInfo(source.path);
        response = info == null
            ? [-1]
            : [
                null,
                info.dimensions.$1,
                info.dimensions.$2,
                info.format?.index,
              ];
      } else if (request[0] == 'scoreCompression') {
        final result = evaluateCompression((
          candidatePath: source.path,
          reference: decodeCompressionPreview(
            (request[3] as List).cast<Object?>(),
          ),
        ));
        response = result == null
            ? [-1]
            : [
                null,
                result.dimensions.$1,
                result.dimensions.$2,
                result.quality.averageSsim,
                result.quality.passingBlockFraction,
                result.quality.meanRgbError,
                result.format?.index,
              ];
      } else if (request[0] == 'smartImage') {
        final encoded = encodeSmartImage((
          input: source.path,
          output: output.path,
          quality: request[3] as int,
          dimensions: request[4] == null
              ? null
              : (request[4] as int, request[5] as int),
        ));
        response = encoded ? [null, output.readAsBytesSync()] : [-1];
      } else if (request[0] == 'targetImage') {
        final result = encodeTargetImage((
          input: source.path,
          output: output.path,
          targetBytes: request[3] as int,
        ));
        response = result == null
            ? [-1]
            : [
                null,
                output.readAsBytesSync(),
                result.originalDimensions.$1,
                result.originalDimensions.$2,
                result.outputDimensions.$1,
                result.outputDimensions.$2,
                result.quality.averageSsim,
                result.quality.passingBlockFraction,
                result.quality.meanRgbError,
                result.format.index,
              ];
      } else if (request[0] == 'preparePdf') {
        final page = preparePdfImage((input: source.path, output: output.path));
        response = [null, output.readAsBytesSync(), page.width, page.height];
      } else {
        convertRaster((
          input: source.path,
          output: output.path,
          format: OutputFormat.values[request[3] as int],
        ));
        response = [null, output.readAsBytesSync()];
      }
    }
    _scope.postMessage(response.jsify());
  } on MergeInputIssue catch (error) {
    _scope.postMessage([error.issue.index, error.fileName].jsify());
  } on CollageInputIssue catch (error) {
    _scope.postMessage([error.issue.index, error.fileName].jsify());
  } on ConversionInputIssue catch (issue) {
    _scope.postMessage([issue.index].jsify());
  } catch (_) {
    _scope.postMessage([-1].jsify());
  } finally {
    memory.File(output.path).remove();
    for (final file in files) {
      memory.File(file.path).remove();
    }
  }
}
