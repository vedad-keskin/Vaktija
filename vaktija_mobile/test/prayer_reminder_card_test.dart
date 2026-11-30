import 'dart:async';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/features/prayer_times/prayer_page.dart';
import 'package:vaktija/features/prayer_times/prayer_reminder_card.dart';
import 'package:vaktija/features/prayer_times/prayer_reminders.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/prayer_timetable_view.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  testWidgets(
    'alarm controls share state across header, card and swipe at mobile widths',
    (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final catalog = (await tester.runAsync(() async {
        await (FontLoader('Vaktija Sans')
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))
              ..addFont(rootBundle.load('assets/fonts/vaktija-sans-600.ttf')))
            .load();
        await (FontLoader('Cormorant Garamond')..addFont(
              rootBundle.load('assets/fonts/cormorant-garamond-600.ttf'),
            ))
            .load();
        return PrayerCatalog.load();
      }))!;
      final labels = catalog.labels(false);
      final day = sarajevoTime(DateTime.utc(2030, 1, 2));
      final times = catalog.izTimes(catalog.city(77), day);
      final now = times.first.at.subtract(const Duration(hours: 1));
      final interval = PrayerInterval.find(
        now,
        yesterday: catalog.izTimes(catalog.city(77), sarajevoDay(day, -1)),
        today: times,
        tomorrow: null,
      )!;
      for (final width in [320.0, 384.0]) {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(width, 850);
        tester.platformDispatcher.textScaleFactorTestValue = width == 320
            ? 1.5
            : 1;
        final selection = <String>{};
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: width == 320 ? Brightness.light : Brightness.dark,
              fontFamily: 'Vaktija Sans',
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  void toggle(
                    PrayerKind kind,
                    PrayerReminder reminder, {
                    bool alarm = false,
                  }) => setState(() {
                    final key = reminder.key(kind, alarm: alarm);
                    if (!selection.remove(key)) selection.add(key);
                  });
                  return PrayerTimetableView(
                    times: times,
                    city: 'Sarajevo',
                    now: now,
                    interval: interval,
                    countdownFallback: null,
                    labels: labels,
                    reminderSelections: selection,
                    onToggleReminder: toggle,
                    onToggleAlarm: (kind, reminder) =>
                        toggle(kind, reminder, alarm: true),
                    onToggleFullscreen: () {},
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final header = find.byKey(const ValueKey('prayer-countdown'));
        final name = labels.prayer(interval.next);
        final headerAlarm = find.bySemanticsLabel(
          '$name · Alarm · 10 min before',
        );
        await tester.tap(headerAlarm);
        await tester.pumpAndSettle();
        expect(selection, {'alarm.fajr.10'});
        final card = find.byType(PrayerReminderCard).first;
        final front = find.descendant(
          of: card,
          matching: find.byKey(const ValueKey('prayer-reminder-bells')),
        );
        expect(
          find.descendant(of: front, matching: find.byType(PrayerReminderBell)),
          findsNWidgets(6),
        );
        expect(tester.widget<PrayerReminderCard>(card).alarmEnabled, {
          PrayerReminder.tenBefore,
        });
        expect(tester.widget<PrayerReminderCard>(card).enabled, isEmpty);
        expect(tester.widget<PrayerReminderCard>(card).minHeight, 76);
        expect(
          tester.getSize(card).height,
          closeTo(width == 384 ? 76 : 85, 1),
        );
        final bounds = tester.getRect(card);
        await tester.drag(card, const Offset(-120, 0));
        await tester.pumpAndSettle();
        expect(tester.getRect(card), bounds);
        final alarmOption = find.bySemanticsLabel('Alarm, 10 min before');
        final reminderOption = find.bySemanticsLabel('Reminder, 10 min before');
        expect(find.text('10 min before'), findsOneWidget);
        expect(find.text('At prayer time'), findsOneWidget);
        expect(find.text('30 min before'), findsOneWidget);
        await tester.tap(reminderOption);
        await tester.pumpAndSettle();
        expect(selection, {'fajr.10', 'alarm.fajr.10'});
        await tester.tap(alarmOption);
        await tester.pumpAndSettle();
        expect(selection, {'fajr.10'});
        expect(
          tester
              .getSemantics(headerAlarm)
              .getSemanticsData()
              .flagsCollection
              .isToggled,
          Tristate.isFalse,
        );
        expect(
          find.descendant(
            of: header,
            matching: find.byType(PrayerReminderBell),
          ),
          findsNWidgets(6),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      semantics.dispose();
    },
  );

  testWidgets(
    'header bells stay active in fullscreen while card bells fade away',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(384, 1100);
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final catalog = (await tester.runAsync(PrayerCatalog.load))!;
      var now = sarajevoTime(DateTime.utc(2026, 11, 28, 10));
      final times = catalog.izTimes(catalog.city(77), now);
      final labels = catalog.labels(true);
      final enabled = <String>{};
      final motion = AnimationController(vsync: tester);
      addTearDown(motion.dispose);
      final rowMotion = AnimationController(vsync: tester);
      addTearDown(rowMotion.dispose);
      var fullscreen = false;
      late StateSetter update;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return PrayerTimetableView(
                  times: times,
                  city: 'Sarajevo',
                  now: now,
                  interval: PrayerInterval.find(
                    now,
                    yesterday: null,
                    today: times,
                    tomorrow: null,
                  ),
                  countdownFallback: null,
                  labels: labels,
                  fullscreen: fullscreen,
                  headerMotion: motion,
                  rowMotion: rowMotion,
                  reminderSelections: enabled,
                  onToggleReminder: (kind, reminder) => setState(() {
                    final key = reminder.key(kind);
                    if (!enabled.remove(key)) enabled.add(key);
                  }),
                  onToggleFullscreen: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('prayer-countdown'));
      final headerBounds = tester.getRect(header);
      Finder bell(String name, PrayerReminder reminder) =>
          find.bySemanticsLabel('$name · ${reminder.label(labels)}');
      Tristate? toggled(Finder finder) => tester
          .getSemantics(finder)
          .getSemanticsData()
          .flagsCollection
          .isToggled;

      final controls = [
        for (final reminder in PrayerReminder.values) bell('Podne', reminder),
      ];
      for (var index = 0; index < controls.length; index++) {
        expect(tester.getSize(controls[index]), const Size(48, 42));
        expect(toggled(controls[index]), Tristate.isFalse);
        if (index > 0) {
          expect(
            tester.getTopLeft(controls[index]).dy,
            tester.getTopLeft(controls.first).dy,
          );
          expect(
            tester.getTopLeft(controls[index]).dx,
            tester.getTopRight(controls[index - 1]).dx,
          );
        }
      }
      await tester.tapAt(
        tester.getTopLeft(controls.first) + const Offset(2, 2),
      );
      await tester.pump();
      expect(enabled, {'dhuhr.0'});
      expect(toggled(controls.first), Tristate.isTrue);
      await tester.tap(controls.last);
      await tester.pumpAndSettle();
      expect(enabled, {'dhuhr.0', 'dhuhr.30'});
      expect(tester.getRect(header), headerBounds);

      await tester.tap(find.bySemanticsLabel('Podne · Obavijesti'));
      await tester.pumpAndSettle();
      expect(toggled(find.bySemanticsLabel('U vrijeme')), Tristate.isTrue);
      expect(toggled(find.bySemanticsLabel('30 min prije')), Tristate.isTrue);
      await tester.tap(find.bySemanticsLabel('10 min prije'));
      await tester.pumpAndSettle();
      expect(toggled(controls[1]), Tristate.isTrue);
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('U vrijeme'),
            matching: find.byType(PrayerReminderCard),
          ),
          matching: find.byKey(const ValueKey('prayer-reminder-bells')),
        ),
      );
      await tester.pumpAndSettle();

      update(
        () =>
            now = times.firstWhere((time) => time.kind == PrayerKind.dhuhr).at,
      );
      await tester.pumpAndSettle();
      expect(controls.first, findsNothing);
      expect(
        toggled(bell('Ikindija', PrayerReminder.onTime)),
        Tristate.isFalse,
      );
      await tester.tap(bell('Ikindija', PrayerReminder.tenBefore));
      await tester.pumpAndSettle();
      expect(enabled, {'dhuhr.0', 'dhuhr.10', 'dhuhr.30', 'asr.10'});

      final nextControls = [
        for (final reminder in PrayerReminder.values)
          bell('Ikindija', reminder),
      ];
      motion.value = .1;
      await tester.pump();
      final cardFades = find.descendant(
        of: find.byType(PrayerReminderCard),
        matching: find.byType(Opacity),
      );
      expect(cardFades, findsNWidgets(8));
      final outwardOpacity = tester
          .widgetList<Opacity>(cardFades)
          .first
          .opacity;
      expect(outwardOpacity, inExclusiveRange(0, 1));
      for (final fade in tester.widgetList<Opacity>(cardFades)) {
        expect(fade.opacity, outwardOpacity);
      }
      for (final control in nextControls) {
        expect(control.hitTestable(), findsOneWidget);
      }
      update(() => fullscreen = true);
      motion.value = 1;
      rowMotion.value = 1;
      await tester.pumpAndSettle();
      for (final control in nextControls) {
        expect(control.hitTestable(), findsOneWidget);
      }
      expect(find.byType(PrayerReminderCard), findsNothing);
      expect(find.byType(PrayerReminderBell), findsNWidgets(3));
      for (final control in nextControls) {
        await tester.tap(control);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(enabled, {'dhuhr.0', 'dhuhr.10', 'dhuhr.30', 'asr.0', 'asr.30'});
      expect(toggled(nextControls[0]), Tristate.isTrue);
      expect(toggled(nextControls[1]), Tristate.isFalse);
      expect(toggled(nextControls[2]), Tristate.isTrue);
      update(() => fullscreen = false);
      rowMotion.value = 0;
      motion.value = .4;
      await tester.pump();
      final returningOpacity = tester
          .widgetList<Opacity>(cardFades)
          .first
          .opacity;
      expect(returningOpacity, inExclusiveRange(0, outwardOpacity));
      expect(cardFades, findsNWidgets(8));
      for (final fade in tester.widgetList<Opacity>(cardFades)) {
        expect(fade.opacity, returningOpacity);
      }
      motion.value = .1;
      await tester.pump();
      expect(
        tester.widgetList<Opacity>(cardFades).first.opacity,
        greaterThan(returningOpacity),
      );
      for (final control in nextControls) {
        expect(control.hitTestable(), findsOneWidget);
      }
      motion.value = 0;
      await tester.pumpAndSettle();
      expect(toggled(nextControls[1]), Tristate.isFalse);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Ikindija · Obavijesti'))
            .getSemanticsData()
            .value,
        '2/3',
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets(
    'header bells preserve height and clear text on smaller screens',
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
        return PrayerCatalog.load();
      }))!;
      final labels = catalog.labels(true);
      final day = sarajevoTime(DateTime.utc(2026, 11, 28));
      final times = catalog.izTimes(catalog.city(77), day);
      final yesterday = catalog.izTimes(catalog.city(77), sarajevoDay(day, -1));
      final header = find.byKey(const ValueKey('prayer-countdown'));
      for (final width in [320.0, 384.0, 700.0]) {
        tester.view.physicalSize = Size(width, 1000);
        for (final scale in [1.0, 1.5]) {
          for (final time in times) {
            final now = time.at.subtract(const Duration(seconds: 1));
            final interval = PrayerInterval.find(
              now,
              yesterday: yesterday,
              today: times,
              tomorrow: null,
            )!;
            Future<void> show({required bool reminders}) async {
              await tester.pumpWidget(
                MaterialApp(
                  theme: ThemeData(fontFamily: 'Vaktija Sans'),
                  home: Scaffold(
                    body: MediaQuery(
                      data: MediaQueryData(
                        size: Size(width, 1000),
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: PrayerTimetableView(
                        times: const [],
                        city: 'Sarajevo',
                        now: now,
                        interval: interval,
                        countdownFallback: null,
                        labels: labels,
                        onToggleReminder: reminders ? (_, _) {} : null,
                        onToggleFullscreen: () {},
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
            }

            await show(reminders: false);
            final originalSize = tester.getSize(header);
            await show(reminders: true);
            expect(
              tester.getSize(header).height,
              closeTo(originalSize.height, .01),
              reason: '${time.kind}, $width, $scale',
            );
            final images = find.descendant(
              of: header,
              matching: find.byType(PrayerReminderBell),
            );
            expect(images, findsNWidgets(3));
            final progress = find.descendant(
              of: header,
              matching: find.bySemanticsLabel(labels['countdownProgressAria']),
            );
            for (final element in images.evaluate()) {
              final bell = tester.getRect(find.byWidget(element.widget));
              for (final key in [
                'countdownHours',
                'countdownMinutes',
                'countdownSeconds',
              ]) {
                final unit = find.descendant(
                  of: header,
                  matching: find.text(labels[key].toUpperCase()),
                );
                expect(
                  bell.top,
                  greaterThan(tester.getBottomLeft(unit).dy),
                  reason: 'Below units, ${time.kind}, $width, $scale',
                );
              }
              expect(
                bell.bottom,
                lessThan(tester.getTopLeft(progress).dy),
                reason: 'Above progress, ${time.kind}, $width, $scale',
              );
              for (final text in [labels.prayer(time), labels.date(now)]) {
                expect(
                  bell.overlaps(
                    tester.getRect(
                      find.descendant(of: header, matching: find.text(text)),
                    ),
                  ),
                  isFalse,
                  reason: '$text, $width, $scale',
                );
              }
              final clock = find.descendant(
                of: header,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics &&
                      widget.properties.label ==
                          interval.remainingParts.join(':'),
                ),
              );
              expect(
                bell.overlaps(tester.getRect(clock)),
                isFalse,
                reason: 'Countdown, ${time.kind}, $width, $scale',
              );
            }
            expect(tester.takeException(), isNull);
          }
        }
      }
    },
  );

  testWidgets('bells respond while a slow reminder save is pending', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(384, 1000);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final repository = (await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
        clock: () => DateTime.utc(2026, 11, 28, 9),
      );
    }))!;
    final reminders = _SlowReminders(repository.preferences);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrayerPage(
            repository: repository,
            city: repository.catalog.city(77),
            method: PrayerMethod.iz,
            labels: repository.catalog.labels(true),
            reminders: reminders,
            onEnterFullscreen: () {},
            onExitFullscreen: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PrayerReminderCard), findsNWidgets(8));
    await tester.tap(
      find.bySemanticsLabel('Zora (sabah) · Obavijesti i alarmi'),
    );
    await tester.pumpAndSettle();

    final atTime = find.bySemanticsLabel('Obavijest, U vrijeme');
    final tenBefore = find.bySemanticsLabel('Obavijest, 10 min prije');
    final thirtyBefore = find.bySemanticsLabel('Obavijest, 30 min prije');
    Tristate? toggled(Finder finder) => tester
        .getSemantics(finder)
        .getSemanticsData()
        .flagsCollection
        .isToggled;

    await tester.tap(atTime);
    await tester.pump();
    expect(toggled(atTime), Tristate.isFalse);
    expect(reminders.writes, isEmpty);

    reminders.permission.complete(ReminderPermission.granted);
    await tester.pump();
    expect(toggled(atTime), Tristate.isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(reminders.writes, [
      {'fajr.0'},
    ]);

    await tester.tap(tenBefore);
    await tester.pump();
    expect(toggled(tenBefore), Tristate.isTrue);
    await tester.tap(atTime);
    await tester.pump();
    expect(toggled(atTime), Tristate.isFalse);
    await tester.tap(thirtyBefore);
    await tester.pump();
    expect(toggled(thirtyBefore), Tristate.isTrue);
    expect(reminders.writes, hasLength(1));

    reminders.pending.first.completeError(StateError('Old save failed'));
    await tester.pumpAndSettle();
    expect(reminders.writes, [
      {'fajr.0'},
      {'fajr.10', 'fajr.30'},
    ]);
    expect(toggled(tenBefore), Tristate.isTrue);
    expect(toggled(thirtyBefore), Tristate.isTrue);
    reminders.pending.last.complete();
    await tester.pumpAndSettle();

    await tester.tap(thirtyBefore);
    await tester.pump();
    expect(toggled(thirtyBefore), Tristate.isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(reminders.writes, hasLength(3));
    reminders.pending.last.completeError(StateError('Latest save failed'));
    await tester.pumpAndSettle();
    expect(toggled(thirtyBefore), Tristate.isTrue);
    expect(find.text('Nije moguće sačuvati obavijest.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('reminders leave the current and next labels in place', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final catalog = (await tester.runAsync(() async {
      await (FontLoader('Vaktija Sans')
            ..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))
            ..addFont(rootBundle.load('assets/fonts/vaktija-sans-600.ttf')))
          .load();
      return PrayerCatalog.load();
    }))!;
    final now = sarajevoTime(DateTime.utc(2026, 11, 28, 11));
    final times = catalog.izTimes(catalog.city(77), now);
    final labels = catalog.labels(true);
    final interval = PrayerInterval.find(
      now,
      yesterday: null,
      today: times,
      tomorrow: null,
    )!;

    Future<void> showTimetable({required bool reminders}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Vaktija Sans'),
          home: Scaffold(
            body: PrayerTimetableView(
              times: times,
              city: 'Sarajevo',
              now: now,
              interval: interval,
              countdownFallback: null,
              labels: labels,
              onToggleFullscreen: () {},
              onToggleReminder: reminders ? (_, _) {} : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<Rect> badgeBounds() => [
      for (final key in ['currentBadge', 'nextBadge'])
        tester.getRect(find.text(labels[key].toUpperCase())),
    ];

    await showTimetable(reminders: false);
    final originalBadges = badgeBounds();
    await showTimetable(reminders: true);
    expect(badgeBounds(), originalBadges);
  });

  testWidgets('whole-card taps and directional swipes leave scrolling safe', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 500);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final catalog = (await tester.runAsync(PrayerCatalog.load))!;
    final now = sarajevoTime(DateTime.utc(2026, 11, 28, 5));
    final times = catalog.izTimes(catalog.city(77), now);
    final labels = catalog.labels(true);
    final enabled = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => PrayerTimetableView(
              times: times,
              city: 'Sarajevo',
              now: now,
              interval: null,
              countdownFallback: null,
              labels: labels,
              onToggleFullscreen: () {},
              reminderSelections: enabled,
              onToggleReminder: (kind, reminder) => setState(() {
                final key = reminder.key(kind);
                if (!enabled.remove(key)) enabled.add(key);
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byType(PrayerReminderCard).first;
    final heading = '${labels.prayer(times.first)} · Obavijesti';
    final open = find.bySemanticsLabel(heading);
    final back = find.text('U vrijeme');
    final bells = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('prayer-reminder-bells')),
    );
    final bounds = tester.getRect(card);
    final motion = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('prayer-reminder-slide')),
    );

    for (final location in <Offset Function()>[
      () => tester.getTopLeft(card) + const Offset(3, 3),
      () => tester.getCenter(find.text(labels.prayer(times.first))),
      () => tester.getCenter(find.text(times.first.time)),
      () => tester.getCenter(
        find.descendant(of: card, matching: find.byType(Image)).first,
      ),
    ]) {
      await tester.tapAt(location());
      await tester.pumpAndSettle();
      expect(back, findsNothing);
      expect(tester.getRect(card), bounds);
    }
    await tester.tap(bells);
    await tester.pumpAndSettle();
    expect(back, findsOneWidget);
    expect(tester.getRect(card), bounds);
    await tester.tap(bells);
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    await tester.drag(card, const Offset(-100, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      tester.widget<Transform>(motion).transform.entry(0, 3),
      lessThan(0),
    );
    expect(tester.getRect(card), bounds);
    await tester.pumpAndSettle();
    expect(back, findsOneWidget);
    expect(tester.getRect(bells).left, lessThan(bounds.center.dx));
    expect(
      tester.getRect(back).left,
      greaterThanOrEqualTo(tester.getRect(bells).right - 1),
    );
    final seam = find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('prayer-reminder-seam')),
    );
    final stackBell = find.descendant(
      of: bells,
      matching: find.byType(PrayerReminderBell),
    );
    expect(
      tester.getRect(seam).left,
      greaterThanOrEqualTo(tester.getRect(stackBell.first).right - .5),
    );
    final openBell = tester.getRect(stackBell.first);
    expect(
      tester.getRect(seam).left - openBell.right,
      closeTo(openBell.left - bounds.left, 2),
    );
    expect(
      tester.widget<Transform>(motion).transform.entry(0, 3),
      closeTo(-bounds.width, 2),
    );

    await tester.drag(card, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    final rightward = await tester.startGesture(tester.getCenter(card));
    await rightward.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(
      tester.widget<Transform>(motion).transform.entry(0, 3),
      closeTo(0, 2),
    );
    await rightward.up();
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    await tester.drag(card, const Offset(-25, 0));
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    final cancelled = await tester.startGesture(tester.getCenter(bells));
    await cancelled.moveBy(const Offset(-90, 0));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(back, findsNothing);

    Future<void> holdAt(Offset location) async {
      final touch = await tester.startGesture(location);
      await tester.pump(const Duration(milliseconds: 650));
      await touch.up(timeStamp: const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
    }

    await holdAt(tester.getCenter(card));
    expect(back, findsNothing);
    expect(open, findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final option = find.bySemanticsLabel('U vrijeme');
    await holdAt(tester.getCenter(option));
    expect(enabled, isEmpty);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(enabled, {'fajr.0'});
    await tester.drag(bells, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(enabled, {'fajr.0'});
    expect(back, findsNothing);

    final scroll = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const PageStorageKey('regular-prayer-timetable')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    for (final delta in [const Offset(0, -120), const Offset(24, -140)]) {
      await tester.drag(card, delta);
      await tester.pumpAndSettle();
      expect(scroll.pixels, greaterThan(0));
      expect(back, findsNothing);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
    }

    final heldScroll = await tester.startGesture(tester.getCenter(card));
    await tester.pump(const Duration(milliseconds: 650));
    await heldScroll.moveBy(
      const Offset(0, -70),
      timeStamp: const Duration(milliseconds: 700),
    );
    await heldScroll.moveBy(
      const Offset(0, -70),
      timeStamp: const Duration(milliseconds: 750),
    );
    await heldScroll.up(timeStamp: const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(scroll.pixels, greaterThan(0));
    expect(back, findsNothing);
    expect(enabled, {'fajr.0'});
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('reminder card flips in place on a narrow timetable', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final catalog = (await tester.runAsync(() async {
      await (FontLoader('Vaktija Sans')
            ..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))
            ..addFont(rootBundle.load('assets/fonts/vaktija-sans-600.ttf')))
          .load();
      return PrayerCatalog.load();
    }))!;
    final now = sarajevoTime(DateTime.utc(2026, 11, 28, 5));
    final times = catalog
        .izTimes(catalog.city(77), now)
        .where(
          (time) =>
              time.kind == PrayerKind.fajr || time.kind == PrayerKind.sunrise,
        )
        .toList();
    final enabled = <String>{};
    final semantics = tester.ensureSemantics();
    var showReminders = false;
    late StateSetter updateTimetable;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Vaktija Sans'),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              updateTimetable = setState;
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: PrayerTimetableView(
                  times: times,
                  city: 'Sarajevo',
                  now: now,
                  interval: null,
                  countdownFallback: null,
                  labels: catalog.labels(true),
                  onToggleFullscreen: () {},
                  reminderSelections: enabled,
                  onToggleReminder: showReminders
                      ? (kind, reminder) =>
                            setState(() => enabled.add(reminder.key(kind)))
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sunrise = find.text('Izlazak sunca');
    final originalBounds = tester.getRect(
      find.widgetWithText(Container, 'Zora (sabah)').first,
    );
    final clock = find.text(times.first.time);
    final originalClock = tester.getRect(clock);
    final sunrisePosition = tester.getTopLeft(sunrise);
    updateTimetable(() => showReminders = true);
    await tester.pumpAndSettle();

    final card = find.byType(PrayerReminderCard).first;
    final open = find.bySemanticsLabel('Zora (sabah) · Obavijesti');
    final prayerName = find.text('Zora (sabah)');
    final clockRect = tester.getRect(clock);
    expect(tester.getRect(card), originalBounds);
    expect(clockRect.right, lessThan(originalClock.right));
    expect(tester.getTopLeft(sunrise), sunrisePosition);
    final frontBells = find.descendant(
      of: open,
      matching: find.byType(PrayerReminderBell),
    );
    expect(frontBells, findsNWidgets(3));
    final slot = tester.getRect(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('prayer-reminder-bells')),
      ),
    );
    expect(slot.height, greaterThan(slot.width));
    final bellRects = [
      for (final image in frontBells.evaluate())
        tester.getRect(find.byWidget(image.widget)),
    ]..sort((a, b) => a.top.compareTo(b.top));
    expect(bellRects[1].top, greaterThan(bellRects[0].bottom));
    expect(bellRects[2].top, greaterThan(bellRects[1].bottom));
    for (final bell in bellRects) {
      expect(bell.overlaps(tester.getRect(prayerName)), isFalse);
      expect(bell.left, greaterThanOrEqualTo(clockRect.right));
    }
    final seam = tester.getRect(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('prayer-reminder-seam')),
      ),
    );
    expect(seam.width, 1);
    expect(seam.left, greaterThanOrEqualTo(clockRect.right));
    expect(seam.right, lessThanOrEqualTo(bellRects.first.left));
    await tester.tapAt(tester.getBottomLeft(card) + const Offset(2, -2));
    await tester.pumpAndSettle();
    expect(find.text('10 min prije'), findsNothing);
    await tester.tap(open);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getRect(card), originalBounds);
    expect(tester.getTopLeft(sunrise), sunrisePosition);
    await tester.pumpAndSettle();
    expect(tester.getRect(card), originalBounds);
    expect(tester.getTopLeft(sunrise), sunrisePosition);
    expect(find.text('10 min prije'), findsOneWidget);

    final option = find.bySemanticsLabel('10 min prije');
    final bellMotion = find.descendant(
      of: option,
      matching: find.byType(Transform),
    );
    expect(
      tester.getSemantics(option).getSemanticsData().flagsCollection.isToggled,
      Tristate.isFalse,
    );
    await tester.tap(option);
    await tester.pump();
    expect(enabled, {'fajr.10'});
    expect(
      tester.getSemantics(option).getSemanticsData().flagsCollection.isToggled,
      Tristate.isTrue,
    );
    await tester.pump(const Duration(milliseconds: 45));
    expect(
      tester.widget<Transform>(bellMotion).transform.entry(1, 0),
      isNot(0),
    );
    final artwork = find.descendant(of: option, matching: find.byType(Image));
    expect(artwork, findsOneWidget);
    expect(
      (tester.widget<Image>(artwork).image as AssetImage).assetName,
      endsWith('ringing-bell-on.png'),
    );
    expect(tester.getRect(card), originalBounds);
    await tester.pump(const Duration(milliseconds: 125));
    expect(
      tester.widget<Transform>(bellMotion).transform.entry(1, 0),
      closeTo(0, .0001),
    );
    await tester.tap(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('prayer-reminder-bells')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSemantics(open).getSemanticsData().value, '1/3');
    expect(tester.getRect(card), originalBounds);

    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.tap(sunrise);
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(open));
    await mouse.down(tester.getCenter(open));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(option, findsOneWidget);
    await mouse.moveTo(tester.getCenter(sunrise));
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}

class _SlowReminders extends PrayerReminders {
  _SlowReminders(super.preferences);

  final permission = Completer<ReminderPermission>();
  final writes = <Set<String>>[];
  final pending = <Completer<void>>[];

  @override
  Future<ReminderPermission> checkPermission({bool alarm = false}) async =>
      ReminderPermission.notifications;

  @override
  Future<ReminderPermission> requestPermission({bool alarm = false}) =>
      permission.future;

  @override
  Future<void> save(
    PrayerCity city,
    PrayerMethod method,
    PrayerLabels labels,
    Set<String> selection, {
    bool refresh = false,
  }) async {
    writes.add(selection);
    final completion = Completer<void>();
    pending.add(completion);
    await completion.future;
    enabled = selection;
  }
}
