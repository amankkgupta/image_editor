import 'package:imageeditor/src/core/storage/processing_file.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:imageeditor/src/features/image_tools/model/output_format.dart';
import 'package:imageeditor/src/features/image_tools/service/image_input.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

export 'image_input.dart' show ConversionInputIssue;

typedef PreparedPdfPage = ({
  File source,
  String path,
  int width,
  int height,
  int length,
  int sourceLength,
});

const _maxFrames = 500;
// A4's long edge at approximately 300 dpi.
const _pdfPageEdge = 3508;

bool convertRaster(({String input, String output, OutputFormat format}) job) {
  final (image, _) = _decode(
    job.input,
    preserveFrames: job.format != OutputFormat.jpeg,
  );
  final Uint8List bytes;
  try {
    bytes = switch (job.format) {
      OutputFormat.jpeg => img.encodeJpg(image, quality: 94),
      OutputFormat.png => img.encodePng(image),
      OutputFormat.gif => _encodeGif(image),
      OutputFormat.pdf => throw ArgumentError('Expected an image format'),
    };
  } on img.ImageException {
    throw ConversionInputIssue.encodingFailed;
  }
  File(job.output).writeAsBytesSync(bytes);
  return bytes.isNotEmpty;
}

({int width, int height, int length, int sourceLength}) preparePdfImage(
  ({String input, String output}) job,
) {
  var (image, sourceLength) = _decode(job.input, forPdf: true);
  final edge = math.max(image.width, image.height);
  if (edge > _pdfPageEdge) {
    final ratio = _pdfPageEdge / edge;
    image = img.copyResize(
      image,
      width: math.max(1, (image.width * ratio).round()),
      height: math.max(1, (image.height * ratio).round()),
      interpolation: img.Interpolation.average,
    );
  }
  final Uint8List bytes;
  try {
    bytes = img.encodeJpg(image, quality: 95);
  } on img.ImageException {
    throw ConversionInputIssue.encodingFailed;
  }
  File(job.output).writeAsBytesSync(bytes);
  return (
    width: image.width,
    height: image.height,
    length: bytes.length,
    sourceLength: sourceLength,
  );
}

(img.Image, int) _decode(
  String path, {
  bool preserveFrames = false,
  bool forPdf = false,
}) {
  final (bytes, decoder, info) = readImageInput(path);
  final pixels = info.width * info.height;
  if (preserveFrames &&
      (info.numFrames > _maxFrames ||
          info.numFrames * pixels > maxConversionInputPixels)) {
    throw ConversionInputIssue.animationTooLarge;
  }

  final img.Image? decoded;
  if (forPdf && decoder is img.JpegDecoder) {
    final edge = math.max(info.width, info.height);
    var scale = 1;
    while (scale < 8 && edge / (scale * 2) >= _pdfPageEdge) {
      scale *= 2;
    }
    decoded = scale == 1
        ? decoder.decodeFrame(0)
        : img.JpegDecoder(scale: scale).decode(bytes, frame: 0);
  } else {
    decoded = preserveFrames && info.numFrames > 1
        ? decoder.decode(bytes)
        : decoder.decodeFrame(0);
  }
  if (decoded == null) throw ConversionInputIssue.unsupported;
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  final upright = orientation == 1 ? decoded : img.bakeOrientation(decoded);
  if (info is img.PngInfo && upright.hasAnimation) {
    upright.loopCount = info.repeat;
  }
  for (final frame in upright.frames) {
    frame
      ..exif = img.ExifData()
      ..textData = null;
  }
  return (upright, bytes.length);
}

Uint8List _encodeGif(img.Image image) {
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

Future<bool> writeImagePdf(
  ({List<PreparedPdfPage> pages, String output}) job,
) async {
  final document = pw.Document();
  for (final page in job.pages) {
    final image = pw.ImageProxy(
      PdfImage.jpegStream(
        document.document,
        width: page.width,
        height: page.height,
        length: page.length,
        write: (stream) {
          final source = File(page.path).openSync();
          try {
            final buffer = Uint8List(64 * 1024);
            var read = 0;
            while ((read = source.readIntoSync(buffer)) > 0) {
              stream.putBytes(Uint8List.sublistView(buffer, 0, read));
            }
          } finally {
            source.closeSync();
          }
        },
      ),
    );
    document.addPage(
      pw.Page(
        build: (_) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
      ),
    );
  }
  final output = File(job.output).openSync(mode: FileMode.write);
  try {
    final stream = _PdfFileStream(output);
    await document.write(stream);
    return stream.offset > 0;
  } finally {
    output.closeSync();
  }
}

class _PdfFileStream extends PdfStream {
  _PdfFileStream(this.file) : super(initialCapacity: 0);

  final RandomAccessFile file;
  int _length = 0;

  @override
  int get offset => _length;

  @override
  void putByte(int value) {
    file.writeByteSync(value);
    _length++;
  }

  @override
  void putBytes(List<int> bytes) {
    file.writeFromSync(bytes);
    _length += bytes.length;
  }

  @override
  void putStream(PdfStream stream) => putBytes(stream.output());
}
