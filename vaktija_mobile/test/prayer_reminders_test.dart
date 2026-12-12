import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/features/prayer_times/prayer_reminders.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'fasting alerts merge with prayers, survive either source removal and follow pause',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final now = DateTime.utc(2030, 12, 6);
      String selection(List<String> keys, {bool bosnian = false}) => jsonEncode(
        {'city': 77, 'method': 'iz', 'bosnian': bosnian, 'enabled': keys},
      );
      SharedPreferences.setMockInitialValues({
        'prayerReminders': selection(['fajr.10', 'maghrib.0']),
        'fastingWidgetReminders': selection(['fajr.10', 'maghrib.0']),
      });
      final preferences = await SharedPreferences.getInstance();
      final scheduled = <int, Map<String, dynamic>>{};
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          case 'pendingNotificationRequests':
            return scheduled.values
                .map(
                  (alarm) => {
                    'id': alarm['id'],
                    'title': alarm['title'],
                    'payload': alarm['payload'],
                  },
                )
                .toList();
          case 'cancel':
            scheduled.remove((call.arguments as Map)['id']);
            return null;
          case 'zonedSchedule':
            final alarm = Map<String, dynamic>.from(call.arguments as Map);
            scheduled[alarm['id'] as int] = alarm;
            return null;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repository = PrayerRepository(
        await PrayerCatalog.load(),
        preferences,
        clock: () => now,
      );
      Future<void> refresh() async =>
          expect(await PrayerReminders.refresh(repository), isTrue);
      await refresh();
      expect(scheduled.length, 16);
      final ids = scheduled.keys.toSet();
      expect(scheduled.values.map((alarm) => alarm['title']).toSet(), {
        'Suhoor ends in 10 minutes',
        'It is time for iftar',
      });
      for (final bosnian in [true, false]) {
        final raw = selection(['fajr.10', 'maghrib.0'], bosnian: bosnian);
        await preferences.setString('prayerReminders', raw);
        await preferences.setString('fastingWidgetReminders', raw);
        await refresh();
        expect(scheduled.keys.toSet(), ids);
        expect(
          scheduled.values.map((alarm) => alarm['title']).toSet(),
          bosnian
              ? {'Sehur je za 10 min', 'Vrijeme je za iftar'}
              : {'Suhoor ends in 10 minutes', 'It is time for iftar'},
        );
      }
      for (final bosnian in [true, false]) {
        for (final kind in ['fajr', 'maghrib']) {
          for (final minutes in [30, 10, 0]) {
            Set<int>? combinedIds;
            for (final source in ['both', 'prayer', 'fasting']) {
              final key = '$kind.$minutes';
              await preferences.setString(
                'prayerReminders',
                selection(source == 'fasting' ? [] : [key], bosnian: bosnian),
              );
              await preferences.setString(
                'fastingWidgetReminders',
                selection(source == 'prayer' ? [] : [key], bosnian: bosnian),
              );
              await refresh();
              final prayerName = kind == 'fajr'
                  ? (bosnian ? 'sabah' : 'fajr')
                  : (bosnian ? 'akšam' : 'maghrib');
              final fastingName = kind == 'fajr'
                  ? (bosnian ? 'sehur' : 'suhoor')
                  : 'iftar';
              final expected = source == 'prayer' ? prayerName : fastingName;
              final excluded = source == 'prayer' ? fastingName : prayerName;
              final scenario = '$bosnian/$kind/$minutes/$source';
              expect(scheduled.length, 8, reason: scenario);
              for (final alarm in scheduled.values) {
                final title = (alarm['title'] as String).toLowerCase();
                expect(title, contains(expected), reason: scenario);
                expect(title, isNot(contains(excluded)), reason: scenario);
              }
              combinedIds ??= scheduled.keys.toSet();
              expect(scheduled.keys.toSet(), combinedIds, reason: scenario);
            }
          }
        }
      }
      final restored = selection(['fajr.10', 'maghrib.0']);
      await preferences.setString('prayerReminders', restored);
      await preferences.setString('fastingWidgetReminders', restored);
      await refresh();
      await preferences.setString('prayerReminders', selection([]));
      await refresh();
      expect(scheduled.keys.toSet(), ids);
      await preferences.setString(
        'prayerReminders',
        selection(['fajr.10', 'maghrib.0']),
      );
      await preferences.setString('fastingWidgetReminders', selection([]));
      await refresh();
      expect(scheduled.keys.toSet(), ids);
      expect(
        scheduled.values.every(
          (alarm) => !(alarm['title'] as String).contains('Suhoor'),
        ),
        isTrue,
      );
      expect(
        scheduled.values.map((alarm) => alarm['title']),
        contains('Fajr (Dawn) prayer begins in 10 minutes'),
      );
      await preferences.setString(
        'fastingWidgetReminders',
        selection(['fajr.10', 'maghrib.0']),
      );
      await preferences.setString('prayerReminderOptions', '{"paused":true}');
      await refresh();
      expect(scheduled, isEmpty);
      await preferences.setString('prayerReminderOptions', '{"paused":false}');
      await refresh();
      expect(scheduled.keys.toSet(), ids);
      await preferences.setString('prayerReminders', selection([]));
      await preferences.setString('fastingWidgetReminders', selection([]));
      await refresh();
      expect(scheduled, isEmpty);
      await preferences.remove('prayerReminders');
      await preferences.setString(
        'fastingWidgetReminders',
        selection(['fajr.10']),
      );
      await refresh();
      expect(scheduled.length, 8);
      expect(
        scheduled.values.every(
          (alarm) => alarm['title'] == 'Suhoor ends in 10 minutes',
        ),
        isTrue,
      );
    },
  );

  test(
    'calendar-only settings schedule offline and replace old calendar alarms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final now = DateTime.utc(2030, 1, 1);
      final bundle = jsonDecode(
        await rootBundle.loadString('assets/calendar/occasions.json'),
      );
      SharedPreferences.setMockInitialValues({
        'prayerReminders': jsonEncode({
          'city': 77,
          'method': 'iz',
          'bosnian': true,
          'enabled': ['calendar.ramadan.dayBefore', 'calendar.ramadan.onDate'],
        }),
        for (final year in [2029, 2030, 2031])
          'calendar.v1.$year': jsonEncode({
            'checkedAt': now.toIso8601String(),
            'data': jsonDecode(
              jsonEncode(bundle['2027']).replaceAll('2027', '$year'),
            ),
          }),
        'calendar.hijri.v1': jsonEncode({
          'checkedAt': now.toIso8601String(),
          'data': jsonDecode(
            await rootBundle.loadString('assets/calendar/hijri.json'),
          ),
        }),
      });
      final preferences = await SharedPreferences.getInstance();
      final scheduled = <int, Map>{};
      final cancelled = <int>[];
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          case 'pendingNotificationRequests':
            return [
              {'id': -123, 'payload': 'calendar.old|key|123|2030-01-01'},
              ...scheduled.values.map(
                (alarm) => {'id': alarm['id'], 'payload': alarm['payload']},
              ),
            ];
          case 'cancel':
            cancelled.add((call.arguments as Map)['id']);
            scheduled.remove((call.arguments as Map)['id']);
            return null;
          case 'zonedSchedule':
            final alarm = call.arguments as Map;
            scheduled[alarm['id'] as int] = alarm;
            return null;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repo = PrayerRepository(
        await PrayerCatalog.load(),
        preferences,
        clock: () => now,
      );
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(cancelled, contains(-123));
      expect(scheduled.length, 2);
      expect(
        scheduled.values.every((alarm) => (alarm['id'] as int) < 0),
        isTrue,
      );
      expect(
        scheduled.values.map((alarm) => alarm['title']),
        containsAll(['Sutra: Ramazan', 'Danas: Ramazan']),
      );
      expect(
        scheduled.values.every(
          (alarm) => (alarm['payload'] as String).endsWith('|2030-02-08'),
        ),
        isTrue,
      );
      String selection(List<String> keys) => jsonEncode({
        'city': 77,
        'method': 'iz',
        'bosnian': true,
        'enabled': keys,
      });
      const prayerKeys = [
        'calendar.ramadan.dayBefore',
        'calendar.ramadan.onDate',
      ];
      const widgetKeys = [
        ...prayerKeys,
        'calendar.qadr.21.dayBefore',
        'calendar.qadr.21.onDate',
        'calendar.sacredMonths.7.dayBefore',
      ];
      await preferences.setString(
        'occasionWidgetReminders',
        selection(widgetKeys),
      );
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(
        scheduled.values
            .map((alarm) => (alarm['payload'] as String).split('|')[1])
            .toSet(),
        widgetKeys.toSet(),
      );
      final ids = scheduled.keys.toSet();
      final maghrib = scheduled.values.singleWhere(
        (alarm) =>
            (alarm['payload'] as String).contains('calendar.qadr.21.onDate'),
      );
      final parts = (maghrib['payload'] as String).split('|');
      final times = await repo.load(
        repo.catalog.city(77),
        PrayerMethod.iz,
        DateTime.parse(parts.last),
      );
      final sunset = times
          .singleWhere((time) => time.kind == PrayerKind.maghrib)
          .at;
      expect(int.parse(parts[2]), sunset.millisecondsSinceEpoch);
      await preferences.setString('prayerReminders', selection([]));
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled.keys.toSet(), ids);
      await preferences.setString('prayerReminderOptions', '{"paused":true}');
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled, isEmpty);
      await preferences.setString('prayerReminderOptions', '{"paused":false}');
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled.keys.toSet(), ids);
      await preferences.setString('prayerReminders', selection(prayerKeys));
      await preferences.setString('occasionWidgetReminders', selection([]));
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled.length, 2);
      await preferences.setString('prayerReminderOptions', '{"paused":true}');
      await preferences.setString(
        'prayerReminders',
        selection([
          'calendar.whiteDays.dayBefore',
          'calendar.whiteDays.onDate',
        ]),
      );
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled, isEmpty);
      await preferences.setString('prayerReminderOptions', '{"paused":false}');
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled.length, greaterThanOrEqualTo(24));
      expect(
        scheduled.values.every(
          (alarm) =>
              (alarm['payload'] as String).contains('calendar.whiteDays.'),
        ),
        isTrue,
      );
      final monthlyIds = scheduled.keys.toSet();
      final monthCount = monthlyIds.length ~/ 2;
      final hijriCache = jsonDecode(
        preferences.getString('calendar.hijri.v1')!,
      );
      for (final row in hijriCache['data']['months'] as List) {
        row[0] = dayKey(DateTime.parse(row[0]).add(const Duration(days: 1)));
      }
      hijriCache['data']['end'] = dayKey(
        DateTime.parse(hijriCache['data']['end']).add(const Duration(days: 1)),
      );
      await preferences.setString('calendar.hijri.v1', jsonEncode(hijriCache));
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(cancelled, containsAll(monthlyIds));
      expect(scheduled.keys.toSet().intersection(monthlyIds), isEmpty);
      expect(scheduled.length, monthlyIds.length);
      await preferences.setString(
        'prayerReminders',
        selection(['calendar.whiteDays.onDate']),
      );
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled.length, monthCount);
      expect(
        scheduled.values.every(
          (alarm) => alarm['title'] == 'Danas: Bijeli dani',
        ),
        isTrue,
      );
      await preferences.setString('prayerReminders', selection([]));
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(scheduled, isEmpty);
      await preferences.setString('prayerReminderOptions', '{"paused":true}');
      final legacy = selection([
        'calendar.qadr.onDate',
        'calendar.sacredMonths.dayBefore',
        'fajr.10',
      ]);
      await preferences.setString('prayerReminders', legacy);
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(preferences.getString('calendarReminders.groupedBackup'), legacy);
      final migrated = PrayerReminders(preferences).enabled;
      expect(migrated.length, 10);
      expect(migrated, contains('fajr.10'));
      expect(migrated.where((key) => key.endsWith('atMaghrib')), isEmpty);
      migrated.remove('calendar.qadr.21.onDate');
      await preferences.setString(
        'prayerReminders',
        selection(migrated.toList()),
      );
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(
        PrayerReminders(preferences).enabled,
        isNot(contains('calendar.qadr.21.onDate')),
      );
      expect(preferences.getString('calendarReminders.groupedBackup'), legacy);
    },
  );

  test(
    'local calculation replaces legacy alarms and preserves reminder preferences',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final catalog = await PrayerCatalog.load();
      final now = DateTime.utc(2030, 12, 2, 12);
      final raw = jsonEncode({
        'city': 77,
        'method': 'angle',
        'bosnian': false,
        'enabled': ['fajr.10'],
      });
      SharedPreferences.setMockInitialValues({
        'city': 77,
        'method': 'angle',
        'clock': '12',
        'theme': 'dark',
        'prayerReminders': raw,
        'prayerReminderOptions': '{"paused":false}',
        'aladhan.77.2030-12-03': 'stale',
      });
      final preferences = await SharedPreferences.getInstance();
      final cancelled = <int>[];
      final scheduled = <Map<String, dynamic>>[];
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          case 'pendingNotificationRequests':
            return [
              {
                'id': 1,
                'payload':
                    '77.angle.en.12|fajr.10|${now.add(const Duration(days: 1)).millisecondsSinceEpoch}',
              },
            ];
          case 'cancel':
            cancelled.add((call.arguments as Map)['id'] as int);
            return null;
          case 'zonedSchedule':
            scheduled.add(Map<String, dynamic>.from(call.arguments as Map));
            return null;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repo = PrayerRepository(catalog, preferences, clock: () => now);
      expect(await PrayerReminders.refresh(repo), isTrue);
      expect(cancelled, contains(1));
      expect(scheduled, isNotEmpty);
      expect(
        scheduled.every(
          (call) => (call['payload'] as String).startsWith(
            '77.angle.en.praytimes-v2.12|fajr.10|',
          ),
        ),
        isTrue,
      );
      final firstFajr = (await repo.load(
        catalog.city(77),
        PrayerMethod.angle,
        DateTime(2030, 12, 3),
      )).singleWhere((time) => time.kind == PrayerKind.fajr);
      expect(
        scheduled.any(
          (call) =>
              call['payload'] ==
              '77.angle.en.praytimes-v2.12|fajr.10|${firstFajr.at.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch}',
        ),
        isTrue,
      );
      expect(preferences.getString('prayerReminders'), raw);
      expect(preferences.getString('theme'), 'dark');
      expect(preferences.getString('clock'), '12');
      expect(preferences.getInt('city'), 77);
    },
  );

  test(
    'notification titles distinguish all prayers and time markers',
    () async {
      final catalog = await PrayerCatalog.load();
      final labels = catalog.labels(true);
      final day = sarajevoDay(DateTime(2030, 1, 2));
      final subjects = {
        PrayerKind.fajr: 'Sabah namaz',
        PrayerKind.sunrise: 'Izlazak sunca',
        PrayerKind.dhuhr: 'Podne namaz',
        PrayerKind.asr: 'Ikindija namaz',
        PrayerKind.maghrib: 'Akšam namaz',
        PrayerKind.isha: 'Jacija namaz',
        PrayerKind.midnight: 'Polovina noći',
        PrayerKind.lastthird: 'Zadnja trećina noći',
      };
      final arrivals = {
        PrayerKind.fajr: 'Sabah namaz je nastupio',
        PrayerKind.sunrise: 'Sunce je izašlo',
        PrayerKind.dhuhr: 'Podne namaz je nastupio',
        PrayerKind.asr: 'Ikindija namaz je nastupio',
        PrayerKind.maghrib: 'Akšam namaz je nastupio',
        PrayerKind.isha: 'Jacija namaz je nastupio',
        PrayerKind.midnight: 'Polovina noći je nastupila',
        PrayerKind.lastthird: 'Zadnja trećina noći je nastupila',
      };
      for (final kind in PrayerKind.values) {
        final time = PrayerTime(kind, sarajevoAt(day, 720));
        expect(
          PrayerReminder.onTime.notificationTitle(time, labels),
          arrivals[kind],
        );
        for (final reminder in [
          PrayerReminder.tenBefore,
          PrayerReminder.thirtyBefore,
        ]) {
          expect(
            reminder.notificationTitle(time, labels),
            '${subjects[kind]} nastupa za ${reminder.minutes} min',
          );
        }
      }
      final english = catalog.labels(false);
      final fajr = PrayerTime(PrayerKind.fajr, sarajevoAt(day, 300));
      expect(
        PrayerReminder.onTime.notificationTitle(fajr, english, fasting: true),
        'Suhoor has ended',
      );
      expect(
        PrayerReminder.onTime.notificationTitle(fajr, labels, fasting: true),
        'Sehur je završen',
      );
      expect(
        PrayerReminder.tenBefore.notificationTitle(
          PrayerTime(PrayerKind.midnight, sarajevoAt(day, 15)),
          english,
        ),
        'Midnight is in 10 minutes',
      );
      expect(
        PrayerReminder.onTime.notificationTitle(
          PrayerTime(PrayerKind.sunrise, sarajevoAt(day, 420)),
          english,
        ),
        'The sun has risen',
      );
      expect(
        PrayerReminder.onTime.notificationTitle(
          PrayerTime(PrayerKind.dhuhr, sarajevoAt(sarajevoDay(day, 2), 720)),
          labels,
        ),
        'Džuma namaz je nastupio',
      );
      expect(
        PrayerReminder.thirtyBefore.triggersAt(
          PrayerTime(PrayerKind.midnight, sarajevoAt(day, 15)),
        ),
        sarajevoAt(sarajevoDay(day, -1), 1425),
      );
    },
  );

  test(
    'refresh schedules all eight times, previous night and updated titles',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final catalog = await PrayerCatalog.load();
      final city = catalog.cities.singleWhere(
        (city) => city.name == 'Jablanica',
      );
      final now = sarajevoAt(DateTime(2030, 1, 2), 5);
      final tomorrow = sarajevoDay(now, 1);
      final todayTimes = catalog.izTimes(city, now);
      final previousTimes = catalog.izTimes(city, sarajevoDay(now, -1));
      final earlyMorning = previousTimes.singleWhere(
        (time) => time.kind == PrayerKind.lastthird,
      );
      expect(earlyMorning.at.isAfter(now), isTrue);
      final dhuhr = todayTimes.singleWhere(
        (time) => time.kind == PrayerKind.dhuhr,
      );
      final dhuhrId =
          DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/
              Duration.millisecondsPerDay *
              100 +
          PrayerKind.dhuhr.index * 10;
      SharedPreferences.setMockInitialValues({
        'prayerReminders': jsonEncode({
          'city': city.id,
          'method': 'iz',
          'bosnian': true,
          'enabled': [
            for (final kind in PrayerKind.values)
              for (final reminder in PrayerReminder.values) reminder.key(kind),
          ],
        }),
      });

      final calls = <Map<String, dynamic>>[];
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          case 'pendingNotificationRequests':
            return [
              {
                'id': dhuhrId,
                'title': 'Vrijeme namaza · Podne',
                'body': 'Jablanica · 11:37',
                'payload':
                    '${city.id}.iz.bs|dhuhr.0|${dhuhr.at.millisecondsSinceEpoch}',
              },
            ];
          case 'zonedSchedule':
            calls.add(Map<String, dynamic>.from(call.arguments as Map));
            return null;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repository = PrayerRepository(
        catalog,
        await SharedPreferences.getInstance(),
        clock: () => now,
      );
      expect(await PrayerReminders.refresh(repository), isTrue);
      final keys = calls
          .map((call) => (call['payload'] as String).split('|')[1])
          .toSet();
      expect(keys, {
        for (final kind in PrayerKind.values)
          for (final reminder in PrayerReminder.values) reminder.key(kind),
      });
      expect(calls.map((call) => call['id']).toSet(), hasLength(calls.length));
      final earlyReminder = calls.singleWhere(
        (call) =>
            call['payload'] ==
            '${city.id}.iz.bs|lastthird.30|${earlyMorning.at.subtract(const Duration(minutes: 30)).millisecondsSinceEpoch}',
      );
      expect(earlyReminder['title'], 'Zadnja trećina noći nastupa za 30 min');
      expect(earlyMorning.at.isBefore(tomorrow), isTrue);
      final updated = calls.singleWhere((call) => call['id'] == dhuhrId);
      expect(updated['title'], 'Podne namaz je nastupio');
      expect(
        updated['body'],
        'Jablanica · ${padTime(dhuhr.at.hour)}:${padTime(dhuhr.at.minute)}',
      );
      expect(
        (updated['platformSpecifics'] as Map)['icon'],
        'ic_prayer_notification',
      );
    },
  );

  test(
    '12-hour clock rewrites reminder text and replaces 24-hour alarms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final catalog = await PrayerCatalog.load();
      final city = catalog.cities.singleWhere(
        (city) => city.name == 'Jablanica',
      );
      final now = sarajevoAt(DateTime(2030, 1, 2), 5);
      final dhuhr = catalog
          .izTimes(city, now)
          .singleWhere((time) => time.kind == PrayerKind.dhuhr);
      SharedPreferences.setMockInitialValues({
        'clock': '12',
        'prayerReminders': jsonEncode({
          'city': city.id,
          'method': 'iz',
          'bosnian': true,
          'enabled': [PrayerReminder.onTime.key(PrayerKind.dhuhr)],
        }),
      });
      final calls = <Map<String, dynamic>>[];
      final cancelled = <int>[];
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getNotificationAppLaunchDetails':
            return {'notificationLaunchedApp': false};
          case 'pendingNotificationRequests':
            return [
              {
                'id': 1,
                'title': 'Podne',
                'body': 'Jablanica · 12:30',
                'payload':
                    '${city.id}.iz.bs|dhuhr.0|${dhuhr.at.millisecondsSinceEpoch}',
              },
            ];
          case 'cancel':
            cancelled.add((call.arguments as Map)['id'] as int);
            return null;
          case 'zonedSchedule':
            calls.add(Map<String, dynamic>.from(call.arguments as Map));
            return null;
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repository = PrayerRepository(
        catalog,
        await SharedPreferences.getInstance(),
        clock: () => now,
      );
      expect(await PrayerReminders.refresh(repository), isTrue);
      expect(cancelled, contains(1));
      final scheduled = calls.singleWhere(
        (call) =>
            call['payload'] ==
            '${city.id}.iz.bs.12|dhuhr.0|${dhuhr.at.millisecondsSinceEpoch}',
      );
      expect(
        scheduled['body'],
        'Jablanica · ${formatClock(dhuhr.at, hour12: true)}',
      );
      expect(
        calls.every((call) => (call['payload'] as String).contains('.12|')),
        isTrue,
      );
    },
  );

  test(
    'sound requests notification access without enabling reminders or exact alarms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final labels = (await PrayerCatalog.load()).labels(false);
      const notifications = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      const app = MethodChannel('vaktija/app');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        messenger.setMockMethodCallHandler(notifications, null);
        messenger.setMockMethodCallHandler(app, null);
      });
      for (final (initiallyAllowed, answer, soundFirst) in [
        (false, true, true),
        (false, false, true),
        (true, true, true),
        (false, true, false),
      ]) {
        SharedPreferences.setMockInitialValues({
          'prayerReminderOptions': '{"paused":true}',
        });
        final preferences = await SharedPreferences.getInstance();
        final service = PrayerReminders(preferences);
        var allowed = initiallyAllowed;
        var exactAllowed = false;
        var prompts = 0;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(notifications, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'areNotificationsEnabled':
              return allowed;
            case 'requestNotificationsPermission':
              prompts++;
              allowed = answer;
              return answer;
            case 'getNotificationChannels':
              return [];
            case 'canScheduleExactNotifications':
              return exactAllowed;
            case 'requestExactAlarmsPermission':
              exactAllowed = true;
              return true;
            default:
              return true;
          }
        });
        messenger.setMockMethodCallHandler(app, (call) async {
          calls.add(call.method);
          expect(allowed, isTrue);
          expect(call.arguments, {'channelId': 'prayer_reminders'});
          return null;
        });
        if (!soundFirst) {
          expect(await service.requestPermission(), ReminderPermission.granted);
          calls.clear();
        }
        expect(
          await service.openSoundSettings(labels),
          initiallyAllowed || answer,
        );
        expect(
          calls.contains('openNotificationSettings'),
          initiallyAllowed || answer,
        );
        expect(
          calls.contains('requestNotificationsPermission'),
          !initiallyAllowed && soundFirst,
        );
        expect(calls.contains('canScheduleExactNotifications'), isFalse);
        expect(calls.contains('requestExactAlarmsPermission'), isFalse);
        expect(service.enabled, isEmpty);
        expect(service.paused, isTrue);
        expect(preferences.getString('prayerReminders'), isNull);
        if (allowed) {
          calls.clear();
          expect(await service.requestPermission(), ReminderPermission.granted);
          expect(calls.contains('requestExactAlarmsPermission'), soundFirst);
          expect(calls, isNot(contains('requestNotificationsPermission')));
          calls.clear();
          expect(await service.openSoundSettings(labels), isTrue);
          expect(calls, isNot(contains('requestNotificationsPermission')));
          expect(calls, isNot(contains('requestExactAlarmsPermission')));
        }
        expect(prompts, initiallyAllowed ? 0 : 1);
      }
    },
  );

  test('pause keeps selections and does not schedule without alerts', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final catalog = await PrayerCatalog.load();
    final now = sarajevoAt(DateTime(2030, 1, 2), 5);
    const localNotifications = MethodChannel(
      'dexterous.com/flutter/local_notifications',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(
      () => messenger.setMockMethodCallHandler(localNotifications, null),
    );
    for (final (paused, enabled) in [
      (true, ['fajr.0']),
      (false, <String>[]),
    ]) {
      final raw = jsonEncode({
        'city': 77,
        'method': 'iz',
        'bosnian': true,
        'enabled': enabled,
      });
      SharedPreferences.setMockInitialValues({
        'prayerReminders': raw,
        'prayerReminderOptions': jsonEncode({'paused': paused}),
      });
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(localNotifications, (call) async {
        calls.add(call);
        return switch (call.method) {
          'pendingNotificationRequests' => [
            {
              'id': 12345,
              'payload':
                  '77.iz.bs|fajr.0|${now.add(const Duration(hours: 2)).millisecondsSinceEpoch}',
            },
            {'id': 900001, 'payload': 'vaktija.test'},
          ],
          'canScheduleExactNotifications' => false,
          _ => true,
        };
      });
      final preferences = await SharedPreferences.getInstance();
      expect(
        await PrayerReminders.refresh(
          PrayerRepository(catalog, preferences, clock: () => now),
        ),
        isTrue,
      );
      expect(preferences.getString('prayerReminders'), raw);
      expect(
        calls
            .where((call) => call.method == 'cancel')
            .map((call) => (call.arguments as Map)['id']),
        [12345, 900001],
      );
      expect(calls.where((call) => call.method == 'zonedSchedule'), isEmpty);
    }
  });
}
