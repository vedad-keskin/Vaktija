import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaSectionHeading extends StatelessWidget {
  const VaktijaSectionHeading({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            color: VaktijaPalette.of(context).muted,
            fontSize: subtitle != null ? 11 : 10,
            letterSpacing: .8,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 4),
        Text(
          subtitle!.toUpperCase(),
          style: TextStyle(
            color: VaktijaPalette.of(context).muted,
            fontSize: 10,
            letterSpacing: .8,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ],
  );
}
