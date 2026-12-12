import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/app/app_shell.dart';
import 'package:vaktija/features/calendar/calendar_page.dart';
import 'package:vaktija/features/calendar/occasions.dart';
import 'package:vaktija/app/mobile_header.dart';
import 'package:vaktija/features/notifications/notifications_page.dart';
import 'package:vaktija/features/notifications/timetable_notification_switch.dart';
import 'package:vaktija/features/settings/settings_page.dart';
import 'package:vaktija/features/widgets/widgets_page.dart';
import 'package:vaktija/features/prayer_times/prayer_page.dart';
import 'package:vaktija/features/prayer_times/prayer_controls.dart';
import 'package:vaktija/features/prayer_times/prayer_reminder_controller.dart';
import 'package:vaktija/features/prayer_times/prayer_reminders.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/prayer_widgets.dart';
import 'package:vaktija/features/prayer_times/prayer_timetable_view.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home reminder pills confirm saved changes only', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final repository = (await tester.runAsync(() async {
      for (final file in ['vaktija-sans-400.ttf', 'vaktija-sans-600.ttf']) {
        await (FontLoader(
          'Vaktija Sans',
        )..addFont(rootBundle.load('assets/fonts/$file'))).load();
      }
      // Android supplies Roboto; use bundled font metrics in widget tests.
      await (FontLoader(
        'Roboto',
      )..addFont(rootBundle.load('assets/fonts/vaktija-sans-400.ttf'))).load();
      SharedPreferences.setMockInitialValues({});
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
        clock: () => DateTime.utc(2026, 12, 11, 12),
      );
    }))!;
    final backend = _MemoryReminders(repository.preferences);
    final controller = PrayerReminderController(
      repository,
      city: repository.catalog.city(77),
      method: PrayerMethod.iz,
      labels: repository.catalog.labels(true),
      reminders: backend,
    );
    addTearDown(controller.dispose);
    var active = true;
    Future<void> show({
      bool bosnian = true,
      double scale = 1,
      bool dark = false,
    }) async {
      controller.updateConfiguration(
        controller.city,
        controller.method,
        repository.catalog.labels(bosnian),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
            fontFamily: 'Vaktija Sans',
          ),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 780),
                textScaler: TextScaler.linear(scale),
              ),
              child: PrayerPage(
                repository: repository,
                city: controller.city,
                method: controller.method,
                labels: controller.labels,
                reminderController: controller,
                active: active,
                onEnterFullscreen: () {},
                onExitFullscreen: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final pill = find.byKey(const ValueKey('home-reminder-confirmation'));
    void toggle(PrayerKind kind, PrayerReminder reminder) => tester
        .widget<PrayerTimetableView>(find.byType(PrayerTimetableView))
        .onToggleReminder!(kind, reminder);
    await show();
    backend.saveGate = Completer<void>();
    toggle(PrayerKind.asr, PrayerReminder.tenBefore);
    await tester.pumpAndSettle();
    expect(pill, findsNothing);
    expect(controller.selection, contains('asr.10'));
    expect(backend.enabled, isEmpty);
    backend.saveGate!.complete();
    await tester.pumpAndSettle();
    backend.saveGate = null;
    expect(
      find.text('Podsjetnik za ikindiju 10 minuta prije uključen.'),
      findsOneWidget,
    );
    final material = tester.widget<Material>(pill);
    expect(material.color, const Color(0xff6c6c64));
    expect(material.shape, isA<StadiumBorder>());
    expect(tester.getSize(pill).width, lessThanOrEqualTo(288));
    expect(tester.getSize(pill).height, inInclusiveRange(44, 60));
    expect(tester.getBottomLeft(pill).dy, 780 - 88);

    for (final bosnian in [true, false]) {
      await show(bosnian: bosnian, scale: 2, dark: !bosnian);
      for (final reminder in PrayerReminder.values) {
        for (final enabled in [true, false]) {
          // Start each check with the opposite selection.
          if (controller.selection.contains(reminder.key(PrayerKind.asr)) ==
              enabled) {
            await controller.toggle(PrayerKind.asr, reminder);
            await tester.pumpAndSettle();
          }
          toggle(PrayerKind.asr, reminder);
          await tester.pumpAndSettle();
          final timing = reminder == PrayerReminder.onTime
              ? (bosnian ? 'u vrijeme namaza' : 'at prayer time')
              : '${reminder.minutes} ${bosnian ? 'minuta prije' : 'minutes before'}';
          final message = bosnian
              ? 'Podsjetnik za ikindiju $timing ${enabled ? 'uključen' : 'isključen'}.'
              : 'Reminder for Asr $timing turned ${enabled ? 'on' : 'off'}.';
          expect(find.text(message), findsOneWidget);
          expect(pill, findsOneWidget);
          expect(
            tester.widget<Material>(pill).color,
            bosnian ? const Color(0xff6c6c64) : const Color(0xff1d2c29),
          );
          expect(tester.takeException(), isNull);
        }
      }
    }
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(pill, findsNothing);

    await show();
    for (final (kind, name, timing) in [
      (PrayerKind.fajr, 'sabah', 'u vrijeme namaza'),
      (PrayerKind.sunrise, 'izlazak sunca', 'u zakazano vrijeme'),
      (PrayerKind.dhuhr, 'džumu', 'u vrijeme namaza'),
      (PrayerKind.maghrib, 'akšam', 'u vrijeme namaza'),
      (PrayerKind.isha, 'jaciju', 'u vrijeme namaza'),
      (PrayerKind.midnight, 'polovinu noći', 'u zakazano vrijeme'),
      (PrayerKind.lastthird, 'zadnju trećinu noći', 'u zakazano vrijeme'),
    ]) {
      toggle(kind, PrayerReminder.onTime);
      await tester.pumpAndSettle();
      expect(
        find.text('Podsjetnik za $name $timing uključen.'),
        findsOneWidget,
      );
      expect(pill, findsOneWidget);
    }

    // Rapid taps during a save report only the final saved choice.
    backend.saveGate = Completer<void>();
    toggle(PrayerKind.asr, PrayerReminder.tenBefore);
    await tester.pumpAndSettle();
    toggle(PrayerKind.asr, PrayerReminder.tenBefore);
    await tester.pumpAndSettle();
    expect(pill, findsNothing);
    backend.saveGate!.complete();
    await tester.pumpAndSettle();
    backend.saveGate = null;
    expect(
      find.text('Podsjetnik za ikindiju 10 minuta prije isključen.'),
      findsOneWidget,
    );

    backend.failNextSave = true;
    toggle(PrayerKind.asr, PrayerReminder.tenBefore);
    await tester.pumpAndSettle();
    expect(pill, findsNothing);
    expect(controller.selection, isNot(contains('asr.10')));
    expect(find.text('Nije moguće sačuvati obavijest.'), findsOneWidget);

    for (final permission in [
      ReminderPermission.notifications,
      ReminderPermission.exactAlarms,
    ]) {
      backend.permission = permission;
      await controller.checkStatus();
      toggle(PrayerKind.asr, PrayerReminder.tenBefore);
      await tester.pumpAndSettle();
      expect(pill, findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      ScaffoldMessenger.of(
        tester.element(find.byType(PrayerPage)),
      ).removeCurrentSnackBar();
    }
    backend.permission = ReminderPermission.granted;
    await controller.checkStatus();

    // The real countdown bells use the same confirmation path.
    await tester.tap(find.byTooltip('10 min prije'));
    await tester.pumpAndSettle();
    expect(pill, findsOneWidget);
    final view = tester.widget<PrayerTimetableView>(
      find.byType(PrayerTimetableView),
    );
    view.onToggleRemindersPaused!();
    await tester.pumpAndSettle();
    expect(pill, findsNothing);

    backend.saveGate = Completer<void>();
    toggle(PrayerKind.asr, PrayerReminder.tenBefore);
    await tester.pumpAndSettle();
    active = false;
    await show();
    backend.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(pill, findsNothing);
    active = true;
    await show();
    expect(pill, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'notification options appear only in enabled Settings and retain choices',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);
      addTearDown(tester.view.reset);
      final repository = (await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        return PrayerRepository(
          await PrayerCatalog.load(),
          await SharedPreferences.getInstance(),
        );
      }))!;
      final widgets = _MemoryWidgets(repository);
      final controller = PrayerReminderController(
        repository,
        city: repository.catalog.city(77),
        method: PrayerMethod.iz,
        labels: repository.catalog.labels(true),
        reminders: _MemoryReminders(repository.preferences),
        widgets: widgets,
      );
      addTearDown(controller.dispose);
      Future<void> show({
        bool options = true,
        bool reduceMotion = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  textScaler: const TextScaler.linear(1.4),
                  disableAnimations: reduceMotion,
                ),
                child: SingleChildScrollView(
                  child: TimetableNotificationSwitch(
                    controller: controller,
                    showOptions: options,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder option(TimetableNotificationOption value) => find
          .descendant(
            of: find.byKey(ValueKey('timetable-option-${value.name}')),
            matching: find.byType(SwitchListTile),
          )
          .first;
      final mainSwitch = find
          .descendant(
            of: find.byKey(const ValueKey('timetable-notification')),
            matching: find.byType(SwitchListTile),
          )
          .first;
      await show();
      expect(find.byType(SwitchListTile), findsOneWidget);
      await tester.tap(mainSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final expandingHeight = tester
          .getSize(find.byType(AnimatedSize).first)
          .height;
      await tester.pumpAndSettle();
      expect(expandingHeight, greaterThan(0));
      expect(
        expandingHeight,
        lessThan(tester.getSize(find.byType(AnimatedSize).first).height),
      );
      expect(find.byType(SwitchListTile), findsNWidgets(4));
      expect(find.text('Istakni trenutni namaz'), findsOneWidget);
      expect(find.text('Istakni sljedeći namaz'), findsOneWidget);
      expect(find.text('Uključi noćna vremena'), findsOneWidget);
      final optionStyle = tester
          .widget<Text>(find.text('Istakni trenutni namaz'))
          .style!;
      expect(optionStyle.fontSize, 15);
      expect(optionStyle.fontWeight, FontWeight.w400);
      for (final value in TimetableNotificationOption.values) {
        expect(tester.widget<SwitchListTile>(option(value)).value, isFalse);
      }
      expect(find.text('Sistem'), findsNothing);
      for (final value in [
        TimetableNotificationOption.highlightCurrent,
        TimetableNotificationOption.highlightNext,
      ]) {
        await tester.tap(option(value));
        await tester.pumpAndSettle();
      }
      expect(find.text('Sistem'), findsNWidgets(2));
      expect(find.text('Žuta'), findsNWidgets(2));
      final currentPicker = find.byKey(
        const ValueKey('timetable-colors-highlightCurrent'),
      );
      expect(
        tester
            .widget<SwitchListTile>(
              option(TimetableNotificationOption.highlightCurrent),
            )
            .contentPadding,
        EdgeInsets.zero,
      );
      expect(
        tester.getTopLeft(currentPicker).dy,
        tester
            .getBottomLeft(option(TimetableNotificationOption.highlightCurrent))
            .dy,
      );
      expect(
        tester.getTopLeft(option(TimetableNotificationOption.highlightNext)).dy,
        tester.getBottomLeft(currentPicker).dy,
      );
      Finder colorControl(String option, String control) => find.descendant(
        of: find.byKey(ValueKey('timetable-colors-$option')),
        matching: find.byKey(ValueKey(control)),
      );
      final blueRing = colorControl('highlightCurrent', 'color-ring-1');
      final ring = tester.widget<Container>(blueRing);
      final ringDecoration = ring.decoration! as BoxDecoration;
      expect(ringDecoration.color, isNull);
      expect(ringDecoration.shape, BoxShape.circle);
      expect((ringDecoration.border! as Border).top.width, 28 * .24);
      expect(
        (ringDecoration.border! as Border).top.color,
        const Color(0xff377aff),
      );
      expect(tester.getSize(blueRing), const Size(28, 28));
      final currentRed = colorControl('highlightCurrent', 'color-option-4');
      final nextBlue = colorControl('highlightNext', 'color-option-1');
      await tester.tap(currentRed);
      await tester.pumpAndSettle();
      expect(
        controller.timetableNotificationColors[TimetableNotificationOption
            .highlightCurrent],
        TimetableHighlightColor.red,
      );
      expect(
        widgets.colors[TimetableNotificationOption.highlightCurrent],
        TimetableHighlightColor.red,
      );
      widgets.failNext = true;
      await tester.tap(nextBlue);
      await tester.pumpAndSettle();
      expect(
        controller.timetableNotificationColors[TimetableNotificationOption
            .highlightNext],
        TimetableHighlightColor.green,
      );
      for (final value in TimetableNotificationOption.values) {
        final wasEnabled =
            value != TimetableNotificationOption.includeNightTimes;
        expect(tester.widget<SwitchListTile>(option(value)).value, wasEnabled);
        final colorHeight =
            value == TimetableNotificationOption.highlightCurrent
            ? tester.getSize(find.byType(AnimatedSize).at(1)).height
            : null;
        await tester.tap(option(value));
        if (colorHeight != null) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 90));
          final collapsingHeight = tester
              .getSize(find.byType(AnimatedSize).at(1))
              .height;
          expect(collapsingHeight, greaterThan(0));
          expect(collapsingHeight, lessThan(colorHeight));
        }
        await tester.pumpAndSettle();
        expect(controller.timetableNotificationOptions[value], !wasEnabled);
        expect(widgets.options[value], !wasEnabled);
      }
      widgets.failNext = true;
      await tester.tap(option(TimetableNotificationOption.highlightCurrent));
      await tester.pumpAndSettle();
      expect(
        controller.timetableNotificationOptions[TimetableNotificationOption
            .highlightCurrent],
        isFalse,
      );
      expect(currentRed, findsNothing);
      expect(find.text('Nije moguće sačuvati postavku.'), findsOneWidget);
      await tester.tap(mainSwitch);
      await tester.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsOneWidget);
      await tester.tap(mainSwitch);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              option(TimetableNotificationOption.includeNightTimes),
            )
            .value,
        isTrue,
      );
      await show(options: false);
      expect(
        controller.timetableNotificationColors[TimetableNotificationOption
            .highlightCurrent],
        TimetableHighlightColor.red,
      );
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(tester.takeException(), isNull);
      await show(reduceMotion: true);
      expect(find.byType(AnimatedSize), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'timetable switch respects permissions, survives failures and ignores reminder pause',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
      );
      final backend = _MemoryReminders(repository.preferences);
      final widgets = _MemoryWidgets(repository);
      final controller = PrayerReminderController(
        repository,
        city: repository.catalog.city(77),
        method: PrayerMethod.iz,
        labels: repository.catalog.labels(false),
        reminders: backend,
        widgets: widgets,
      );
      addTearDown(controller.dispose);
      expect(controller.timetableNotification, isFalse);
      for (final permission in [
        ReminderPermission.notifications,
        ReminderPermission.exactAlarms,
      ]) {
        backend.timetablePermission = permission;
        expect(await controller.setTimetableNotification(true), permission);
        expect(controller.timetableNotification, isFalse);
        expect(widgets.enabled, isFalse);
      }
      backend.timetablePermission = ReminderPermission.granted;
      expect(
        await controller.setTimetableNotification(true),
        ReminderPermission.granted,
      );
      expect(controller.timetableNotification, isTrue);
      expect(widgets.enabled, isTrue);
      controller.setPaused(true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.paused, isTrue);
      expect(controller.timetableNotification, isTrue);
      widgets.failNext = true;
      await expectLater(
        controller.setTimetableNotification(false),
        throwsStateError,
      );
      expect(controller.timetableNotification, isTrue);
      expect(controller.savingTimetableNotification, isFalse);
      backend.timetablePermission = ReminderPermission.notifications;
      expect(
        await controller.setTimetableNotification(false),
        ReminderPermission.granted,
      );
      expect(controller.timetableNotification, isFalse);
      expect(widgets.enabled, isFalse);
    },
  );

  testWidgets(
    'menu keeps Widgets right of Notifications and opens both screens',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      const widgetsChannel = MethodChannel('vaktija/widgets');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        widgetsChannel,
        (_) async => <String, dynamic>{},
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          widgetsChannel,
          null,
        ),
      );
      final repository = (await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({
          'method': 'iz',
          'language': 'en',
        });
        return PrayerRepository(
          await PrayerCatalog.load(),
          await SharedPreferences.getInstance(),
        );
      }))!;
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(repository: repository, onThemeChanged: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      final dua = tester.getCenter(find.text('DUAS'));
      final dhikr = tester.getCenter(find.text('DHIKR'));
      final qibla = tester.getCenter(find.text('QIBLA'));
      final calendar = tester.getCenter(find.text('CALENDAR'));
      final notifications = tester.getCenter(find.text('NOTIFICATIONS'));
      final widgets = tester.getCenter(find.text('WIDGETS'));
      final settings = tester.getRect(find.byTooltip('Settings'));
      expect(dua.dy, dhikr.dy);
      expect(dua.dy, closeTo(calendar.dy, .01));
      expect(calendar.dx, greaterThan(dhikr.dx));
      expect(notifications.dy, greaterThan(dua.dy));
      expect(notifications.dy, closeTo(widgets.dy, .01));
      expect(widgets.dy, closeTo(qibla.dy, .01));
      expect(widgets.dx, greaterThan(notifications.dx));
      expect(settings.center.dy, lessThan(dua.dy));
      expect(settings.width, 48);
      expect(settings.height, 48);
      expect(find.text('SETTINGS'), findsNothing);
      await tester.tap(find.text('NOTIFICATIONS'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsPage), findsOneWidget);
      expect(find.byType(MobileHeader), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsPage), findsNothing);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WIDGETS'));
      await tester.pumpAndSettle();
      expect(find.byType(WidgetsPage), findsOneWidget);
      expect(find.byType(MobileHeader), findsOneWidget);
      await tester.tap(find.byTooltip('Back to prayer times'));
      await tester.pumpAndSettle();
      expect(find.byType(WidgetsPage), findsNothing);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Settings'));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Adjust Vaktija.'), findsOneWidget);
      expect(find.text('Clock format'), findsOneWidget);
      expect(find.text('Pause all reminders'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('timetable-notification')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('intro-animation')),
        100,
      );
      expect(find.text('Opening animation'), findsOneWidget);
      final intro = find.byKey(const ValueKey('intro-animation'));
      await tester.ensureVisible(intro);
      await tester.tap(intro);
      await tester.pumpAndSettle();
      expect(repository.preferences.getBool('intro'), isFalse);
      await tester.tap(intro);
      await tester.pumpAndSettle();
      expect(repository.preferences.getBool('intro'), isTrue);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('clock-12')),
        -100,
      );
      await tester.tap(find.byKey(const ValueKey('clock-12')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to prayer times'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.textContaining(RegExp(r'\d{1,2}:\d{2} [AP]M')), findsWidgets);
      expect(tester.takeException(), isNull);
      PrayerReminders.openCalendarPayload(
        'calendar.test|calendar.qadr.onDate|123|2027-03-07',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<CalendarPage>(find.byType(CalendarPage)).initialDate,
        DateTime(2027, 3, 7),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('prayer, notifications and calendar share selections and pause', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 832);
    addTearDown(tester.view.reset);
    final repository = (await tester.runAsync(() async {
      for (final file in ['vaktija-sans-400.ttf', 'vaktija-sans-600.ttf']) {
        await (FontLoader(
          'Vaktija Sans',
        )..addFont(rootBundle.load('assets/fonts/$file'))).load();
      }
      SharedPreferences.setMockInitialValues({});
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
        clock: () => DateTime.utc(2026, 11, 29, 0),
      );
    }))!;
    final backend = _MemoryReminders(repository.preferences);
    final controller = PrayerReminderController(
      repository,
      city: repository.catalog.city(77),
      method: PrayerMethod.iz,
      labels: repository.catalog.labels(false),
      reminders: backend,
    );
    addTearDown(controller.dispose);
    final occasions = OccasionRepository(
      repository.preferences,
      get: (_) async => throw StateError('offline'),
    );
    addTearDown(occasions.dispose);
    var index = 1;
    var fullscreen = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Vaktija Sans'),
        home: StatefulBuilder(
          builder: (context, changePage) => Scaffold(
            body: IndexedStack(
              index: index,
              children: [
                Column(
                  children: [
                    if (!fullscreen)
                      ListenableBuilder(
                        listenable: controller,
                        builder: (context, _) => PrayerControls(
                          labels: controller.labels,
                          paused: controller.paused,
                          onPause: () =>
                              controller.setPaused(!controller.paused),
                          onFullscreen: () =>
                              changePage(() => fullscreen = true),
                        ),
                      ),
                    Expanded(
                      child: PrayerPage(
                        repository: repository,
                        city: controller.city,
                        method: controller.method,
                        labels: controller.labels,
                        reminderController: controller,
                        fullscreen: fullscreen,
                        onEnterFullscreen: () =>
                            changePage(() => fullscreen = true),
                        onExitFullscreen: () =>
                            changePage(() => fullscreen = false),
                      ),
                    ),
                  ],
                ),
                NotificationsPage(
                  hour12: true,
                  header: const SizedBox(height: 48),
                  controller: controller,
                  onBack: () => changePage(() => index = 0),
                ),
                CalendarPage(
                  header: const SizedBox.shrink(),
                  repository: repository,
                  reminderController: controller,
                  city: controller.city,
                  method: controller.method,
                  labels: controller.labels,
                  hour12: true,
                  occasions: occasions,
                  onBack: () => changePage(() => index = 0),
                ),
              ],
            ),
            bottomNavigationBar: Wrap(
              children: [
                TextButton(
                  onPressed: () => changePage(() => index = 0),
                  child: const Text('Home tab'),
                ),
                TextButton(
                  onPressed: () => changePage(() => index = 1),
                  child: const Text('Notifications tab'),
                ),
                TextButton(
                  onPressed: () => changePage(() => index = 2),
                  child: const Text('Calendar tab'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ten = find.byKey(const ValueKey('notification-fajr-10'));
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('timetable-notification')))
          .dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('pause-reminders'))).dy,
      ),
    );
    expect(find.text('Vaktija in notifications'), findsOneWidget);
    expect(
      find.text('Prayer times and countdown, without sound.'),
      findsNothing,
    );
    await tester.ensureVisible(ten);
    await tester.tapAt(tester.getRect(ten).topLeft + const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(backend.enabled, {'fajr.10'});
    await tester.tap(find.text('Home tab'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PrayerTimetableView>(find.byType(PrayerTimetableView))
          .reminderSelections,
      {'fajr.10'},
    );
    final homePause = find.byKey(const ValueKey('home-pause-reminders'));
    final countdown = find.byKey(const ValueKey('prayer-countdown'));
    final originalSize = tester.getSize(countdown);
    await tester.tap(homePause);
    await tester.pumpAndSettle();
    expect(backend.paused, isTrue);
    expect(backend.enabled, {'fajr.10'});
    expect(find.text('PAUSED'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('PAUSED'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.descendant(
              of: find.byKey(
                const ValueKey('pause-reminders'),
                skipOffstage: false,
              ),
              matching: find.byType(Switch, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .value,
      isTrue,
    );
    await tester.tap(homePause);
    await tester.pumpAndSettle();
    expect(backend.paused, isFalse);
    expect(find.text('UNPAUSED'), findsOneWidget);
    expect(tester.getSize(countdown), originalSize);
    await tester.tap(find.byTooltip(controller.labels.enterFullscreen));
    await tester.pumpAndSettle();
    expect(find.text('REMINDERS'), findsNothing);
    expect(find.byTooltip(controller.labels.exitFullscreen), findsOneWidget);
    await tester.tap(homePause);
    await tester.pumpAndSettle();
    expect(backend.paused, isTrue);
    await tester.tap(homePause);
    await tester.pumpAndSettle();
    expect(backend.paused, isFalse);
    await tester.tap(find.byTooltip(controller.labels.exitFullscreen));
    await tester.pumpAndSettle();
    expect(find.text('UNPAUSED'), findsOneWidget);
    backend.failNextPause = true;
    await tester.tap(homePause);
    await tester.pumpAndSettle();
    expect(controller.paused, isFalse);
    expect(find.text('Could not save the reminder.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Could not save the reminder.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await controller.toggle(PrayerKind.fajr, PrayerReminder.onTime);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifications tab'));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(ten).getSemanticsData().flagsCollection.isToggled,
      Tristate.isTrue,
    );
    final atTime = find.byKey(const ValueKey('notification-fajr-0'));
    expect(
      tester.getSemantics(atTime).getSemanticsData().flagsCollection.isToggled,
      Tristate.isTrue,
    );

    final pause = find.byKey(const ValueKey('pause-reminders'));
    final scroll = find
        .descendant(
          of: find.byType(NotificationsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.ensureVisible(pause);
    await tester.tap(find.text('Pause all reminders'));
    await tester.pumpAndSettle();
    expect(backend.paused, isTrue);
    expect(backend.enabled, {'fajr.0', 'fajr.10'});
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('System default'), findsOneWidget);
    expect(find.text('Vibration on'), findsOneWidget);
    expect(find.byTooltip('Change sound and vibration'), findsOneWidget);
    await tester.tap(find.text('System default'));
    await tester.pumpAndSettle();
    expect(backend.soundOpened, isTrue);
    expect(find.text('Daily timetable'), findsNothing);
    expect(find.text('Send test now'), findsNothing);
    expect(tester.takeException(), isNull);
    final calendarBell = find.byKey(
      const ValueKey('calendar.ramadan.dayBefore'),
    );
    await tester.scrollUntilVisible(calendarBell, 250, scrollable: scroll);
    await tester.ensureVisible(calendarBell);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: calendarBell, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('calendar.ramadan.onDate')),
        matching: find.text('1'),
      ),
      findsNothing,
    );
    await tester.tap(calendarBell);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: calendarBell, matching: find.text('Z')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('calendar.ramadan.onDate')),
        matching: find.text('Z'),
      ),
      findsNothing,
    );
    expect(find.textContaining('Day before at 8:00 AM'), findsOneWidget);
    expect(find.textContaining('On date at 12:00 AM'), findsOneWidget);
    expect(backend.enabled, contains('calendar.ramadan.dayBefore'));
    expect(backend.paused, isTrue);
    expect(
      tester
          .getSemantics(calendarBell)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isTrue,
    );
    await tester.tap(find.text('Calendar tab'));
    await tester.pumpAndSettle();
    expect(find.text('CALENDAR REMINDERS'), findsOneWidget);
    await tester.ensureVisible(calendarBell);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(calendarBell)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isTrue,
    );
    expect(
      find.descendant(of: calendarBell, matching: find.text('Z')),
      findsOneWidget,
    );
    await tester.tap(calendarBell);
    await tester.pumpAndSettle();
    expect(backend.enabled, isNot(contains('calendar.ramadan.dayBefore')));
    final onDate = find.byKey(const ValueKey('calendar.ramadan.onDate'));
    await tester.tap(onDate);
    await tester.pumpAndSettle();
    expect(backend.enabled, contains('calendar.ramadan.onDate'));
    expect(backend.paused, isTrue);
    expect(find.textContaining('Day before at 8:00 AM'), findsOneWidget);
    await tester.tap(find.text('Notifications tab'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(calendarBell);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(calendarBell)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isFalse,
    );
    expect(
      tester.getSemantics(onDate).getSemanticsData().flagsCollection.isToggled,
      Tristate.isTrue,
    );
    final whiteBefore = find.byKey(
      const ValueKey('calendar.whiteDays.dayBefore'),
    );
    final whiteOnDate = find.byKey(const ValueKey('calendar.whiteDays.onDate'));
    await tester.ensureVisible(whiteBefore);
    await tester.pumpAndSettle();
    expect(find.text('White Days'), findsOneWidget);
    expect(
      tester
          .getSemantics(whiteBefore)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isFalse,
    );
    expect(
      tester
          .getSemantics(whiteOnDate)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isFalse,
    );
    await tester.tap(whiteBefore);
    await tester.pumpAndSettle();
    expect(backend.enabled, contains('calendar.whiteDays.dayBefore'));
    expect(backend.enabled, isNot(contains('calendar.whiteDays.onDate')));
    await tester.tap(find.text('Calendar tab'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(whiteBefore);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(whiteBefore)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isTrue,
    );
    await tester.tap(whiteOnDate);
    await tester.pumpAndSettle();
    expect(
      backend.enabled,
      containsAll([
        'calendar.whiteDays.dayBefore',
        'calendar.whiteDays.onDate',
      ]),
    );
    await tester.tap(whiteBefore);
    await tester.pumpAndSettle();
    expect(backend.enabled, isNot(contains('calendar.whiteDays.dayBefore')));
    expect(backend.enabled, contains('calendar.whiteDays.onDate'));
    expect(backend.paused, isTrue);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings pause uses the reminder controller', (tester) async {
    final repository = (await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      return PrayerRepository(
        await PrayerCatalog.load(),
        await SharedPreferences.getInstance(),
      );
    }))!;
    final backend = _MemoryReminders(repository.preferences);
    final controller = PrayerReminderController(
      repository,
      city: repository.catalog.city(77),
      method: PrayerMethod.iz,
      labels: repository.catalog.labels(false),
      reminders: backend,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          header: const SizedBox.shrink(),
          labels: controller.labels,
          hour12: false,
          showIntro: true,
          onIntro: (_) {},
          onClock: (_) {},
          reminders: controller,
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('timetable-notification')))
          .dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('pause-reminders'))).dy,
      ),
    );
    expect(find.text('Vaktija in notifications'), findsOneWidget);
    expect(
      find.text('Prayer times and countdown, without sound.'),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('pause-reminders')));
    await tester.pumpAndSettle();
    expect(backend.paused, isTrue);
    expect(controller.paused, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _MemoryReminders extends PrayerReminders {
  _MemoryReminders(super.preferences);
  Completer<void>? saveGate;
  bool failNextSave = false;
  ReminderPermission permission = ReminderPermission.granted;
  bool _paused = false;
  bool soundOpened = false;
  bool failNextPause = false;
  ReminderPermission timetablePermission = ReminderPermission.granted;
  @override
  Future<ReminderPermission> requestTimetablePermission() async =>
      timetablePermission;
  @override
  bool get paused => _paused;
  @override
  Future<ReminderPermission> checkPermission() async => permission;
  @override
  Future<ReminderPermission> requestPermission() async => permission;
  @override
  Future<void> saveOptions({required bool paused}) async {
    if (failNextPause) {
      failNextPause = false;
      throw StateError('Could not save pause');
    }
    _paused = paused;
  }

  @override
  Future<void> save(
    PrayerCity city,
    PrayerMethod method,
    PrayerLabels labels,
    Set<String> selection, {
    bool refresh = false,
  }) async {
    await saveGate?.future;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('Could not save reminder');
    }
    enabled = {...selection};
  }

  @override
  Future<Map<String, dynamic>> soundSettings(PrayerLabels labels) async => {
    'name': 'System default',
    'enabled': true,
    'vibrates': true,
  };

  @override
  Future<bool> openSoundSettings(PrayerLabels labels) async {
    soundOpened = true;
    return true;
  }
}

class _MemoryWidgets extends PrayerWidgets {
  _MemoryWidgets(super.repository);
  bool enabled = false;
  bool failNext = false;
  final options = <TimetableNotificationOption, bool>{};
  final colors = <TimetableNotificationOption, TimetableHighlightColor>{};

  @override
  Future<void> setNotificationColor(
    TimetableNotificationOption option,
    TimetableHighlightColor color,
  ) async {
    if (failNext) {
      failNext = false;
      throw StateError('Notification color update failed');
    }
    colors[option] = color;
  }

  @override
  Future<void> setNotificationOption(
    TimetableNotificationOption option,
    bool value,
  ) async {
    if (failNext) {
      failNext = false;
      throw StateError('Notification option update failed');
    }
    options[option] = value;
  }

  @override
  Future<void> setNotificationEnabled(
    bool value,
    PrayerCity city,
    PrayerMethod? method,
    PrayerLabels labels,
  ) async {
    if (failNext) {
      failNext = false;
      throw StateError('Notification update failed');
    }
    enabled = value;
  }
}
