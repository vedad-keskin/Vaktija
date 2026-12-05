import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_source_link.dart';

void main() {
  testWidgets('source links preserve tap and optional copy actions', (
    tester,
  ) async {
    var opened = 0;
    var copied = 0;
    for (final compact in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              child: VaktijaSourceLink(
                label: 'Source · Muslim 1163',
                compact: compact,
                onTap: () => opened++,
                onLongPress: compact ? null : () => copied++,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Source · Muslim 1163'));
      if (!compact) {
        await tester.longPress(find.text('Source · Muslim 1163'));
      } else {
        expect(
          tester.widget<InkWell>(find.byType(InkWell)).onLongPress,
          isNull,
        );
      }
      expect(
        tester.getSize(find.byType(VaktijaSourceLink)).height,
        greaterThanOrEqualTo(44),
      );
      expect(tester.takeException(), isNull);
    }
    expect(opened, 2);
    expect(copied, 1);
  });
}
