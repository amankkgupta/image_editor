import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/image_tools/model/edit_geometry.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';

typedef RasterResult = ({RasterFormat format, PixelSize size, int sourceBytes});

/// Encoders used by tools that retain the source image format.
enum RasterFormat {
  jpeg(img.ImageFormat.jpg, 'JPEG', 'jpg'),
  png(img.ImageFormat.png, 'PNG', 'png'),
  gif(img.ImageFormat.gif, 'GIF', 'gif'),
  webp(img.ImageFormat.webp, 'WebP', 'webp'),
  bmp(img.ImageFormat.bmp, 'BMP', 'bmp'),
  tiff(img.ImageFormat.tiff, 'TIFF', 'tiff'),
  tga(img.ImageFormat.tga, 'TGA', 'tga'),
  ico(img.ImageFormat.ico, 'ICO', 'ico'),
  cur(img.ImageFormat.cur, 'CUR', 'cur'),
  pvr(img.ImageFormat.pvr, 'PVR', 'pvr'),
  farbfeld(img.ImageFormat.farbfeld, 'Farbfeld', 'ff');

  const RasterFormat(this.codec, this.label, this.extension);

  final img.ImageFormat codec;
  final String label;
  final String extension;

  static RasterFormat? forCodec(img.ImageFormat codec) {
    for (final format in values) {
      if (format.codec == codec) return format;
    }
    return null;
  }

  static RasterFormat fromDecoder(img.Decoder decoder) =>
      forCodec(decoder.format) ??
      (throw ConversionInputIssue.sourceFormatNotEncodable);

  String extensionFor(String name) {
    final suffix = name.split('.').last.toLowerCase();
    if (this == jpeg && suffix == 'jpeg') return suffix;
    if (this == tiff && suffix == 'tif') return suffix;
    return extension;
  }

  Uint8List encode(img.Image image, {int quality = 94, int pngLevel = 6}) {
    final bytes = switch (this) {
      jpeg => img.encodeJpg(image, quality: quality),
      png => img.encodePng(image, level: pngLevel),
      gif => encodeGifWithTransparency(image),
      _ => img.findEncoderForNamedImage('image.$extension')!.encode(image),
    };
    if (bytes.isEmpty) throw ConversionInputIssue.encodingFailed;
    return bytes;
  }
}

Uint8List encodeGifWithTransparency(img.Image image) {
  final encoder = img.GifEncoder(repeat: image.loopCount.clamp(0, 65535));
  for (final frame in image.frames) {
    encoder.addFrame(
      _gifFrame(frame),
      duration: image.hasAnimation ? frame.frameDuration ~/ 10 : null,
    );
  }
  return encoder.finish()!;
}

img.Image _gifFrame(img.Image frame) {
  if (!frame.hasAlpha || !frame.any((pixel) => pixel.aNormalized < 0.5)) {
    return frame;
  }
  final rgba = frame.convert(
    format: img.Format.uint8,
    numChannels: 4,
    noAnimation: true,
  );
  final quantizer = img.OctreeQuantizer(rgba, numberOfColors: 255);
  final indexed = img.ditherImage(rgba, quantizer: quantizer);
  final colors = quantizer.palette;
  final transparent = colors.numColors;
  final palette = img.PaletteUint8(transparent + 1, 4);
  for (var index = 0; index < transparent; index++) {
    palette.setRgba(
      index,
      colors.getRed(index),
      colors.getGreen(index),
      colors.getBlue(index),
      255,
    );
  }
  palette.setRgba(transparent, 0, 0, 0, 0);
  indexed.palette = palette;
  for (final pixel in rgba) {
    if (pixel.a < 128) indexed.setPixelIndex(pixel.x, pixel.y, transparent);
  }
  return indexed;
}
