import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:imageeditor/src/features/image_tools/view/tool_result_widgets.dart'
    show ImageFilePreview;
import 'package:imageeditor/src/app.dart';
import 'package:imageeditor/src/features/compressor/model/batch_compression_item.dart';
import 'package:imageeditor/src/features/compressor/model/compression_mode.dart';
import 'package:imageeditor/src/features/compressor/view_model/compressor_view_model.dart';

class CompressorScreen extends StatefulWidget {
  const CompressorScreen({super.key});

  @override
  State<CompressorScreen> createState() => _CompressorScreenState();
}

class _CompressorScreenState extends State<CompressorScreen> {
  late final CompressorViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = CompressorViewModel();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) {
        return _PickImageStep(viewModel: _viewModel);
      },
    );
  }
}

class _PickImageStep extends StatelessWidget {
  const _PickImageStep({required this.viewModel});

  final CompressorViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Compress'),
        actions: const [AppBarMenuButton()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Select images',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Choose the images you want to compress.',
                          style: TextStyle(
                            color: Color(0xFF475569),
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: viewModel.isBusy
                              ? null
                              : viewModel.pickImages,
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: const Text('Choose images'),
                        ),
                        if (viewModel.statusMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(viewModel.statusMessage!),
                        ],
                        const SizedBox(height: 18),
                        if (viewModel.hasSelection) ...[
                          Text(
                            '${viewModel.selectedCount} image(s) selected',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Expanded(
                          child: viewModel.items.isEmpty
                              ? const _EmptySelectionState()
                              : ListView.separated(
                                  itemCount: viewModel.items.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 12),
                                  itemBuilder: (context, index) {
                                    final item = viewModel.items[index];
                                    return _SelectedImageRow(
                                      item: item,
                                      sizeLabel: viewModel.formatBytes(
                                        item.originalSizeBytes,
                                      ),
                                      onRemove: () =>
                                          viewModel.removeImageAt(index),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: viewModel.hasSelection && !viewModel.isBusy
                      ? () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  _TargetSizeStep(viewModel: viewModel),
                            ),
                          );
                        }
                      : null,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('Next'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetSizeStep extends StatefulWidget {
  const _TargetSizeStep({required this.viewModel});

  final CompressorViewModel viewModel;

  @override
  State<_TargetSizeStep> createState() => _TargetSizeStepState();
}

class _TargetSizeStepState extends State<_TargetSizeStep> {
  final _sizeController = TextEditingController();
  final _widthController = TextEditingController();
  final _heightController = TextEditingController();

  @override
  void dispose() {
    _sizeController.dispose();
    _widthController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.viewModel,
      builder: (context, _) {
        final viewModel = widget.viewModel;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Compression Options'),
            actions: const [AppBarMenuButton()],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Choose compression mode',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 16),
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 2.4,
                            children: [
                              _ModeOptionCard(
                                label: 'Target size',
                                isSelected:
                                    viewModel.compressionMode ==
                                    CompressionMode.targetSize,
                                onTap: viewModel.isBusy
                                    ? null
                                    : () => viewModel.updateCompressionMode(
                                        CompressionMode.targetSize,
                                      ),
                              ),
                              _ModeOptionCard(
                                label: 'Maximum quality',
                                isSelected:
                                    viewModel.compressionMode ==
                                    CompressionMode.auto,
                                onTap: viewModel.isBusy
                                    ? null
                                    : () => viewModel.updateCompressionMode(
                                        CompressionMode.auto,
                                      ),
                              ),
                              _ModeOptionCard(
                                label: 'Resolution',
                                isSelected:
                                    viewModel.compressionMode ==
                                    CompressionMode.resolution,
                                onTap: viewModel.isBusy
                                    ? null
                                    : () => viewModel.updateCompressionMode(
                                        CompressionMode.resolution,
                                      ),
                              ),
                              _ModeOptionCard(
                                label: 'Quality',
                                isSelected:
                                    viewModel.compressionMode ==
                                    CompressionMode.quality,
                                onTap: viewModel.isBusy
                                    ? null
                                    : () => viewModel.updateCompressionMode(
                                        CompressionMode.quality,
                                      ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          if (viewModel.compressionMode == CompressionMode.auto)
                            const Text(
                              'Preserve dimensions and use the highest available encoder quality.',
                              style: TextStyle(
                                height: 1.5,
                                color: Color(0xFF475569),
                              ),
                            ),
                          if (viewModel.compressionMode ==
                              CompressionMode.targetSize)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  controller: _sizeController,
                                  enabled: !viewModel.isBusy,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.]'),
                                    ),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Target size',
                                    hintText: '200',
                                    prefixIcon: Icon(Icons.straighten),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment<String>(
                                      value: 'KB',
                                      label: Text('KB'),
                                    ),
                                    ButtonSegment<String>(
                                      value: 'MB',
                                      label: Text('MB'),
                                    ),
                                  ],
                                  selected: {viewModel.sizeUnit},
                                  onSelectionChanged: viewModel.isBusy
                                      ? null
                                      : (selection) {
                                          viewModel.updateSizeUnit(
                                            selection.first,
                                          );
                                        },
                                ),
                              ],
                            ),
                          if (viewModel.compressionMode ==
                              CompressionMode.resolution)
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _widthController,
                                    enabled: !viewModel.isBusy,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Width',
                                      hintText: '1080',
                                      prefixIcon: Icon(Icons.width_normal),
                                      suffixText: 'px',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _heightController,
                                    enabled: !viewModel.isBusy,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Height',
                                      hintText: '1920',
                                      prefixIcon: Icon(Icons.height),
                                      suffixText: 'px',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (viewModel.compressionMode ==
                              CompressionMode.resolution)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Uses the exact width and height. The aspect ratio may change.',
                              ),
                            ),
                          if (viewModel.compressionMode ==
                              CompressionMode.quality)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _QualityPresetControl(
                                  selectedValue: viewModel.qualityPreset,
                                  onSelected: viewModel.isBusy
                                      ? null
                                      : viewModel.updateQualityPreset,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'Quality: ${viewModel.quality.round()}%',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      overlayShape:
                                          SliderComponentShape.noOverlay,
                                    ),
                                    child: Slider(
                                      value: viewModel.quality,
                                      min: 10,
                                      max: 100,
                                      divisions: 18,
                                      label: viewModel.quality
                                          .round()
                                          .toString(),
                                      padding: EdgeInsets.zero,
                                      onChanged: viewModel.isBusy
                                          ? null
                                          : viewModel.updateQuality,
                                    ),
                                  ),
                                ),
                                const Text(
                                  'Higher values keep more detail but reduce the compression effect.',
                                  style: TextStyle(
                                    height: 1.5,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: viewModel.isBusy
                                  ? null
                                  : () async {
                                      final success = await viewModel
                                          .compressImage(
                                            targetSize: _sizeController.text,
                                            width: _widthController.text,
                                            height: _heightController.text,
                                          );
                                      if (!context.mounted || !success) {
                                        return;
                                      }

                                      Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              _ResultStep(viewModel: viewModel),
                                        ),
                                      );
                                    },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Text(
                                  viewModel.isCompressing
                                      ? 'Compressing...'
                                      : 'Compress',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            '${viewModel.selectedCount} image(s) selected',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          if (viewModel.statusMessage != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              viewModel.statusMessage!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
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

class _EmptySelectionState extends StatelessWidget {
  const _EmptySelectionState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      child: const Column(
        children: [
          Icon(Icons.collections_outlined, size: 48, color: Color(0xFF0F766E)),
          SizedBox(height: 12),
          Text(
            'Your selected images will appear here',
            style: TextStyle(
              color: Color(0xFF155E75),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedImageRow extends StatelessWidget {
  const _SelectedImageRow({
    required this.item,
    required this.sizeLabel,
    required this.onRemove,
  });

  final BatchCompressionItem item;
  final String sizeLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ImageFilePreview(
                  item.originalFile,
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.originalFile.path.split('/').last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Original size: $sizeLabel',
                        style: const TextStyle(color: Color(0xFF475569)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              onPressed: onRemove,
              tooltip: 'Remove image',
              icon: const Icon(Icons.close),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFE2E8F0),
                foregroundColor: const Color(0xFF0F172A),
                minimumSize: const Size(36, 36),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompressedImageRow extends StatelessWidget {
  const _CompressedImageRow({
    required this.item,
    required this.formatBytes,
    required this.onShare,
    required this.onSave,
  });

  final BatchCompressionItem item;
  final String Function(int bytes) formatBytes;
  final VoidCallback? onShare;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: ImageFilePreview(
                  item.compressedFilePath == null
                      ? item.originalFile
                      : File(item.compressedFilePath!),
                  width: 88,
                  height: 88,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.originalFile.path.split('/').last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Original: ${formatBytes(item.originalSizeBytes)}'),
                    if (item.compressedSizeBytes != null)
                      Text(
                        'Compressed: ${formatBytes(item.compressedSizeBytes!)}',
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onSave,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Save'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
          if (item.savedCopyPath != null) ...[
            const SizedBox(height: 8),
            Text(
              'Saved to: ${item.savedCopyPath!}',
              style: TextStyle(
                color: Color(0xFF0F766E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeOptionCard extends StatelessWidget {
  const _ModeOptionCard({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = isSelected
        ? const Color(0xFF0E7490)
        : const Color(0xFFCBD5E1);
    final backgroundColor = isSelected
        ? const Color(0xFFE6FFFB)
        : const Color(0xFFF8FAFC);

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: isSelected
                  ? const Color(0xFF0F766E)
                  : const Color(0xFF0F172A),
            ),
          ),
        ),
      ),
    );
  }
}

class _QualityPresetControl extends StatelessWidget {
  const _QualityPresetControl({
    required this.selectedValue,
    required this.onSelected,
  });

  final String selectedValue;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: _QualityPresetSegment(
              label: 'Low',
              isSelected: selectedValue == 'low',
              showDivider: true,
              onTap: onSelected == null ? null : () => onSelected!('low'),
            ),
          ),
          Expanded(
            child: _QualityPresetSegment(
              label: 'Medium',
              isSelected: selectedValue == 'medium',
              showDivider: true,
              onTap: onSelected == null ? null : () => onSelected!('medium'),
            ),
          ),
          Expanded(
            child: _QualityPresetSegment(
              label: 'High',
              isSelected: selectedValue == 'high',
              showDivider: false,
              onTap: onSelected == null ? null : () => onSelected!('high'),
            ),
          ),
        ],
      ),
    );
  }
}

class _QualityPresetSegment extends StatelessWidget {
  const _QualityPresetSegment({
    required this.label,
    required this.isSelected,
    required this.showDivider,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool showDivider;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFE6FFFB) : const Color(0xFFF8FAFC),
        border: showDivider
            ? const Border(right: BorderSide(color: Color(0xFFCBD5E1)))
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isSelected
                    ? const Color(0xFF0F766E)
                    : const Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
