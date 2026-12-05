import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaButton extends StatelessWidget {
  const VaktijaButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.width,
    this.pill = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double? width;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return SizedBox(
      width: width,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: pill ? colors.heroGold : colors.heroText,
          backgroundColor: pill ? colors.sky : null,
          minimumSize: const Size(0, 46),
          padding: EdgeInsets.symmetric(
            horizontal: pill ? 18 : 10,
            vertical: 8,
          ),
          side: BorderSide(
            color: colors.heroGold.withValues(alpha: pill ? 1 : .5),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(pill ? 99 : 10),
          ),
          textStyle: TextStyle(
            fontSize: pill ? 13 : 14,
            letterSpacing: pill ? 1 : 0,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 6),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }
}
