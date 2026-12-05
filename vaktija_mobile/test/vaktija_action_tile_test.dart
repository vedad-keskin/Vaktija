import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/components/vaktija_action_tile.dart';
import 'package:vaktija/app/components/vaktija_switch_tile.dart';
import 'package:vaktija/app/components/vaktija_tile_label.dart';

void main() {
  testWidgets('action and switch share optional subtitle spacing and taps', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    var actions = 0;
    var toggles = 0;
    for (final subtitle in <String?>[null, 'Vibration on']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                VaktijaActionTile(
                  title: 'Sound',
                  subtitle: subtitle,
                  icon: Icons.volume_up_outlined,
                  trailingIcon: Icons.tune_rounded,
                  onTap: () => actions++,
                ),
                VaktijaSwitchTile(
                  title: 'Pause',
                  subtitle: subtitle,
                  icon: Icons.notifications_paused_outlined,
                  value: false,
                  onChanged: (_) => toggles++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(VaktijaActionTile)).height, 68);
      expect(tester.getSize(find.byType(VaktijaSwitchTile)).height, 68);
      final labels = find.byType(VaktijaTileLabel);
      expect(
        tester.getSize(labels.first).height,
        tester.getSize(labels.last).height,
      );
      if (subtitle != null) {
        final subtitles = find.text(subtitle);
        expect(subtitles, findsNWidgets(2));
        await tester.tap(subtitles.first);
        await tester.tap(subtitles.last);
        await tester.pumpAndSettle();
        expect(actions, 1);
        expect(toggles, 1);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'sound action fits, opens from either end and supports disabled state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await (FontLoader('Vaktija Sans')
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-600.ttf')))
            .load();
      });
      var opened = 0;
      for (final dark in [false, true]) {
        for (final enabled in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                fontFamily: 'Vaktija Sans',
                brightness: dark ? Brightness.dark : Brightness.light,
              ),
              home: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(enabled ? 1 : 2),
                ),
                child: Scaffold(
                  body: VaktijaActionTile(
                    title: 'Default (Spaceline)',
                    subtitle: enabled
                        ? 'Vibration on'
                        : 'Omogućite obavijesti da promijenite zvuk.',
                    icon: Icons.volume_up_outlined,
                    trailingIcon: Icons.tune_rounded,
                    onTap: enabled ? () => opened++ : null,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final height = tester.getSize(find.byType(VaktijaActionTile)).height;
          expect(height, enabled ? equals(68) : greaterThan(68));
          final before = opened;
          await tester.tap(find.text('Default (Spaceline)'));
          await tester.tap(find.byIcon(Icons.tune_rounded));
          await tester.pumpAndSettle();
          expect(opened, before + (enabled ? 2 : 0));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
