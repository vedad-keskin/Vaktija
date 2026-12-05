import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaFooterText extends StatelessWidget {
  const VaktijaFooterText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: VaktijaPalette.of(context).muted,
      fontSize: 11,
      height: 1.5,
      fontWeight: FontWeight.w400,
    ),
  );
}
