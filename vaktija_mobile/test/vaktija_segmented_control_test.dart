import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_segmented_control.dart';

void main() {
  testWidgets('compact control selects one value and supports disabled state', (
    tester,
  ) async {
    var selected = false;
    var changes = 0;
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => VaktijaSegmentedControl<bool>(
                value: selected,
                onChanged: enabled
                    ? (value) => update(() {
                        selected = value;
                        changes++;
                      })
                    : null,
                segments: const [
                  ButtonSegment(value: false, label: Text('24')),
                  ButtonSegment(value: true, label: Text('12')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final control = find.byType(VaktijaSegmentedControl<bool>);
      expect(tester.getSize(control).width, lessThan(122));
      expect(tester.getSize(control).height, greaterThanOrEqualTo(48));
      final before = changes;
      await tester.tap(find.text(enabled ? '12' : '24'));
      await tester.pumpAndSettle();
      expect(selected, isTrue);
      expect(changes, before + (enabled ? 1 : 0));
      expect(
        tester
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {true},
      );
      expect(tester.takeException(), isNull);
    }
  });
}
