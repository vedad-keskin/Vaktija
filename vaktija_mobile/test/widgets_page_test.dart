import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';
import 'package:vaktija/features/widgets/widgets_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native previews, selection, fallback and retry work in both languages',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      addTearDown(tester.view.reset);
      final catalog = (await tester.runAsync(PrayerCatalog.load))!;
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final selections = <String>[];
      var fail = false;
      var pinSupported = true;
      var preparations = 0;
      const channel = MethodChannel('vaktija/widgets');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'previews') {
          if (fail) throw PlatformException(code: 'unavailable');
          return {
            for (final layout in ['LIST', 'GRID', 'COUNTDOWN']) layout: image,
          };
        }
        selections.add(call.arguments as String);
        return pinSupported;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      Future<void> show(bool bosnian) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: bosnian ? Brightness.dark : Brightness.light,
            ),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(bosnian ? 2 : 1),
                ),
                child: WidgetsPage(
                  header: const Text('App header'),
                  labels: catalog.labels(bosnian),
                  prepare: () async {
                    preparations++;
                  },
                  configuration: '77.iz',
                  onBack: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(false);
      for (final layout in ['LIST', 'GRID', 'COUNTDOWN']) {
        final button = find.byKey(ValueKey('customize-$layout'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(selections, ['LIST', 'GRID', 'COUNTDOWN']);
      pinSupported = false;
      await tester.tap(find.byKey(const ValueKey('customize-COUNTDOWN')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Touch and hold an empty area'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      fail = true;
      await show(true);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(
        find.text('Pregled nije dostupan. Pokušajte ponovo.'),
        findsOneWidget,
      );
      fail = false;
      await tester.ensureVisible(find.text('Pokušaj ponovo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pokušaj ponovo'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pregled nije dostupan. Pokušajte ponovo.'),
        findsNothing,
      );
      expect(preparations, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
