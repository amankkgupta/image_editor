import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/core/storage/image_workspace.dart';
import 'package:imageeditor/src/features/collage/model/collage_layout.dart';
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/model/processed_image_item.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';

typedef CollageStyle = ({CollageSize size, CollageLayout layout});

class CollageInputIssue implements Exception {
  const CollageInputIssue(this.fileName, this.issue);

  final String fileName;
  final ConversionInputIssue issue;

  String get message => '$fileName\n${issue.message}';
}

class CollageService {
  const CollageService({required this.workspace});

  final ImageWorkspace workspace;

  Future<Map<CollageStyle, Uint8List>> buildThumbnails(List<File> photos) {
    return compute(_buildThumbnails, _inputPaths(photos));
  }

  Future<ProcessedImageItem> createCollage(
    List<File> photos,
    CollageStyle style,
  ) async {
    final sources = List<File>.unmodifiable(photos);
    final paths = _inputPaths(sources);
    final output = await workspace.allocate('collage', 'jpg');
    var succeeded = false;
    try {
      final result = await compute(_writeCollage, (
        paths: paths,
        style: style,
        output: output.path,
      ));
      final item = ProcessedImageItem(
        originalFile: sources.first,
        sourceFiles: sources,
        originalSizeBytes: result.sourceBytes,
        processedFilePath: output.path,
        processedSizeBytes: result.outputBytes,
        outputFormat: 'JPEG',
        fileName: output.uri.pathSegments.last,
        dimensions: result.dimensions,
      );
      succeeded = true;
      return item;
    } finally {
      if (!succeeded) await workspace.discard(output.path);
    }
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

Map<CollageStyle, Uint8List> _buildThumbnails(List<String> paths) {
  final canvases = {
    for (final size in CollageSize.values)
      for (final layout in CollageLayout.values)
        (size: size, layout: layout): _CollageCanvas(
          (size: size, layout: layout),
          paths.length,
          scale: 1,
        ),
  };
  _fillCanvases(paths, canvases.values, thumbnails: true);
  return canvases.map((style, canvas) => MapEntry(style, canvas.encode(82)));
}

({int sourceBytes, int outputBytes, PixelSize dimensions}) _writeCollage(
  ({List<String> paths, CollageStyle style, String output}) job,
) {
  final canvas = _CollageCanvas(
    job.style,
    job.paths.length,
    scale: collageExportScale,
  );
  final sourceBytes = _fillCanvases(job.paths, [canvas]);
  final bytes = canvas.encode(92);
  File(job.output).writeAsBytesSync(bytes);
  return (
    sourceBytes: sourceBytes,
    outputBytes: bytes.length,
    dimensions: (width: canvas.image.width, height: canvas.image.height),
  );
}

int _fillCanvases(
  List<String> paths,
  Iterable<_CollageCanvas> canvases, {
  bool thumbnails = false,
}) {
  var totalBytes = 0;
  for (final (index, path) in paths.indexed) {
    final (photo, bytes) = _readPhoto(path);
    totalBytes += bytes;
    final source = thumbnails ? _thumbnailSource(photo) : photo;
    for (final canvas in canvases) {
      canvas.paint(source, index);
    }
  }
  return totalBytes;
}

img.Image _thumbnailSource(img.Image photo) {
  final longestEdge = math.max(photo.width, photo.height);
  const maxEdge = CollageSize.width * collageExportScale;
  if (longestEdge <= maxEdge) return photo;
  return img.copyResize(
    photo,
    width: math.max(1, photo.width * maxEdge ~/ longestEdge),
    height: math.max(1, photo.height * maxEdge ~/ longestEdge),
    interpolation: img.Interpolation.average,
  );
}

(img.Image, int) _readPhoto(String path) {
  try {
    final (bytes, decoder, info) = readImageInput(path, forEditing: true);
    return (decodeFirstEditFrame(decoder, info), bytes.length);
  } on ConversionInputIssue catch (issue) {
    throw CollageInputIssue(File(path).uri.pathSegments.last, issue);
  } on img.ImageException {
    throw CollageInputIssue(
      File(path).uri.pathSegments.last,
      ConversionInputIssue.unsupported,
    );
  }
}

class _CollageCanvas {
  _CollageCanvas(CollageStyle style, int count, {required this.scale})
    : tiles = style.layout.tiles(style.size, count),
      image = img.Image(
        width: CollageSize.width * scale,
        height: style.size.height * scale,
      ) {
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
  }

  final int scale;
  final List<PixelCrop> tiles;
  final img.Image image;

  void paint(img.Image photo, int index) {
    final tile = tiles[index];
    final cropWidth = math.min(
      photo.width,
      math.max(1, (photo.height * tile.width / tile.height).round()),
    );
    final cropHeight = math.min(
      photo.height,
      math.max(1, (photo.width * tile.height / tile.width).round()),
    );
    final cropped = cropWidth == photo.width && cropHeight == photo.height
        ? photo
        : img.copyCrop(
            photo,
            x: (photo.width - cropWidth) ~/ 2,
            y: (photo.height - cropHeight) ~/ 2,
            width: cropWidth,
            height: cropHeight,
          );
    final resized = img.copyResize(
      cropped,
      width: tile.width * scale,
      height: tile.height * scale,
      interpolation: img.Interpolation.average,
    );
    final source =
        resized.format != img.Format.uint8 ||
            resized.hasPalette ||
            resized.numChannels < 3
        ? resized.convert(
            format: img.Format.uint8,
            numChannels: resized.hasAlpha ? 4 : 3,
          )
        : resized;
    img.compositeImage(
      image,
      source,
      dstX: tile.x * scale,
      dstY: tile.y * scale,
      blend: source.hasAlpha ? img.BlendMode.alpha : img.BlendMode.direct,
    );
  }

  Uint8List encode(int quality) => img.encodeJpg(image, quality: quality);
}
