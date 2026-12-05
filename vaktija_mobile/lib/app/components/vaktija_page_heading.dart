import 'package:flutter/material.dart';

import 'vaktija_ornaments.dart';
import '../vaktija_palette.dart';

class VaktijaPageHeading extends StatelessWidget {
  const VaktijaPageHeading({
    super.key,
    required this.title,
    required this.backLabel,
    required this.onBack,
    this.description,
  });

  final String title, backLabel;
  final String? description;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'Cormorant Garamond',
          fontSize: 36,
          fontWeight: FontWeight.w600,
          height: 1.1,
          color: colors.heroText,
        ),
      ),
    );
    final back = Align(
      alignment: Alignment.centerLeft,
      child: IconButton(
        tooltip: backLabel,
        onPressed: onBack,
        color: colors.secondary,
        icon: const Icon(Icons.arrow_back_rounded, size: 22),
      ),
    );
    final largeText = MediaQuery.textScalerOf(context).scale(36) > 48;
    return Column(
      children: [
        if (largeText) ...[
          back,
          FittedBox(fit: BoxFit.scaleDown, child: heading),
        ] else
          Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: heading,
              ),
              back,
            ],
          ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: VaktijaDivider(width: 140),
        ),
        if (description != null)
          Text(
            description!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Cormorant Garamond',
              fontWeight: FontWeight.w600,
              color: colors.secondary,
              fontSize: 18,
            ),
          ),
      ],
    );
  }
}
