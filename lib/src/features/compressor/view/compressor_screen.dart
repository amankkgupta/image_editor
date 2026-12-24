import 'dart:io';

import 'package:flutter/material.dart';
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/compressor/model/batch_compression_item.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/view_model/compressor_view_model.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_selection_widgets.dart';

class CompressorScreen extends StatefulWidget {
  const CompressorScreen({super.key});

  @override
  State<CompressorScreen> createState() => _CompressorScreenState();
}

class _CompressorScreenState extends State<CompressorScreen> {
  final _viewModel = CompressorViewModel();
  final _sizeController = TextEditingController();

  @override
  void dispose() {
    _sizeController.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _compress() async {
    FocusScope.of(context).unfocus();
    final success = await _viewModel.compressImage(
      targetSize: _sizeController.text,
    );
    if (!mounted || !success || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ResultStep(viewModel: _viewModel),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final viewModel = _viewModel;
        final items = viewModel.items;
        final busy = viewModel.isBusy;
        final targetMode =
            viewModel.compressionMode == CompressionMode.targetSize;
        final status = viewModel.statusMessage;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Compress'),
            actions: const [AppBarMenuButton()],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 20, bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FilledButton.icon(
                                    onPressed: busy
                                        ? null
                                        : viewModel.pickImages,
                                    icon: const Icon(
                                      Icons.add_photo_alternate_outlined,
                                    ),
                                    label: const Text('Choose images'),
                                  ),
                                  const SizedBox(height: 16),
                                  _CompressionSettings(
                                    viewModel: viewModel,
                                    sizeController: _sizeController,
                                    targetMode: targetMode,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    items.length == 1
                                        ? '1 image selected'
                                        : '${items.length} images selected',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0F766E),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton(
                                      onPressed: items.isEmpty || busy
                                          ? null
                                          : _compress,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        child: Text(
                                          viewModel.isCompressing
                                              ? 'Compressing…'
                                              : 'Compress images',
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (status != null) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                status,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                          if (viewModel.isCompressing) ...[
                            const SizedBox(height: 8),
                            const LinearProgressIndicator(),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (items.isEmpty)
                    const SliverPadding(
                      padding: EdgeInsets.only(bottom: 20),
                      sliver: SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyImageSelection(),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 20),
                      sliver: SliverList.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final size = viewModel.formatBytes(
                            item.originalSizeBytes,
                          );
                          return SelectedImageRow(
                            file: item.originalFile,
                            subtitle: 'Original size: $size',
                            onRemove: busy
                                ? null
                                : () => viewModel.removeImageAt(index),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CompressionSettings extends StatelessWidget {
  const _CompressionSettings({
    required this.viewModel,
    required this.sizeController,
    required this.targetMode,
  });

  final CompressorViewModel viewModel;
  final TextEditingController sizeController;
  final bool targetMode;

  @override
  Widget build(BuildContext context) {
    final busy = viewModel.isBusy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Smart compression'),
              selected: !targetMode,
              onSelected: busy
                  ? null
                  : (_) =>
                        viewModel.updateCompressionMode(CompressionMode.smart),
            ),
            ChoiceChip(
              label: const Text('Target size'),
              selected: targetMode,
              onSelected: busy
                  ? null
                  : (_) => viewModel.updateCompressionMode(
                      CompressionMode.targetSize,
                    ),
            ),
          ],
        ),
        if (targetMode) ...[
          const SizedBox(height: 12),
          TextField(
            controller: sizeController,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Maximum file size',
              hintText: '200',
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'KB', label: Text('KB')),
              ButtonSegment(value: 'MB', label: Text('MB')),
            ],
            selected: {viewModel.sizeUnit},
            onSelectionChanged: busy
                ? null
                : (units) => viewModel.updateSizeUnit(units.single),
          ),
        ],
      ],
    );
  }
}

class _ResultStep extends StatelessWidget {
  const _ResultStep({required this.viewModel});

  final CompressorViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: viewModel,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Compressed Images'),
            actions: const [AppBarMenuButton()],
          ),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: viewModel.isBusy
                            ? null
                            : viewModel.saveAllCompressedCopies,
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: const Text('Save all'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: viewModel.isBusy
                            ? null
                            : viewModel.shareAllCompressedImages,
                        icon: const Icon(Icons.share_outlined, size: 18),
                        label: const Text('Share all'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (viewModel.statusMessage != null) ...[
                    Text(
                      viewModel.statusMessage!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Expanded(
                    child: ListView.separated(
                      itemCount: viewModel.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final item = viewModel.items[index];
                        return _CompressedImageRow(
                          item: item,
                          formatBytes: viewModel.formatBytes,
                          targetMode:
                              viewModel.compressionMode ==
                              CompressionMode.targetSize,
                          onShare: viewModel.isBusy
                              ? null
                              : () => viewModel.shareCompressedImage(index),
                          onSave: viewModel.isBusy
                              ? null
                              : () => viewModel.saveCompressedCopy(index),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CompressedImageRow extends StatelessWidget {
  const _CompressedImageRow({
    required this.item,
    required this.formatBytes,
    required this.targetMode,
    required this.onShare,
    required this.onSave,
  });

  final BatchCompressionItem item;
  final String Function(int bytes) formatBytes;
  final bool targetMode;
  final VoidCallback? onShare;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final result = item.result!;
    final savings =
        100 * (1 - result.compressedSizeBytes / result.originalSizeBytes);
    final original = result.originalDimensions;
    final dimensions = result.outputDimensions;
    final resized =
        original != null && dimensions != null && original != dimensions;

    return ImageResultCard(
      file: File(result.savedFilePath),
      fileName: item.originalFile.path.split('/').last,
      details: [
        Text(
          '${formatBytes(result.originalSizeBytes)} → '
          '${formatBytes(result.compressedSizeBytes)}',
        ),
        Text(
          [
            result.outputExtension.toUpperCase(),
            if (dimensions != null && !resized)
              '${dimensions.$1} × ${dimensions.$2}',
          ].join(' · '),
        ),
        if (resized)
          Text(
            '${original.$1} × ${original.$2} → '
            '${dimensions.$1} × ${dimensions.$2}',
          ),
        if (result.targetSizeQuality?.passes == false)
          const Text('Visible quality loss may occur at this size'),
        if (result.keptOriginal)
          Text(
            targetMode
                ? 'Already within limit'
                : 'Already optimized · original kept',
          )
        else if (savings > 0)
          Text('${savings.toStringAsFixed(1)}% smaller')
        else if (savings < 0)
          Text('${(-savings).toStringAsFixed(1)}% larger'),
      ],
      savedCopyPath: item.savedCopyPath,
      onSave: onSave,
      onShare: onShare,
    );
  }
}
