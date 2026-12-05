import 'package:flutter/material.dart';

import '../vaktija_palette.dart';
import 'vaktija_card.dart';

class VaktijaReminderTable extends StatelessWidget {
  const VaktijaReminderTable({
    super.key,
    required this.headers,
    required this.rows,
    this.rowPadding = const EdgeInsets.symmetric(vertical: 2),
    this.headerPadding = const EdgeInsets.only(bottom: 4),
  });

  final List<String> headers;
  final List<({Widget label, List<Widget> cells})> rows;
  final EdgeInsetsGeometry rowPadding, headerPadding;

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
                const Expanded(child: SizedBox.shrink()),
                for (final header in headers)
                  SizedBox(
                    width: 68,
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
                    SizedBox(width: 68, height: 48, child: cell),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
