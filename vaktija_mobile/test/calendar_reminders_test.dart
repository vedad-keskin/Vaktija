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
    'one white-days target schedules every month, including Ramadan',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calendar = OccasionRepository(
        await SharedPreferences.getInstance(),
      );
      await calendar.open();
      addTearDown(calendar.dispose);
      const before = 'calendar.whiteDays.dayBefore';
      const onDate = 'calendar.whiteDays.onDate';
      final now = DateTime.utc(2027);
      final alarms = calendarAlarms(calendar, {before, onDate}, now, true);
      expect(alarms.length, 24);
      expect(alarms.map((alarm) => alarm.id).toSet().length, 24);
      for (final start in [
        '2027-01-21',
        '2027-02-20',
        '2027-03-21',
        '2027-04-20',
        '2027-05-20',
      ]) {
        final block = alarms.where(
          (alarm) => dayKey(alarm.event.start) == start,
        );
        expect(block.length, 2);
        expect(
          block.map((alarm) => alarm.title),
          containsAll(['Sutra: Bijeli dani', 'Danas: Bijeli dani']),
        );
      }
      final hijjah = alarms.singleWhere(
        (alarm) =>
            dayKey(alarm.event.start) == '2027-05-20' && alarm.key == before,
      );
      expect(dayKey(hijjah.trigger), '2027-05-19');
      expect(hijjah.trigger.hour, 8);
      expect(hijjah.trigger.timeZoneOffset, const Duration(hours: 2));
      final january = alarms.singleWhere(
        (alarm) =>
            dayKey(alarm.event.start) == '2027-01-21' && alarm.key == onDate,
      );
      expect(january.trigger.hour, 0);
      expect(january.trigger.timeZoneOffset, const Duration(hours: 1));
      expect(calendarAlarms(calendar, {before}, now, false).length, 12);
      expect(
        calendarAlarms(calendar, {onDate}, now, false).first.title,
        'Today: White Days',
      );
      expect(calendarAlarms(calendar, {}, now, true), isEmpty);
      final late = calendarAlarms(
        calendar,
        {before, onDate},
        january.trigger.subtract(const Duration(hours: 1)),
        true,
      );
      expect(
        late
            .where((alarm) => dayKey(alarm.event.start) == '2027-01-21')
            .single
            .key,
        onDate,
      );
      final passed = calendarAlarms(
        calendar,
        {before, onDate},
        january.trigger,
        true,
      );
      expect(
        passed.any((alarm) => dayKey(alarm.event.start) == '2027-01-21'),
        isFalse,
      );
      expect(
        passed.every(
          (alarm) => alarm.trigger.difference(january.trigger).inDays <= 366,
        ),
        isTrue,
      );
      expect(CalendarTarget.whiteDays.index, 14);
      expect(CalendarTarget.night29.index, 13);
      final crossing = calendarAlarms(
        calendar,
        {onDate},
        DateTime.utc(2027, 12, 31),
        true,
      );
      expect(dayKey(crossing.first.event.start), '2028-01-10');
    },
  );
  test(
    'calendar alarms use morning before, midnight on date and Maghrib for odd nights',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calendar = OccasionRepository(
        await SharedPreferences.getInstance(),
      );
      await calendar.open();
      final selected = {
        for (final target in CalendarTarget.values)
          for (final reminder in [
            CalendarReminder.dayBefore,
            CalendarReminder.onDate,
          ])
            reminder.key(target),
      };
      final now = DateTime.utc(2027, 1, 1);
      final alarms = calendarAlarms(
        calendar,
        selected,
        now,
        true,
        maghrib: {
          for (final event in calendar.occasions.where(
            (event) => event.evening,
          ))
            dayKey(event.start): sarajevoAt(
              sarajevoDay(event.start),
              18 * 60 + 17,
            ),
        },
      );
      expect(alarms.map((alarm) => alarm.id).toSet().length, alarms.length);
      expect(alarms.every((alarm) => alarm.id < 0), isTrue);
      for (final alarm in alarms) {
        final before = alarm.reminder == CalendarReminder.dayBefore;
        final evening = alarm.target.evening && !before;
        expect(
          alarm.trigger.hour,
          before
              ? 8
              : evening
              ? 18
              : 0,
        );
        expect(alarm.trigger.minute, evening ? 17 : 0);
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

  test(
    'individual nights and months stay independent, Maghrib uses timetable instants',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calendar = OccasionRepository(
        await SharedPreferences.getInstance(),
      );
      await calendar.open();
      final night = calendar.occasions.firstWhere(
        (event) => event.night == 21 && event.start.year == 2027,
      );
      final maghrib = sarajevoAt(sarajevoDay(night.start), 18 * 60 + 17);
      final keys = {
        CalendarReminder.dayBefore.key(CalendarTarget.rajab),
        CalendarReminder.onDate.key(CalendarTarget.night21),
      };
      final alarms = calendarAlarms(
        calendar,
        keys,
        DateTime.utc(2027),
        false,
        maghrib: {dayKey(night.start): maghrib},
      );
      expect(alarms.map((alarm) => alarm.key).toSet(), keys);
      final evening = alarms.singleWhere(
        (alarm) => alarm.target == CalendarTarget.night21,
      );
      expect(evening.trigger.isAtSameMomentAs(maghrib), isTrue);
      expect(evening.title, 'Tonight: 21st night of Ramadan');
      expect(
        calendarAlarms(
          calendar,
          {CalendarReminder.onDate.key(CalendarTarget.night21)},
          DateTime.utc(2027),
          false,
        ),
        isEmpty,
      );
      expect(
        expandCalendarReminders({
          'calendar.qadr.21.atMaghrib',
          'calendar.qadr.21.onDate',
        }),
        {'calendar.qadr.21.onDate'},
      );
      expect(alarms.map((alarm) => alarm.id).toSet().length, alarms.length);
      expect(
        alarms
            .where((alarm) => alarm.target.kind == OccasionKind.sacredMonths)
            .every((alarm) => alarm.target == CalendarTarget.rajab),
        isTrue,
      );
      expect(CalendarTarget.rajab.title(true), 'Sveti mjesec – Redžeb');
      for (final day in [
        DateTime.utc(2027, 3, 28),
        DateTime.utc(2027, 10, 31),
      ]) {
        final at = sarajevoAt(sarajevoDay(day), 18 * 60 + 3);
        final offset = day.month == 3 ? 2 : 1;
        expect(at.timeZoneOffset, Duration(hours: offset));
        expect(at.toUtc().hour, 18 - offset);
      }
      final legacy = {
        'calendar.qadr.onDate',
        'calendar.sacredMonths.dayBefore',
        'fajr.10',
      };
      final expanded = expandCalendarReminders(legacy);
      expect(expanded.length, 10);
      expect(expanded.where((key) => key.endsWith('atMaghrib')), isEmpty);
      expect(expandCalendarReminders(expanded), expanded);
      calendar.dispose();
    },
  );
}
