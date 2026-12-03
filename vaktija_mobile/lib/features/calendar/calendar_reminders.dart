import 'package:timezone/timezone.dart' as tz;

import '../prayer_times/timetable.dart';
import 'occasions.dart';

enum CalendarReminder {
  dayBefore,
  onDate;

  String key(OccasionKind kind) => 'calendar.${kind.name}.$name';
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

class CalendarAlarm {
  const CalendarAlarm(this.event, this.reminder, this.trigger, this.title);
  final Occasion event;
  final CalendarReminder reminder;
  final tz.TZDateTime trigger;
  final String title;
  String get key => reminder.key(event.kind);
  int get id =>
      -(event.start.millisecondsSinceEpoch ~/
              Duration.millisecondsPerDay *
              100 +
          event.kind.index * 2 +
          reminder.index +
          1);
}

List<CalendarAlarm> calendarAlarms(
  OccasionRepository calendar,
  Set<String> enabled,
  DateTime now,
  bool bs,
) {
  final result = <CalendarAlarm>[];
  for (final event in [
    ...calendar.occasions,
    ...?calendar.hijri?.sacredMonths,
  ]) {
    for (final reminder in CalendarReminder.values) {
      if (!enabled.contains(reminder.key(event.kind))) continue;
      final trigger = reminder.trigger(event.start);
      if (!trigger.isAfter(now) || trigger.difference(now).inDays > 366) {
        continue;
      }
      final name = event.kind == OccasionKind.sacredMonths
          ? calendar.hijri!.monthName(event.start, bs)
          : event.title(bs);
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
      result.add(CalendarAlarm(event, reminder, trigger, title));
    }
  }
  return result;
}
