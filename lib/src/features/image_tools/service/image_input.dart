import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum ConversionInputIssue implements Exception {
  unreadable('Unable to read this image.'),
  unsupported('Unsupported or damaged image.'),
  heic('HEIC/HEIF is unsupported. Try a JPG or PNG copy.'),
  tooLarge('Image exceeds the 64 MB or 50 megapixel limit.'),
  encodingFailed('Unable to encode this image in the selected format.'),
  editInputTooLarge('Image exceeds the 64 MB or 25 megapixel editing limit.'),
  invalidCrop('Adjust the crop so it fits inside the image.'),
  invalidDimensions('The result must fit within 10,000 px and 25 megapixels.'),
  animationTooLarge('Animation has too many frames or pixels.');

  const ConversionInputIssue(this.message);

  final String message;
}

const _maxFileBytes = 64 * 1024 * 1024;
const maxConversionInputPixels = 50000000;
const maxEditInputPixels = 25000000;

(Uint8List, img.Decoder, img.DecodeInfo) readImageInput(
  String path, {
  bool forEditing = false,
}) {
  final tooLarge = forEditing
      ? ConversionInputIssue.editInputTooLarge
      : ConversionInputIssue.tooLarge;
  final file = File(path);
  final Uint8List bytes;
  try {
    if (file.lengthSync() > _maxFileBytes) throw tooLarge;
    bytes = file.readAsBytesSync();
  } on FileSystemException {
    throw ConversionInputIssue.unreadable;
  }
  final decoder = img.findDecoderForData(bytes);
  if (decoder == null && _isHeic(file, bytes)) throw ConversionInputIssue.heic;
  final info = decoder?.startDecode(bytes);
  if (decoder == null || info == null || info.width <= 0 || info.height <= 0) {
    throw ConversionInputIssue.unsupported;
  }
  final maxPixels = forEditing ? maxEditInputPixels : maxConversionInputPixels;
  if (info.width * info.height > maxPixels) throw tooLarge;
  return (bytes, decoder, info);
}

bool _isHeic(File file, Uint8List bytes) {
  final name = file.uri.pathSegments.last.toLowerCase();
  if (name.endsWith('.heic') || name.endsWith('.heif')) return true;
  if (bytes.length < 12 || String.fromCharCodes(bytes, 4, 8) != 'ftyp') {
    return false;
  }
  return const {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'mif1',
    'msf1',
  }.contains(String.fromCharCodes(bytes, 8, 12));
}
