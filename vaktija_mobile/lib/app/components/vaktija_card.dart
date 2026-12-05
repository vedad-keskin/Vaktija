import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaCard extends StatelessWidget {
  const VaktijaCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return Material(
      clipBehavior: clipBehavior,
      color: colors.panel,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
