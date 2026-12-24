import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';

typedef ImageDetails = ({
  String format,
  PixelSize dimensions,
  int bytes,
  Map<String, String> exif,
});

Future<ImageDetails> inspectImage(String path) => compute(_inspectImage, path);

ImageDetails _inspectImage(String path) {
  final (bytes, decoder, info) = readImageInput(path);
  final exif = switch (decoder) {
    img.JpegDecoder() => img.decodeJpgExif(bytes),
    img.PngDecoder() => (info as img.PngInfo).exif,
    img.TiffDecoder(:final exif) => exif,
    img.WebPDecoder() => _webpExif(info as img.WebPInfo),
    _ => null,
  };
  final orientation = exif?.imageIfd.orientation ?? 1;
  final dimensions = orientation >= 5 && orientation <= 8
      ? (width: info.height, height: info.width)
      : (width: info.width, height: info.height);
  return (
    format: decoder.format == img.ImageFormat.jpg
        ? 'JPEG'
        : decoder.format.name.toUpperCase(),
    dimensions: dimensions,
    bytes: bytes.length,
    exif: exif == null ? const {} : _exifFields(exif),
  );
}

img.ExifData? _webpExif(img.WebPInfo info) {
  if (info.exif.isEmpty) return null;
  final raw = info.exif.startsWith('Exif\x00\x00')
      ? info.exif.substring(6)
      : info.exif;
  try {
    return img.ExifData.fromInputBuffer(img.InputBuffer(raw.codeUnits));
  } on Exception {
    return null;
  } on RangeError {
    return null;
  }
}

Map<String, String> _exifFields(img.ExifData exif) {
  final image = exif.imageIfd;
  final photo = exif.exifIfd;
  final gps = exif.gpsIfd;
  final latitude = _coordinate(gps[0x02], gps[0x01], 'N', 'S', 90);
  final longitude = _coordinate(gps[0x04], gps[0x03], 'E', 'W', 180);
  final values = {
    'Camera make': image['Make']?.toString(),
    'Camera model': image['Model']?.toString(),
    'Capture date': photo['DateTimeOriginal']?.toString(),
    'Exposure time': _withUnit(photo['ExposureTime'], ' s'),
    'Aperture': _number(photo['FNumber'], prefix: 'f/'),
    'ISO': (photo[0x8827] ?? photo[0x8833])?.toString(),
    'Focal length': _number(photo['FocalLength'], suffix: ' mm'),
    'GPS coordinates': latitude != null && longitude != null
        ? '$latitude, $longitude'
        : null,
  };
  return {
    for (final entry in values.entries)
      if (entry.value case final String value when value.trim().isNotEmpty)
        entry.key: value.trim(),
  };
}

String? _withUnit(img.IfdValue? value, String unit) =>
    value == null ? null : '$value$unit';

String? _number(img.IfdValue? value, {String prefix = '', String suffix = ''}) {
  if (value is! img.IfdValueRational || value.length == 0) return null;
  final number = value.toDouble();
  if (!number.isFinite || number <= 0) return null;
  final display = double.parse(number.toStringAsFixed(2));
  return '$prefix${display.toString().replaceFirst(RegExp(r'\.0$'), '')}$suffix';
}

String? _coordinate(
  img.IfdValue? value,
  img.IfdValue? direction,
  String positive,
  String negative,
  int limit,
) {
  final ref = direction?.toString().trim().toUpperCase();
  if (value is! img.IfdValueRational ||
      value.length != 3 ||
      (ref != positive && ref != negative)) {
    return null;
  }
  final degrees = value.toDouble(0);
  final minutes = value.toDouble(1);
  final seconds = value.toDouble(2);
  final coordinate = degrees + minutes / 60 + seconds / 3600;
  if (!coordinate.isFinite || coordinate < 0 || coordinate > limit) return null;
  return '${coordinate.toStringAsFixed(6)}° $ref';
}
