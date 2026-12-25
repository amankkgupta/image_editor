import 'package:flutter/widgets.dart';
import 'processing_file_web.dart';

ImageProvider filePreview(File file) => MemoryImage(file.readAsBytesSync());
