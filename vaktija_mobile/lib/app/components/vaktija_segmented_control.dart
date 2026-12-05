import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaSegmentedControl<T> extends StatelessWidget {
  const VaktijaSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
  });

  final List<ButtonSegment<T>> segments;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return SegmentedButton<T>(
      segments: segments,
      selected: {value},
      onSelectionChanged: onChanged == null
          ? null
          : (selection) => onChanged!(selection.single),
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        foregroundColor: colors.secondary,
        selectedForegroundColor: colors.accent,
        backgroundColor: colors.panel,
        selectedBackgroundColor: colors.selected,
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        minimumSize: const Size(48, 36),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        visualDensity: const VisualDensity(horizontal: -2),
        tapTargetSize: MaterialTapTargetSize.padded,
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
