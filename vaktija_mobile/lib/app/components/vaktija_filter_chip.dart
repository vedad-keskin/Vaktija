import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaFilterChip extends StatelessWidget {
  const VaktijaFilterChip({
    super.key,
    this.label,
    this.icon,
    this.count,
    this.semanticLabel,
    this.trailing,
    this.expandLabel = false,
    required this.selected,
    required this.onPressed,
  });

  static const textStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  final String? label, semanticLabel;
  final IconData? icon;
  final int? count;
  final Widget? trailing;
  final bool selected, expandLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final text = Text(label ?? '', textAlign: TextAlign.center);
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          backgroundColor: selected ? colors.selected : colors.panel,
          foregroundColor: selected ? colors.text : colors.secondary,
          side: BorderSide(color: selected ? colors.gold : colors.border),
          shape: const StadiumBorder(),
          textStyle: textStyle,
        ),
        child: Semantics(
          label: semanticLabel,
          excludeSemantics: semanticLabel != null,
          child: Row(
            mainAxisSize: expandLabel ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 17),
              if (icon != null && (label != null || count != null))
                const SizedBox(width: 8),
              if (label != null)
                if (expandLabel)
                  Expanded(child: text)
                else
                  Flexible(child: text),
              if (label != null && count != null) const SizedBox(width: 8),
              if (count != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Text('$count', style: TextStyle(color: colors.gold)),
                  ),
                ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
