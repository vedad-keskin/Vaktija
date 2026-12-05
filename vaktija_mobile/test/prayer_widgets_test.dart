import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/prayer_widgets.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'notification refresh prepares the week without installed widgets',
    () async {
      const channel = MethodChannel('home_widget');
      final stored = <String, dynamic>{'vaktija.notification.enabled': true};
      final updates = <String>[];
      var failUpdate = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map?;
        switch (call.method) {
          case 'getWidgetData':
            return stored[args!['id']];
          case 'saveWidgetData':
            stored[args!['id'] as String] = args['data'];
            return true;
          case 'getInstalledWidgets':
            return <dynamic>[];
          case 'updateWidget':
            if (failUpdate) throw PlatformException(code: 'update_failed');
            updates.add(args!['qualifiedAndroidName'] as String);
            return true;
          default:
            throw StateError('Unexpected home widget call: ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      SharedPreferences.setMockInitialValues({});
      final catalog = await PrayerCatalog.load();
      final configuration = PrayerWidgetConfiguration(
        catalog.city(77),
        PrayerMethod.iz,
        true,
      );
      stored['vaktija.widgets.configuration'] = jsonEncode(
        configuration.toJson(),
      );
      final repository = PrayerRepository(
        catalog,
        await SharedPreferences.getInstance(),
        clock: () => DateTime.utc(2026, 12, 4, 2, 49),
      );
      final widgets = PrayerWidgets(repository);
      const appChannel = MethodChannel('vaktija/app');
      messenger.setMockMethodCallHandler(appChannel, (call) async {
        expect(call.method, 'getTimetableHighlightColors');
        return {'SYSTEM': 0xffaa66cc, 'BLUE': 0xff377aff};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(appChannel, null));
      expect((await widgets.notificationColorPalette())['SYSTEM'], 0xffaa66cc);
      expect(await widgets.notificationColors(), {
        TimetableNotificationOption.highlightCurrent:
            TimetableHighlightColor.blue,
        TimetableNotificationOption.highlightNext:
            TimetableHighlightColor.green,
      });
      stored['vaktija.notification.highlightCurrentColor'] = 'INVALID';
      expect(
        (await widgets.notificationColors())[TimetableNotificationOption
            .highlightCurrent],
        TimetableHighlightColor.blue,
      );
      await widgets.setNotificationColor(
        TimetableNotificationOption.highlightCurrent,
        TimetableHighlightColor.red,
      );
      expect(stored['vaktija.notification.highlightCurrentColor'], 'RED');
      failUpdate = true;
      await expectLater(
        widgets.setNotificationColor(
          TimetableNotificationOption.highlightCurrent,
          TimetableHighlightColor.system,
        ),
        throwsA(isA<PlatformException>()),
      );
      failUpdate = false;
      expect(
        (await widgets.notificationColors())[TimetableNotificationOption
            .highlightCurrent],
        TimetableHighlightColor.red,
      );
      expect(
        () => widgets.setNotificationColor(
          TimetableNotificationOption.includeNightTimes,
          TimetableHighlightColor.red,
        ),
        throwsArgumentError,
      );
      final defaults = await widgets.notificationOptions();
      expect(defaults, {
        TimetableNotificationOption.highlightCurrent: false,
        TimetableNotificationOption.highlightNext: false,
        TimetableNotificationOption.includeNightTimes: false,
      });
      await widgets.setNotificationOption(
        TimetableNotificationOption.includeNightTimes,
        true,
      );
      expect(
        (await widgets.notificationOptions())[TimetableNotificationOption
            .includeNightTimes],
        isTrue,
      );
      failUpdate = true;
      await expectLater(
        widgets.setNotificationOption(
          TimetableNotificationOption.includeNightTimes,
          false,
        ),
        throwsA(isA<PlatformException>()),
      );
      failUpdate = false;
      expect(
        (await widgets.notificationOptions())[TimetableNotificationOption
            .includeNightTimes],
        isTrue,
      );
      expect(await widgets.refresh(), isTrue);
      expect(
        stored.keys.where((key) => key.startsWith('vaktija.widgets.day.')),
        hasLength(8),
      );
      expect(
        updates,
        contains('com.vaktija.app.widgets.PrayerTimetableNotification'),
      );
      final today = jsonDecode(
        stored['vaktija.widgets.day.${configuration.key}.2026-12-04'] as String,
      );
      expect(
        (today['calendarRows'] as List).where(
          (row) => !['midnight', 'lastthird'].contains(row['kind']),
        ),
        hasLength(6),
      );
      stored['vaktija.notification.enabled'] = false;
      stored.removeWhere(
        (key, value) => key.startsWith('vaktija.widgets.day.'),
      );
      updates.clear();
      expect(await widgets.refresh(), isTrue);
      expect(updates, isEmpty);
      expect(
        stored.keys.where((key) => key.startsWith('vaktija.widgets.day.')),
        isEmpty,
      );
    },
  );

  test(
    'widgets follow the homepage date order and keep the six daytime entries when compact',
    () async {
      final catalog = await PrayerCatalog.load();
      final city = catalog.cities.singleWhere(
        (city) => city.name == 'Jablanica',
      );
      final day = DateTime(2026, 11, 24);
      final today = catalog.izTimes(city, day);
      final calendar = calendarTimetable(
        day,
        yesterday: catalog.izTimes(city, sarajevoDay(day, -1)),
        today: today,
      );
      final payload = prayerWidgetDay(
        PrayerWidgetConfiguration(city, PrayerMethod.iz, true),
        catalog.labels(true),
        day,
        today,
        calendarTimes: calendar,
      );
      final rows = payload['calendarRows'] as List<Map<String, Object?>>;
      expect(rows.map((row) => row['kind']), [
        'lastthird',
        'fajr',
        'sunrise',
        'dhuhr',
        'asr',
        'maghrib',
        'isha',
        'midnight',
      ]);
      expect(rows.map((row) => row['time']), [
        '00:57',
        '05:14',
        '06:49',
        '11:37',
        '13:56',
        '16:21',
        '17:46',
        '22:48',
      ]);
      expect(rows.map((row) => row['nextDay']), everyElement(false));
      expect(payload['calendarComplete'], isTrue);
      final compact = rows.where(
        (row) => !['lastthird', 'midnight'].contains(row['kind']),
      );
      expect(compact.map((row) => row['kind']), [
        'fajr',
        'sunrise',
        'dhuhr',
        'asr',
        'maghrib',
        'isha',
      ]);

      for (final transition in [
        DateTime(2026, 3, 29),
        DateTime(2026, 10, 25),
      ]) {
        final events = calendarTimetable(
          transition,
          yesterday: catalog.izTimes(city, sarajevoDay(transition, -1)),
          today: catalog.izTimes(city, transition),
        );
        expect(
          events.every((time) => dayKey(time.at) == dayKey(transition)),
          isTrue,
        );
        expect(events.where((time) => !time.kind.isNightMarker), hasLength(6));
        for (var index = 1; index < events.length; index++) {
          expect(events[index].at.isBefore(events[index - 1].at), isFalse);
        }
      }
    },
  );

  test(
    'widget dates preserve all eight kinds and next-night timestamps across clock changes',
    () async {
      final catalog = await PrayerCatalog.load();
      final city = catalog.city(77);
      final configuration = PrayerWidgetConfiguration(
        city,
        PrayerMethod.iz,
        true,
      );
      for (final day in [
        DateTime(2026, 3, 28),
        DateTime(2026, 3, 29),
        DateTime(2026, 10, 24),
        DateTime(2026, 10, 25),
        DateTime(2026, 12, 31),
        DateTime(2027, 1, 1),
        DateTime(2028, 2, 29),
      ]) {
        final times = catalog.izTimes(city, day);
        final payload = prayerWidgetDay(
          configuration,
          catalog.labels(true),
          day,
          times,
        );
        final rows = payload['rows'] as List<Map<String, Object?>>;
        expect(
          rows.map((row) => row['kind']),
          PrayerKind.values.map((kind) => kind.name),
        );
        expect(
          rows.map((row) => row['time']),
          everyElement(matches(RegExp(r'^\d{2}:\d{2}$'))),
        );
        expect(
          payload['version'],
          2,
        ); // Old API payloads must not render after upgrade.
        expect(payload['day'], dayKey(day));
        final twelveHour = prayerWidgetDay(
          PrayerWidgetConfiguration(city, PrayerMethod.iz, true, hour12: true),
          catalog.labels(true),
          day,
          times,
        );
        expect(
          (twelveHour['rows'] as List<Map<String, Object?>>).map(
            (row) => row['time'],
          ),
          everyElement(matches(RegExp(r'^\d{1,2}:\d{2} [AP]M$'))),
        );
        final stored = PrayerWidgetConfiguration.parse(
          jsonEncode(
            PrayerWidgetConfiguration(
              city,
              PrayerMethod.iz,
              true,
              hour12: true,
            ).toJson(),
          ),
          catalog,
        );
        expect(stored?.hour12, isTrue);
        expect(stored?.key, configuration.key);
        for (final row in rows) {
          final event = times.singleWhere(
            (time) => time.kind.name == row['kind'],
          );
          expect(
            DateTime.parse(row['at'] as String).microsecondsSinceEpoch,
            event.at.microsecondsSinceEpoch,
          );
          expect(row['nextDay'], dayKey(event.at) != dayKey(day));
          expect(row['eventDate'], catalog.labels(true).date(event.at));
        }
      }
    },
  );

  test(
    'widget labels follow language and Friday, and partial night data stays explicit',
    () async {
      final catalog = await PrayerCatalog.load();
      final city = catalog.city(77);
      final day = DateTime(2026, 11, 27);
      final times = catalog.izTimes(city, day);
      for (final bosnian in [true, false]) {
        final labels = catalog.labels(bosnian);
        final payload = prayerWidgetDay(
          PrayerWidgetConfiguration(city, PrayerMethod.iz, bosnian),
          labels,
          day,
          times.where((time) => !time.kind.isNightMarker).toList(),
        );
        final rows = payload['rows'] as List<Map<String, Object?>>;
        expect(rows.length, 8);
        expect(rows[2]['name'], labels['dhuhrFridayName']);
        expect(rows.skip(6).map((row) => row['time']), [null, null]);
        expect(rows.skip(6).map((row) => row['nextDay']), [false, false]);
        expect(
          () => prayerWidgetDay(
            PrayerWidgetConfiguration(city, PrayerMethod.iz, bosnian),
            labels,
            sarajevoDay(day, 1),
            times,
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'widget configuration rejects mismatched or malformed stored selections',
    () async {
      final catalog = await PrayerCatalog.load();
      final configuration = PrayerWidgetConfiguration(
        catalog.city(77),
        PrayerMethod.angle,
        true,
      );
      final raw = jsonEncode(configuration.toJson());
      expect(
        PrayerWidgetConfiguration.parse(raw, catalog)?.key,
        configuration.key,
      );
      final setup = PrayerWidgetConfiguration(catalog.city(77), null, false);
      expect(
        PrayerWidgetConfiguration.parse(
          jsonEncode(setup.toJson()),
          catalog,
        )?.method,
        isNull,
      );
      for (final changes in [
        {'city': 99999},
        {'city': '77'},
        {'method': 'unknown'},
        {'key': '42.angle.bs'},
        {'language': 'unknown'},
        {'version': 2},
        {'timezone': 'UTC'},
      ]) {
        expect(
          PrayerWidgetConfiguration.parse(
            jsonEncode({...configuration.toJson(), ...changes}),
            catalog,
          ),
          isNull,
        );
      }
      expect(PrayerWidgetConfiguration.parse('[]', catalog), isNull);
      expect(PrayerWidgetConfiguration.parse('{broken', catalog), isNull);
    },
  );
}
