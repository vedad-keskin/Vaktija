import 'package:flutter/material.dart';

import '../vaktija_palette.dart';
import 'vaktija_card.dart';

class VaktijaTable extends StatelessWidget {
  const VaktijaTable({
    super.key,
    required this.headers,
    required this.rows,
    this.rowPadding = const EdgeInsets.symmetric(vertical: 2),
    this.headerPadding = const EdgeInsets.only(bottom: 4),
    this.labelHeader,
    this.cellWidth = 68,
    this.footer,
  });

  final List<String> headers;
  final List<({Widget label, List<Widget> cells})> rows;
  final EdgeInsetsGeometry rowPadding, headerPadding;
  final String? labelHeader;
  final double cellWidth;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    assert(rows.every((row) => row.cells.length == headers.length));
    final colors = VaktijaPalette.of(context);
    return VaktijaCard(
      child: Column(
        children: [
          Padding(
            padding: headerPadding,
            child: Row(
              children: [
                Expanded(
                  child: labelHeader == null
                      ? const SizedBox.shrink()
                      : Text(
                          labelHeader!,
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 11,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                for (final header in headers)
                  SizedBox(
                    width: cellWidth,
                    height: 18,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          header,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 11,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (final row in rows) ...[
            Divider(height: 1, thickness: 1, color: colors.border),
            Padding(
              padding: rowPadding,
              child: Row(
                children: [
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      child: row.label,
                    ),
                  ),
                  for (final cell in row.cells)
                    SizedBox(width: cellWidth, height: 48, child: cell),
                ],
              ),
            ),
          ],
          ?footer,
        ],
      ),
    );
  }
}
