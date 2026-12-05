import 'package:flutter/material.dart';

import '../vaktija_palette.dart';
import 'vaktija_card.dart';

/// Use a PageStorageKey to restore expansion when navigating back to the tile.
class VaktijaExpandableTile extends StatelessWidget {
  const VaktijaExpandableTile({
    super.key,
    required this.title,
    required this.child,
    this.icon,
  });

  final String title;
  final Widget child;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return VaktijaCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        textColor: colors.text,
        collapsedTextColor: colors.text,
        iconColor: colors.secondary,
        collapsedIconColor: colors.secondary,
        leading: icon == null ? null : Icon(icon, color: colors.gold, size: 24),
        tilePadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 3),
        childrenPadding: const EdgeInsets.fromLTRB(17, 0, 17, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 180),
                curve: Curves.easeInOut,
              ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        children: [
          DefaultTextStyle.merge(
            style: TextStyle(
              color: colors.secondary,
              fontSize: 16,
              height: 1.55,
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}
