import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/model/compression_result.dart';
import 'package:imageeditor/src/features/compressor/service/image_compressor_service.dart';
import 'package:imageeditor/src/features/compressor/view_model/compressor_view_model.dart';

class _Picker extends ImagePicker {
  _Picker(this.pick);
  final Future<List<XFile>> Function() pick;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) => pick();
}

class _Compressor extends ImageCompressorService {
  final completer = Completer<CompressionResult?>();
  int calls = 0;
  @override
  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
    int? targetWidth,
    int? targetHeight,
    int? quality,
  }) {
    calls++;
    return completer.future;
  }
}

void main() {
  test('picker failure resets busy state', () async {
    final vm = CompressorViewModel(
      picker: _Picker(() async => throw StateError('Picker unavailable')),
    );
    await vm.pickImages();
    expect(vm.isBusy, isFalse);
    expect(vm.statusMessage, contains('Unable to select'));
    vm.dispose();
  });

  test('picker completion after disposal does not notify listeners', () async {
    final pending = Completer<List<XFile>>();
    final vm = CompressorViewModel(picker: _Picker(() => pending.future));
    final picking = vm.pickImages();
    vm.dispose();
    pending.complete([XFile('/unused-after-disposal.jpg')]);
    await picking;
  });

  test(
    'compression locks selection and recovers from a failed target',
    () async {
      final directory = await Directory.systemTemp.createTemp('imageutil_vm_');
      try {
        final file = await File(
          '${directory.path}/source.jpg',
        ).writeAsString('test');
        final service = _Compressor();
        final vm = CompressorViewModel(
          picker: _Picker(() async => [XFile(file.path)]),
          compressorService: service,
        );
        await vm.pickImages();
        final operation = vm.compressImage(
          targetSize: '10',
          width: '',
          height: '',
        );
        expect(vm.isBusy, isTrue);
        vm.removeImageAt(0);
        vm.updateCompressionMode(CompressionMode.auto);
        expect(vm.selectedCount, 1);
        expect(vm.compressionMode, CompressionMode.targetSize);
        expect(
          await vm.compressImage(targetSize: '10', width: '', height: ''),
          isFalse,
        );
        expect(service.calls, 1);
        service.completer.complete(null);
        expect(await operation, isFalse);
        expect(vm.isBusy, isFalse);
        expect(vm.statusMessage, contains('Could not meet the target'));
        vm.dispose();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
