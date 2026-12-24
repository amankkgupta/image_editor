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
  }) {
    calls++;
    return completer.future;
  }
}

class _BatchCompressor extends ImageCompressorService {
  final requests = <(String, CompressionMode, int?)>[];

  @override
  Future<CompressionResult?> compressImage({
    required File imageFile,
    required CompressionMode mode,
    int? targetBytes,
  }) async {
    requests.add((imageFile.path, mode, targetBytes));
    final size = await imageFile.length();
    return CompressionResult(
      savedFilePath: imageFile.path,
      originalSizeBytes: size,
      compressedSizeBytes: size,
      outputExtension: 'jpg',
      keptOriginal: true,
    );
  }
}

void main() {
  test('smart compression processes the selected batch in order', () async {
    final directory = await Directory.systemTemp.createTemp('imageutil_vm_');
    addTearDown(() => directory.delete(recursive: true));
    final files = [
      await File('${directory.path}/first.jpg').writeAsString('first'),
      await File('${directory.path}/second.jpg').writeAsString('second'),
    ];
    final service = _BatchCompressor();
    final vm = CompressorViewModel(
      picker: _Picker(
        () async => files.map((file) => XFile(file.path)).toList(),
      ),
      compressorService: service,
    );
    addTearDown(vm.dispose);

    await vm.pickImages();
    expect(await vm.compressImage(targetSize: ''), isTrue);
    expect(service.requests, [
      for (final file in files) (file.path, CompressionMode.smart, null),
    ]);
    expect(vm.items.map((item) => item.result?.keptOriginal), [true, true]);
  });

  test('target limits are exact decimal bytes per image', () async {
    final directory = await Directory.systemTemp.createTemp('imageutil_vm_');
    addTearDown(() => directory.delete(recursive: true));
    final paths = [
      for (final name in ['first', 'second'])
        (await File('${directory.path}/$name.jpg').writeAsString(name)).path,
    ];
    final service = _BatchCompressor();
    final vm = CompressorViewModel(
      picker: _Picker(() async => paths.map(XFile.new).toList()),
      compressorService: service,
    );
    addTearDown(vm.dispose);
    await vm.pickImages();
    vm.updateCompressionMode(CompressionMode.targetSize);

    for (final (unit, input, bytes) in [
      ('KB', '50', 50000),
      ('MB', '1', 1000000),
      ('KB', ' 1.0019 ', 1001),
      ('KB', '.0019', 1),
      ('MB', '0.0000019', 1),
      ('MB', '9007199254.740993', 9007199254740993),
      ('KB', '9223372036854775.807', 0x7FFFFFFFFFFFFFFF),
    ]) {
      vm.updateSizeUnit(unit);
      service.requests.clear();
      expect(await vm.compressImage(targetSize: input), isTrue, reason: input);
      expect(service.requests, [
        for (final path in paths) (path, CompressionMode.targetSize, bytes),
      ]);
    }

    service.requests.clear();
    for (final invalid in [
      '',
      '.',
      '0',
      '0.0009',
      '-1',
      '1.2.3',
      '1e3',
      'NaN',
      'Infinity',
      '9223372036854775.808',
    ]) {
      expect(
        await vm.compressImage(targetSize: invalid),
        isFalse,
        reason: invalid,
      );
      expect(vm.statusMessage, 'Enter a valid target size.');
    }
    expect(service.requests, isEmpty);
  });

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
        expect(vm.compressionMode, CompressionMode.smart);
        vm.updateCompressionMode(CompressionMode.targetSize);
        expect(await vm.compressImage(targetSize: 'invalid'), isFalse);
        expect(service.calls, 0);
        final operation = vm.compressImage(targetSize: '10');
        expect(vm.isBusy, isTrue);
        vm.removeImageAt(0);
        vm.updateCompressionMode(CompressionMode.smart);
        expect(vm.selectedCount, 1);
        expect(vm.compressionMode, CompressionMode.targetSize);
        expect(await vm.compressImage(targetSize: '10'), isFalse);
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
