import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaButton extends StatelessWidget {
  const VaktijaButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.width,
    this.pill = false,
    this.color,
    this.minimumHeight = 46,
    this.fontSize,
    this.iconSize = 20,
    this.outline,
    this.backgroundColor,
    this.loading = false,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onPressed;
  final double? width;
  final bool pill;
  final double minimumHeight;
  final double? fontSize;
  final double iconSize;

  /// Override the border color/width, or use BorderSide.none to hide it.
  final BorderSide? outline;
  final Color? backgroundColor;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final foreground = color ?? (pill ? colors.heroGold : colors.heroText);
    final background = backgroundColor ?? (pill ? colors.sky : null);
    return SizedBox(
      width: width,
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: background,
          disabledForegroundColor: loading ? foreground : null,
          disabledBackgroundColor: loading ? background : null,
          minimumSize: Size(0, minimumHeight),
          padding: EdgeInsets.symmetric(
            horizontal: pill ? 18 : 10,
            vertical: 8,
          ),
          side:
              outline ??
              BorderSide(
                color: (color ?? colors.heroGold).withValues(
                  alpha: pill ? 1 : .5,
                ),
              ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(pill ? 99 : 10),
          ),
          textStyle: TextStyle(
            fontSize: fontSize ?? (pill ? 13 : 14),
            letterSpacing: pill ? 1 : 0,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading || icon != null) ...[
              if (loading)
                SizedBox.square(
                  dimension: iconSize,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foreground,
                  ),
                )
              else
                Icon(icon, size: iconSize),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }
}
