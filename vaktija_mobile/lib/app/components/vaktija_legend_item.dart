import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaLegendItem extends StatelessWidget {
  const VaktijaLegendItem({
    super.key,
    required this.label,
    required this.color,
    this.selected = false,
    this.onTap,
    this.highlightKey,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final Key? highlightKey;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        key: highlightKey,
        constraints: const BoxConstraints(minHeight: 24),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: selected
            ? BoxDecoration(
                color: color.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: .6)),
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: VaktijaPalette.of(context).secondary,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
