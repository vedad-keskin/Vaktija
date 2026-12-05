import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_button.dart';

void main() {
  testWidgets('pill supports custom sizing and optional outline', (
    tester,
  ) async {
    for (final outline in [
      const BorderSide(color: Colors.red, width: 2),
      BorderSide.none,
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VaktijaButton(
              label: 'Select',
              icon: Icons.check,
              onPressed: () {},
              pill: true,
              width: 240,
              minimumHeight: 60,
              fontSize: 18,
              iconSize: 24,
              outline: outline,
              backgroundColor: Colors.transparent,
            ),
          ),
        ),
      );
      final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      final shape = button.style!.shape!.resolve({})! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(99));
      expect(button.style!.side!.resolve({}), outline);
      expect(button.style!.backgroundColor!.resolve({}), Colors.transparent);
      expect(button.style!.textStyle!.resolve({})!.fontSize, 18);
      expect(tester.widget<Icon>(find.byType(Icon)).size, 24);
      final size = tester.getSize(find.byType(OutlinedButton));
      expect(size.width, 240);
      expect(size.height, greaterThanOrEqualTo(60));
    }
  });

  testWidgets(
    'text-only button uses a custom outline color and responds to taps',
    (tester) async {
      var taps = 0;
      const color = Color(0xff256047);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VaktijaButton(
              label: 'Select',
              color: color,
              onPressed: () => taps++,
            ),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(button.style!.foregroundColor!.resolve({}), color);
      expect(button.style!.backgroundColor?.resolve({}), isNull);
      expect(
        button.style!.side!.resolve({})!.color,
        color.withValues(alpha: .5),
      );
      await tester.tap(find.text('Select'));
      expect(taps, 1);
    },
  );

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
