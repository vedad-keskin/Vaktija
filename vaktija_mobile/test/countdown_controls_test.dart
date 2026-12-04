import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaktija/app/mobile_header.dart';
import 'package:vaktija/app/vaktija_palette.dart';
import 'package:vaktija/features/prayer_times/prayer_controls.dart';
import 'package:vaktija/features/prayer_times/prayer_timetable_view.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  testWidgets(
    'utility bar belongs to header and fullscreen keeps only corner icons',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final catalog = (await tester.runAsync(() async {
        await (FontLoader('Vaktija Sans')
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-600.ttf')))
            .load();
        await (FontLoader('Cormorant Garamond')..addFont(
              rootBundle.load('assets/fonts/cormorant-garamond-600.ttf'),
            ))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        return PrayerCatalog.load();
      }))!;
      final now = sarajevoTime(DateTime.utc(2026, 12, 4, 5, 28, 16));
      final times = catalog.izTimes(catalog.city(77), now);
      final interval = PrayerInterval.find(
        now,
        yesterday: null,
        today: times,
        tomorrow: null,
      )!;
      for (final (name, dark, bosnian, scale, size) in [
        ('header-dark', true, false, 1.0, const Size(384, 832)),
        ('header-light', false, false, 1.0, const Size(384, 832)),
        ('header-bosnian', true, true, 1.0, const Size(360, 780)),
        ('header-large-text', false, true, 2.0, const Size(320, 640)),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(const SizedBox.shrink());
        final labels = catalog.labels(bosnian);
        final colors = VaktijaPalette(dark);
        final boundary = GlobalKey();
        var paused = true;
        var fullscreen = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              fontFamily: 'Vaktija Sans',
              colorScheme: ColorScheme.fromSeed(
                seedColor: colors.accent,
                brightness: dark ? Brightness.dark : Brightness.light,
                surface: colors.surface,
              ),
            ),
            home: StatefulBuilder(
              builder: (context, update) {
                void pause() => update(() => paused = !paused);
                void expand() => update(() => fullscreen = !fullscreen);
                return Scaffold(
                  backgroundColor: colors.surface,
                  body: RepaintBoundary(
                    key: boundary,
                    child: ColoredBox(
                      color: colors.surface,
                      child: MediaQuery(
                        data: MediaQueryData(
                          size: size,
                          textScaler: TextScaler.linear(scale),
                          disableAnimations: scale == 2,
                        ),
                        child: Column(
                          children: [
                            if (!fullscreen)
                              MobileHeader(
                                labels: labels,
                                city: const PrayerCity(
                                  77,
                                  'Bosanska Krupa',
                                  43.85,
                                  18.4,
                                ),
                                menuOpen: false,
                                citiesOpen: false,
                                cityPopup: OverlayPortalController(),
                                cityInsets: EdgeInsets.zero,
                                cityChoices: (_) => const SizedBox.shrink(),
                                onHome: () {},
                                onMenu: () {},
                                onCities: () {},
                                footer: PrayerControls(
                                  labels: labels,
                                  paused: paused,
                                  onPause: pause,
                                  onFullscreen: expand,
                                ),
                              ),
                            Expanded(
                              child: PrayerTimetableView(
                                times: times,
                                city: 'Bosanska Krupa',
                                now: now,
                                interval: interval,
                                countdownFallback: null,
                                labels: labels,
                                fullscreen: fullscreen,
                                remindersPaused: paused,
                                reminderSelections: const {'fajr.0'},
                                onToggleRemindersPaused: pause,
                                onToggleFullscreen: expand,
                                onToggleReminder: (_, _) {},
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bar = find.byKey(const ValueKey('home-utility-bar'));
        final header = find.byType(MobileHeader);
        expect(
          tester.getRect(bar).top,
          greaterThan(
            tester.getRect(find.byKey(const ValueKey('city-trigger'))).bottom,
          ),
        );
        expect(
          tester.getRect(bar).bottom,
          lessThan(tester.getRect(header).bottom),
        );
        expect(find.text(bosnian ? 'PAUZIRANI' : 'PAUSED'), findsOneWidget);
        final left = find.byKey(const ValueKey('home-pause-reminders'));
        final right = find.byKey(const ValueKey('home-fullscreen'));
        expect(tester.getSize(left), tester.getSize(right));
        expect(tester.getSize(left).height, greaterThanOrEqualTo(48));
        await tester.tap(left);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        expect(find.text(bosnian ? 'AKTIVNI' : 'UNPAUSED'), findsOneWidget);
        await tester.tap(left);
        await tester.pumpAndSettle();
        Future<void> capture(String suffix) async {
          final output = Platform.environment['VAKTIJA_UI_PREVIEWS'];
          if (output == null) return;
          await tester.runAsync(() async {
            await precacheImage(
              AssetImage(
                '$prayerAssets/mosque-horizon-mobile-${dark ? 'dark' : 'light'}.webp',
              ),
              boundary.currentContext!,
            );
          });
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final rendered =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final data = await rendered.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await Directory(output).create(recursive: true);
            await File(
              '$output/$name-$suffix.png',
            ).writeAsBytes(data!.buffer.asUint8List());
            rendered.dispose();
          });
        }

        await capture('normal');
        await tester.tap(right);
        await tester.pumpAndSettle();
        expect(find.byType(MobileHeader), findsNothing);
        expect(bar, findsNothing);
        expect(find.text('FULLSCREEN'), findsNothing);
        expect(find.byTooltip(labels.exitFullscreen), findsOneWidget);
        expect(tester.getSize(left), const Size.square(48));
        expect(tester.getSize(right), const Size.square(48));
        for (final control in [left, right]) {
          expect(
            tester.widget<IconButton>(control).style!.fixedSize!.resolve({}),
            const Size.square(36),
          );
        }
        final card = tester.getRect(
          find.byKey(const ValueKey('prayer-countdown')),
        );
        expect(tester.getRect(left).top, closeTo(card.top + 8, .01));
        expect(tester.getRect(right).right, closeTo(card.right - 8, .01));
        final date = find.descendant(
          of: find.byKey(const ValueKey('prayer-date-fit')),
          matching: find.byType(Text),
        );
        expect(tester.widget<Text>(date).maxLines, 1);
        expect(
          tester.getRect(date).left,
          greaterThan(tester.getRect(left).right),
        );
        expect(
          tester.getRect(date).right,
          lessThan(tester.getRect(right).left),
        );
        if (scale == 2) {
          final paragraph = tester.renderObject<RenderParagraph>(date);
          expect(paragraph.getTransformTo(null).entry(0, 0), lessThan(1));
        }
        await tester.tap(left);
        await tester.pumpAndSettle();
        expect(paused, isFalse);
        await tester.tap(left);
        await tester.pumpAndSettle();
        await capture('fullscreen');
        await tester.tap(right);
        await tester.pumpAndSettle();
        expect(header, findsOneWidget);
        expect(find.text(bosnian ? 'PAUZIRANI' : 'PAUSED'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull, reason: name);
      }
    },
  );
}
