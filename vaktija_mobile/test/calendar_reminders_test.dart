import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/features/calendar/calendar_reminders.dart';
import 'package:vaktija/features/calendar/occasions.dart';
import 'package:vaktija/features/prayer_times/prayer_reminders.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'calendar alarms use morning before and midnight on date, with stable distinct IDs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calendar = OccasionRepository(
        await SharedPreferences.getInstance(),
      );
      await calendar.open();
      final selected = {
        for (final kind in OccasionKind.values)
          for (final reminder in CalendarReminder.values) reminder.key(kind),
      };
      final now = DateTime.utc(2027, 1, 1);
      final alarms = calendarAlarms(calendar, selected, now, true);
      expect(alarms.map((alarm) => alarm.id).toSet().length, alarms.length);
      expect(alarms.every((alarm) => alarm.id < 0), isTrue);
      for (final alarm in alarms) {
        final before = alarm.reminder == CalendarReminder.dayBefore;
        expect(alarm.trigger.hour, before ? 8 : 0);
        expect(alarm.trigger.minute, 0);
        expect(
          calendarDate(alarm.trigger),
          alarm.event.start.subtract(Duration(days: before ? 1 : 0)),
        );
      }
      expect(
        alarms
            .where((alarm) => alarm.event.kind == OccasionKind.ramadan)
            .length,
        2,
      );
      expect(
        alarms.where((alarm) => alarm.event.kind == OccasionKind.adha).length,
        2,
      );
      expect(alarms.where((alarm) => alarm.event.evening).length, 10);
      expect(
        alarms
            .where((alarm) => alarm.event.kind == OccasionKind.sacredMonths)
            .length,
        8,
      );
      expect(
        alarms
            .firstWhere(
              (alarm) =>
                  alarm.event.night == 23 &&
                  alarm.reminder == CalendarReminder.onDate,
            )
            .title,
        'Večeras: 23. noć ramazana',
      );
      expect(calendarAlarms(calendar, {}, now, true), isEmpty);
      final spring = CalendarReminder.dayBefore.trigger(
        DateTime.utc(2027, 3, 29),
      );
      expect(dayKey(spring), '2027-03-28');
      expect(spring.hour, 8);
      expect(spring.timeZoneOffset, const Duration(hours: 2));
      final autumn = CalendarReminder.onDate.trigger(DateTime.utc(2027, 11, 1));
      expect(autumn.hour, 0);
      expect(autumn.timeZoneOffset, const Duration(hours: 1));
      final original = alarms.firstWhere(
        (alarm) => alarm.event.kind == OccasionKind.ramadan,
      );
      final raw = jsonDecode(
        await rootBundle.loadString('assets/calendar/occasions.json'),
      )['2027'];
      raw['ramadan'] = {'from': '2027-02-09', 'to': '2027-03-09'};
      (raw['events'] as List).firstWhere(
        (event) => event['key'] == 'ramadanStart',
      )['date'] = '2027-02-09';
      calendar.years[2027] = OccasionYear.parse(raw, 2027);
      final updated = calendarAlarms(
        calendar,
        selected,
        now,
        true,
      ).firstWhere((alarm) => alarm.event.kind == OccasionKind.ramadan);
      expect(updated.id, isNot(original.id));
      expect(
        updated.trigger.difference(original.trigger),
        const Duration(days: 1),
      );
      PrayerReminders.openCalendarPayload(
        'calendar.test|calendar.ramadan.onDate|123|2027-02-09',
      );
      expect(PrayerReminders.calendarTarget.value, '2027-02-09');
      PrayerReminders.calendarTarget.value = null;
      PrayerReminders.openCalendarPayload('calendar.test|key|123|2027-02-30');
      expect(PrayerReminders.calendarTarget.value, isNull);
      calendar.dispose();
    },
  );
}
