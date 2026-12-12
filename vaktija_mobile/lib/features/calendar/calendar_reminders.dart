import 'package:timezone/timezone.dart' as tz;

import '../prayer_times/timetable.dart';
import 'occasions.dart';

enum CalendarReminder {
  dayBefore,
  onDate;

  String key(CalendarTarget target) => 'calendar.${target.key}.$name';
  String label(bool bs) => switch (this) {
    dayBefore => bs ? 'Dan prije' : 'Day before',
    onDate => bs ? 'Na datum' : 'On date',
  };

  tz.TZDateTime trigger(DateTime date) {
    final day = calendarDate(
      date,
    ).subtract(Duration(days: this == dayBefore ? 1 : 0));
    return sarajevoAt(sarajevoDay(day), this == dayBefore ? 8 * 60 : 0)
        as tz.TZDateTime;
  }
}

// Expand the old grouped choices once; saving writes only individual keys.
Set<String> expandCalendarReminders(Set<String> selection) {
  final result = <String>{};
  for (final key in selection) {
    if (RegExp(
      r'^calendar\.(qadr|sacredMonths)\.(dayBefore|onDate)$',
    ).hasMatch(key)) {
      for (final target in CalendarTarget.values) {
        if (target.kind.name == key.split('.')[1]) {
          result.add('calendar.${target.key}.${key.split('.').last}');
        }
      }
    } else {
      result.add(
        RegExp(r'^calendar\.qadr\.(21|23|25|27|29)\.atMaghrib$').hasMatch(key)
            ? key.replaceFirst('.atMaghrib', '.onDate')
            : key,
      );
    }
  }
  return result;
}

class CalendarAlarm {
  const CalendarAlarm(
    this.event,
    this.target,
    this.reminder,
    this.trigger,
    this.title,
  );
  final Occasion event;
  final CalendarTarget target;
  final CalendarReminder reminder;
  final tz.TZDateTime trigger;
  final String title;
  String get key => reminder.key(target);
  int get id =>
      -(event.start.millisecondsSinceEpoch ~/
              Duration.millisecondsPerDay *
              100 +
          target.index * 3 +
          reminder.index +
          1);
}

List<CalendarAlarm> calendarAlarms(
  OccasionRepository calendar,
  Set<String> enabled,
  DateTime now,
  bool bs, {
  Map<String, DateTime> maghrib = const {},
}) {
  final result = <CalendarAlarm>[];
  for (final event in [
    ...calendar.occasions,
    ...?calendar.hijri?.sacredMonths,
    ...?calendar.hijri?.whiteDays,
  ]) {
    final target = CalendarTarget.forEvent(event, calendar.hijri);
    for (final reminder in CalendarReminder.values) {
      if (!enabled.contains(reminder.key(target))) continue;
      final DateTime? at = reminder == CalendarReminder.onDate && target.evening
          ? maghrib[dayKey(event.start)]
          : reminder.trigger(event.start);
      if (at == null) continue;
      final trigger = tz.TZDateTime.from(at, tz.getLocation(sarajevoZone));
      if (!trigger.isAfter(now) || trigger.difference(now).inDays > 366) {
        continue;
      }
      final name = target.title(bs);
      final title = bs
          ? '${reminder == CalendarReminder.dayBefore
                ? 'Sutra'
                : event.evening
                ? 'Večeras'
                : 'Danas'}: $name'
          : '${reminder == CalendarReminder.dayBefore
                ? 'Tomorrow'
                : event.evening
                ? 'Tonight'
                : 'Today'}: $name';
      result.add(CalendarAlarm(event, target, reminder, trigger, title));
    }
  }
  return result;
}
