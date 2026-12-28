import 'package:flutter/material.dart';

class EditBackgroundControl extends StatelessWidget {
  const EditBackgroundControl({
    super.key,
    required this.background,
    required this.onBackgroundChanged,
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

  final Color background;
  final ValueChanged<Color>? onBackgroundChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: const InputDecoration(labelText: 'Background color'),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<Color>(
        value: background,
        isDense: true,
        isExpanded: true,
        items: [
          for (final color in _colors.entries)
            DropdownMenuItem(value: color.value, child: Text(color.key)),
        ],
        onChanged: onBackgroundChanged == null
            ? null
            : (value) => onBackgroundChanged!(value!),
      ),
    ),
  );
}
