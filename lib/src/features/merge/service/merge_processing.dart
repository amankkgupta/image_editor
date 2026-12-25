import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/image/image_dimensions.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';
import 'package:imageeditor/src/features/merge/model/merge_direction.dart';

class MergeInputIssue implements Exception {
  const MergeInputIssue(this.fileName, this.issue);

  final String fileName;
  final ConversionInputIssue issue;

  String get message => '$fileName\n${issue.message}';
}

({PixelSize size, int sourceBytes}) renderMerge(
  ({
    List<String> inputs,
    String output,
    MergeDirection direction,
    OutputFormat format,
  })
  job,
) {
  final vertical = job.direction == MergeDirection.vertical;
  final images = <img.Image>[];
  var width = 0;
  var height = 0;
  var sourceBytes = 0;

  for (final path in job.inputs) {
    final (image, length) = _readSource(path);
    width = vertical ? math.max(width, image.width) : width + image.width;
    height = vertical ? height + image.height : math.max(height, image.height);
    if (!isValidOutputSize(width, height)) {
      throw ConversionInputIssue.invalidDimensions;
    }
    images.add(image);
    sourceBytes += length;
  }

  final canvas = img.Image(width: width, height: height, numChannels: 3);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
  var offset = 0;
  for (final image in images) {
    final source =
        image.format != img.Format.uint8 ||
            image.hasPalette ||
            image.numChannels < 3
        ? image.convert(
            format: img.Format.uint8,
            numChannels: image.hasAlpha ? 4 : 3,
          )
        : image;
    img.compositeImage(
      canvas,
      source,
      dstX: vertical ? (width - source.width) ~/ 2 : offset,
      dstY: vertical ? offset : (height - source.height) ~/ 2,
      blend: source.hasAlpha ? img.BlendMode.alpha : img.BlendMode.direct,
    );
    offset += vertical ? source.height : source.width;
  }

  final bytes = switch (job.format) {
    OutputFormat.png => img.encodePng(canvas),
    OutputFormat.jpeg => img.encodeJpg(canvas, quality: 94),
    _ => throw ArgumentError.value(job.format, 'format'),
  };
  if (bytes.isEmpty) throw ConversionInputIssue.encodingFailed;
  File(job.output).writeAsBytesSync(bytes);
  return (size: (width: width, height: height), sourceBytes: sourceBytes);
}

(img.Image, int) _readSource(String path) {
  try {
    final (bytes, decoder, info) = readImageInput(path, forEditing: true);
    return (decodeFirstEditFrame(decoder, info), bytes.length);
  } on ConversionInputIssue catch (issue) {
    throw MergeInputIssue(File(path).uri.pathSegments.last, issue);
  } on img.ImageException {
    throw MergeInputIssue(
      File(path).uri.pathSegments.last,
      ConversionInputIssue.unsupported,
    );
  }
}
