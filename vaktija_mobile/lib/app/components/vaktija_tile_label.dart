import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaTileLabel extends StatelessWidget {
  const VaktijaTileLabel({
    super.key,
    required this.title,
    this.subtitle,
    this.nested = false,
  });

  final String title;
  final String? subtitle;
  final bool nested;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: colors.text,
            fontSize: nested ? 15 : 17,
            height: 1.15,
            fontWeight: nested ? FontWeight.w400 : FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 5),
          Text(
            subtitle!,
            style: TextStyle(
              color: colors.secondary,
              fontSize: 13,
              height: 1.15,
            ),
          ),
        ],
      ],
    );
  }
}
