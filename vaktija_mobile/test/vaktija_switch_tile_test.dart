import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/vaktija_palette.dart';
import 'package:vaktija/app/components/vaktija_switch_tile.dart';

void main() {
  testWidgets(
    'optional content follows the switch and respects reduced motion',
    (tester) async {
      for (final reduceMotion in [false, true]) {
        await tester.pumpWidget(const SizedBox.shrink());
        var value = false;
        var childTaps = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, update) => VaktijaSwitchTile(
                    title: 'Show options',
                    value: value,
                    onChanged: (next) => update(() => value = next),
                    child: TextButton(
                      onPressed: () => childTaps++,
                      child: const Text('Child action'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Child action'), findsNothing);
        await tester.tap(find.text('Show options'));
        await tester.pumpAndSettle();
        expect(find.text('Child action'), findsOneWidget);
        expect(
          find.byType(AnimatedSize),
          reduceMotion ? findsNothing : findsOneWidget,
        );
        await tester.tap(find.text('Child action'));
        await tester.pumpAndSettle();
        expect(childTaps, 1);
        expect(value, isTrue);
        await tester.tap(find.text('Show options'));
        await tester.pumpAndSettle();
        expect(find.text('Child action'), findsNothing);
        expect(tester.getSize(find.byType(VaktijaSwitchTile)).height, 68);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('label and switch toggle the same accessible setting', (
    tester,
  ) async {
    var value = false;
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => VaktijaSwitchTile(
              title: 'Pause all reminders',
              icon: Icons.notifications_paused_outlined,
              value: value,
              onChanged: (next) => update(() => value = next),
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(VaktijaSwitchTile)).height, 68);
    expect(
      tester.getSemantics(find.byType(SwitchListTile)),
      isSemantics(
        label: 'Pause all reminders',
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
    await tester.tap(find.text('Pause all reminders'));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(value, isFalse);
    semantics.dispose();
  });

  testWidgets('long labels fit in both themes and disabled rows ignore taps', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    var changes = 0;

    for (final dark in [false, true]) {
      for (final enabled in [false, true]) {
        final colors = VaktijaPalette(dark);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: VaktijaSwitchTile(
                  title: 'Pauziraj sve podsjetnike',
                  icon: enabled ? Icons.notifications_paused_outlined : null,
                  value: true,
                  onChanged: enabled ? (_) => changes++ : null,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final before = changes;
        await tester.tap(find.text('Pauziraj sve podsjetnike'));
        await tester.pumpAndSettle();
        expect(changes, before + (enabled ? 1 : 0));
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(SwitchListTile)).height,
          greaterThan(68),
        );
        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile))
              .activeTrackColor,
          colors.accent,
        );
      }
    }
  });
}
