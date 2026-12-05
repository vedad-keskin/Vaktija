import 'package:flutter/material.dart';

import '../vaktija_palette.dart';
import 'vaktija_tile_label.dart';

/// A settings switch row. Place inside a Material surface.
class VaktijaSwitchTile extends StatelessWidget {
  const VaktijaSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.icon,
    this.subtitle,
    this.child,
    this.nested = false,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;
  final Widget? child;
  final bool nested;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final tile = SwitchListTile.adaptive(
      horizontalTitleGap: 10,
      minLeadingWidth: 24,
      contentPadding: nested
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(12, 6, 8, 6),
      minTileHeight: 56,
      secondary: icon == null ? null : Icon(icon, color: colors.gold, size: 24),
      title: VaktijaTileLabel(title: title, subtitle: subtitle, nested: nested),
      value: value,
      onChanged: onChanged,
      activeTrackColor: colors.accent,
    );
    if (child == null) return tile;

    final content = value
        ? Padding(
            padding: nested
                ? EdgeInsets.zero
                : EdgeInsets.fromLTRB(icon == null ? 12 : 46, 0, 8, 6),
            child: child,
          )
        : const SizedBox(width: double.infinity, height: 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(expanded: value, child: tile),
        if (MediaQuery.disableAnimationsOf(context))
          content
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: content,
          ),
      ],
    );
  }
}
