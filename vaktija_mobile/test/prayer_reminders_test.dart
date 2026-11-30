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
    'alarms keep exact scheduling, independent IDs and survive reminder pause',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final catalog = await PrayerCatalog.load();
      final now = sarajevoAt(DateTime(2030, 1, 2), 5);
      final city = catalog.city(77);
      final time = catalog
          .izTimes(city, now)
          .firstWhere((time) => time.kind == PrayerKind.fajr);
      final trigger = PrayerReminder.tenBefore.triggersAt(time);
      final enabled = ['fajr.10', 'alarm.fajr.10'];
      SharedPreferences.setMockInitialValues({
        'prayerReminders': jsonEncode({
          'city': city.id,
          'method': 'iz',
          'bosnian': false,
          'enabled': enabled,
        }),
      });
      final preferences = await SharedPreferences.getInstance();
      final repository = PrayerRepository(
        catalog,
        preferences,
        clock: () => now,
      );
      final calls = <MethodCall>[];
      final synced = <List<Map<String, Object?>>>[];
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      const alarms = MethodChannel('vaktija/alarms');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var exactAllowed = true;
      String? blockedChannel;
      messenger.setMockMethodCallHandler(alarms, (call) async {
        if (call.method == 'sync') {
          synced.add([
            for (final alarm in (call.arguments as Map)['alarms'] as List)
              Map<String, Object?>.from(alarm as Map),
          ]);
        }
        return null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'pendingNotificationRequests' => [
            {
              'id': 1,
              'payload':
                  '${city.id}.iz.en|fajr.10|${trigger.millisecondsSinceEpoch}',
            },
            {
              'id': 2,
              'payload':
                  '${city.id}.iz.en|alarm.fajr.10|${trigger.millisecondsSinceEpoch}',
            },
          ],
          'getNotificationChannels' => [
            if (blockedChannel != null)
              {
                'id': blockedChannel,
                'name': 'Blocked',
                'importance': Importance.none.value,
                'showBadge': false,
                'bypassDnd': false,
                'playSound': false,
                'enableLights': false,
                'enableVibration': false,
                'ledColor': 0,
                'audioAttributesUsage': AudioAttributesUsage.alarm.value,
              },
          ],
          'canScheduleExactNotifications' => exactAllowed,
          _ => true,
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(alarms, null);
      });
      List<Map> scheduled() => calls
          .where((call) => call.method == 'zonedSchedule')
          .map((call) => call.arguments as Map)
          .toList();
      expect(await PrayerReminders.refresh(repository), isTrue);
      final requests = scheduled();
      expect(
        requests.map((call) => call['id']).toSet(),
        hasLength(requests.length),
      );
      for (final request in requests) {
        expect(
          (request['payload'] as String).contains('|alarm.'),
          isFalse,
        );
        final details = request['platformSpecifics'] as Map;
        expect(details['scheduleMode'], 'exactAllowWhileIdle');
        expect(details['channelId'], 'prayer_reminders');
      }
      final native = synced.single.where(
        (alarm) => alarm['at'] == trigger.millisecondsSinceEpoch,
      );
      expect(native, hasLength(1));
      expect(native.single['title'], startsWith('Alarm · '));
      expect(native.single['stop'], 'Stop');
      expect(native.single['snooze'], 'Snooze');
      expect(native.single['channel'], 'Prayer alarms');
      await preferences.setString('prayerReminderOptions', '{"paused":true}');
      calls.clear();
      expect(await PrayerReminders.refresh(repository), isTrue);
      expect(
        calls
            .where((call) => call.method == 'cancel')
            .map((call) => (call.arguments as Map)['id']),
        [1, 2],
      );
      expect(scheduled(), isEmpty);
      expect(
        synced.last.any(
          (alarm) => alarm['at'] == trigger.millisecondsSinceEpoch,
        ),
        isTrue,
      );
      enabled.remove('alarm.fajr.10');
      await preferences.setString(
        'prayerReminders',
        jsonEncode({
          'city': city.id,
          'method': 'iz',
          'bosnian': false,
          'enabled': enabled,
        }),
      );
      calls.clear();
      expect(await PrayerReminders.refresh(repository), isTrue);
      expect(
        calls
            .where((call) => call.method == 'cancel')
            .map((call) => (call.arguments as Map)['id']),
        [1, 2],
      );
      expect(scheduled(), isEmpty);
      expect(synced.last, isEmpty);
      exactAllowed = false;
      expect(
        await PrayerReminders(preferences).checkPermission(alarm: true),
        ReminderPermission.exactAlarms,
      );
      exactAllowed = true;
      blockedChannel = 'prayer_alarm_ring';
      final service = PrayerReminders(preferences);
      expect(await service.checkPermission(), ReminderPermission.granted);
      expect(
        await service.checkPermission(alarm: true),
        ReminderPermission.notifications,
      );
      blockedChannel = 'prayer_reminders';
      expect(
        await service.checkPermission(alarm: true),
        ReminderPermission.granted,
      );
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
