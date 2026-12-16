import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';
import 'package:vaktija/features/widgets/widgets_page.dart';
import 'package:vaktija/app/components/vaktija_button.dart';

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
      Completer<bool>? settingsResult;
      const channel = MethodChannel('vaktija/widgets');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'previews') {
          if (fail) throw PlatformException(code: 'unavailable');
          return {
            for (final layout in [
              'LIST',
              'GRID',
              'COUNTDOWN',
              'OCCASION',
              'FASTING',
              'CHECKLIST',
            ])
              layout: image,
          };
        }
        selections.add(call.arguments as String);
        return settingsResult?.future ?? Future.value(pinSupported);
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
      expect(find.text('Check off your five prayers.'), findsOneWidget);
      expect(find.textContaining('A new checklist starts'), findsNothing);
      expect(
        tester
            .widgetList<VaktijaButton>(find.byType(VaktijaButton))
            .map((button) => button.key)
            .whereType<ValueKey<String>>()
            .map((key) => key.value),
        [
          'customize-LIST',
          'customize-GRID',
          'customize-COUNTDOWN',
          'customize-OCCASION',
          'customize-FASTING',
          'customize-CHECKLIST',
        ],
      );
      for (final layout in [
        'LIST',
        'GRID',
        'COUNTDOWN',
        'OCCASION',
        'FASTING',
        'CHECKLIST',
      ]) {
        final button = find.byKey(ValueKey('customize-$layout'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(selections, [
        'LIST',
        'GRID',
        'COUNTDOWN',
        'OCCASION',
        'FASTING',
        'CHECKLIST',
      ]);
      await tester.ensureVisible(
        find.byKey(const ValueKey('customize-COUNTDOWN')),
      );
      await tester.pumpAndSettle();
      settingsResult = Completer<bool>();
      final countdownButton = find.byKey(const ValueKey('customize-COUNTDOWN'));
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final offset = scroll.pixels;
      await tester.tap(countdownButton);
      await tester.pump();
      expect(tester.widget<VaktijaButton>(countdownButton).loading, isTrue);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final calls = selections.length;
      await tester.tap(countdownButton);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(selections.length, calls);
      expect(preparations, 1);
      expect(scroll.pixels, offset);
      settingsResult.complete(true);
      await tester.pumpAndSettle();
      expect(tester.widget<VaktijaButton>(countdownButton).loading, isFalse);
      expect(
        tester.widget<VaktijaButton>(countdownButton).onPressed,
        isNotNull,
      );
      expect(preparations, 1);
      expect(scroll.pixels, offset);
      settingsResult = null;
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
      expect(find.text('Označite pet dnevnih namaza.'), findsOneWidget);
      expect(find.textContaining('Nova evidencija počinje'), findsNothing);
      expect(find.text('Odbrojavanje namaza'), findsOneWidget);
      expect(find.text('Odbrojavanje posta'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(
        find.text('Pregled nije dostupan. Pokušajte ponovo.'),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNWidgets(6));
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
