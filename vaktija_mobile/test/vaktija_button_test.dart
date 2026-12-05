import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_button.dart';

void main() {
  testWidgets(
    'button supports content, fixed and full widths with large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var taps = 0;
      for (final scale in [1.0, 2.0]) {
        for (final width in <double?>[null, 280, double.infinity]) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: Column(
                    children: [
                      VaktijaButton(
                        label: 'Start compass',
                        icon: Icons.explore_outlined,
                        onPressed: () => taps++,
                        width: width,
                        pill: true,
                      ),
                      const VaktijaButton(
                        label: 'Disabled',
                        icon: Icons.my_location,
                        onPressed: null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final size = tester.getSize(find.byType(VaktijaButton).first);
          if (width != null) {
            expect(size.width, width.isInfinite ? 320 : width);
          } else if (scale == 1) {
            expect(size.width, lessThan(280));
          }
          expect(size.height, greaterThanOrEqualTo(48));
          final before = taps;
          await tester.tap(find.text('Start compass'));
          await tester.tap(find.text('Disabled'));
          await tester.pumpAndSettle();
          expect(taps, before + 1);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
