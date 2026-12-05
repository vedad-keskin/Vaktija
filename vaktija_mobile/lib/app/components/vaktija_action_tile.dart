import 'package:flutter/material.dart';

import '../vaktija_palette.dart';
import 'vaktija_tile_label.dart';

/// A settings action row. Place inside a Material surface.
class VaktijaActionTile extends StatelessWidget {
  const VaktijaActionTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.trailingIcon,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon, trailingIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: ListTile(
          onTap: onTap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          contentPadding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
          horizontalTitleGap: 10,
          minLeadingWidth: 24,
          minTileHeight: 56,
          leading: Icon(icon, color: colors.gold, size: 24),
          title: VaktijaTileLabel(title: title, subtitle: subtitle),
          trailing: Icon(trailingIcon, color: colors.secondary, size: 32),
        ),
      ),
    );
  }
}
