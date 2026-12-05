import 'package:flutter/material.dart';

import '../vaktija_palette.dart';

class VaktijaSourceLink extends StatelessWidget {
  const VaktijaSourceLink({
    super.key,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = VaktijaPalette.of(context);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(compact ? 6 : 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: compact
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: compact ? 2 : 6,
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: compact ? 11 : 13,
                    ),
                  ),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: compact ? 12 : 14,
                    color: colors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
