import 'package:flutter/foundation.dart';
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';

import 'image_info_processing.dart';

export 'image_info_processing.dart' show ImageDetails;

Future<ImageDetails> inspectImage(
  String path, {
  ImageWorkspace? workspace,
}) async {
  if (!kIsWeb || workspace == null) return compute(readImageDetails, path);
  final file = File(path);
  final response = await workspace.worker.run([
    'info',
    file.readAsBytesSync(),
    file.uri.pathSegments.last,
  ]);
  if (response.first case final int issue) {
    throw issue < 0
        ? ConversionInputIssue.unreadable
        : ConversionInputIssue.values[issue];
  }
  return (
    format: response[1] as String,
    dimensions: (width: response[2] as int, height: response[3] as int),
    bytes: response[4] as int,
    exif: {
      for (final field in (response[5] as List).cast<List<Object?>>())
        field[0] as String: field[1] as String,
    },
  );
}
