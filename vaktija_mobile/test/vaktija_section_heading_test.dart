import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_section_heading.dart';
import 'package:vaktija/app/vaktija_palette.dart';

void main() {
  testWidgets(
    'section headings support an optional subtitle with consistent spacing',
    (tester) async {
      final semantics = tester.ensureSemantics();
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: const Scaffold(
              body: Column(
                children: [
                  VaktijaSectionHeading(title: 'Prayer reminders'),
                  VaktijaSectionHeading(
                    title: 'Upcoming occasions',
                    subtitle: 'Over the next 12 months',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final compact = tester.widget<Text>(find.text('PRAYER REMINDERS'));
        final subtitle = tester.widget<Text>(
          find.text('OVER THE NEXT 12 MONTHS'),
        );
        final colors = VaktijaPalette(dark);
        expect(compact.style!.fontSize, 10);
        expect(compact.style!.fontWeight, FontWeight.w700);
        expect(compact.style!.color, colors.muted);
        final title = tester.widget<Text>(find.text('UPCOMING OCCASIONS'));
        expect(title.style!.fontSize, 11);
        expect(subtitle.style!.fontSize, 10);
        expect(subtitle.style!.fontWeight, title.style!.fontWeight);
        expect(
          tester.getTopLeft(find.text('OVER THE NEXT 12 MONTHS')).dy -
              tester.getBottomLeft(find.text('UPCOMING OCCASIONS')).dy,
          4,
        );
        for (final label in ['PRAYER REMINDERS', 'UPCOMING OCCASIONS']) {
          expect(
            tester.getSemantics(find.text(label)),
            matchesSemantics(label: label, isHeader: true),
          );
        }
      }
      semantics.dispose();
    },
  );
}
