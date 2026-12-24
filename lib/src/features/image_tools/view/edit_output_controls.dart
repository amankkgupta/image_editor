import 'package:flutter/material.dart';

class EditOutputControls extends StatelessWidget {
  const EditOutputControls({
    super.key,
    required this.jpeg,
    required this.background,
    required this.onFormatChanged,
    required this.onBackgroundChanged,
    this.showPaddingBackground = false,
  });

  static const _colors = {
    'White': Color(0xFFFFFFFF),
    'Black': Color(0xFF000000),
    'Gray': Color(0xFF94A3B8),
    'Red': Color(0xFFEF4444),
    'Blue': Color(0xFF3B82F6),
    'Green': Color(0xFF22C55E),
    'Amber': Color(0xFFF59E0B),
  };

  final bool jpeg;
  final Color background;
  final ValueChanged<bool>? onFormatChanged;
  final ValueChanged<Color>? onBackgroundChanged;
  final bool showPaddingBackground;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InputDecorator(
          decoration: const InputDecoration(labelText: 'Output format'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<bool>(
              isExpanded: true,
              isDense: true,
              value: jpeg,
              items: const [
                DropdownMenuItem(value: false, child: Text('Auto')),
                DropdownMenuItem(value: true, child: Text('JPEG')),
              ],
              onChanged: onFormatChanged == null
                  ? null
                  : (value) => onFormatChanged!(value!),
            ),
          ),
        ),
        if (!jpeg) const Text('Auto keeps transparency with PNG.'),
        if (jpeg || showPaddingBackground) ...[
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Background color'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<Color>(
                value: background,
                isDense: true,
                isExpanded: true,
                items: [
                  for (final color in _colors.entries)
                    DropdownMenuItem(
                      value: color.value,
                      child: Text(color.key),
                    ),
                ],
                onChanged: onBackgroundChanged == null
                    ? null
                    : (value) => onBackgroundChanged!(value!),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
