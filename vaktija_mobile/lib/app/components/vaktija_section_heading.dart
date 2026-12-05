import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaSectionHeading extends StatelessWidget {
  const VaktijaSectionHeading({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      title.toUpperCase(),
      style: TextStyle(
        color: VaktijaPalette.of(context).muted,
        fontSize: 10,
        letterSpacing: .8,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
