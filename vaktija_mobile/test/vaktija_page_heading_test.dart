import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_page_heading.dart';
import 'package:vaktija/app/components/vaktija_ornaments.dart';

void main() {
  testWidgets(
    'heading supports optional descriptions, large text and back action',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var backTaps = 0;
      for (final scale in [1.0, 2.0]) {
        for (final description in <String?>[null, 'Choose a reminder.']) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: VaktijaPageHeading(
                    title: 'Notifications',
                    backLabel: 'Back to prayer times',
                    onBack: () => backTaps++,
                    description: description,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Notifications'), findsOneWidget);
          expect(
            find.text('Choose a reminder.'),
            description == null ? findsNothing : findsOneWidget,
          );
          if (description != null) {
            final titleStyle = tester
                .widget<Text>(find.text('Notifications'))
                .style!;
            final descriptionStyle = tester
                .widget<Text>(find.text(description))
                .style!;
            expect(descriptionStyle.fontFamily, titleStyle.fontFamily);
            expect(descriptionStyle.fontWeight, titleStyle.fontWeight);
            expect(descriptionStyle.fontSize, 18);
            final ornament = find.byType(VaktijaDivider);
            expect(
              tester.getTopLeft(ornament).dy -
                  tester.getBottomLeft(find.text('Notifications')).dy,
              closeTo(12, .01),
            );
            expect(
              tester.getTopLeft(find.text(description)).dy -
                  tester.getBottomLeft(ornament).dy,
              closeTo(12, .01),
            );
          }
          final before = backTaps;
          await tester.tap(find.byTooltip('Back to prayer times'));
          await tester.pumpAndSettle();
          expect(backTaps, before + 1);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
