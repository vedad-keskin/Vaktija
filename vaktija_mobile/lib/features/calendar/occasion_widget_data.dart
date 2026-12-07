import '../prayer_times/timetable.dart';
import 'occasions.dart';

// A choice plus Hijri year keeps its identity when an estimated date is corrected.
List<Map<String, Object?>> occasionWidgetEntries(
  List<Occasion> occasions,
  HijriCalendar? hijri,
) => [
  for (final occasion in [...occasions, ...?hijri?.sacredMonths])
    {
      'key': CalendarTarget.forEvent(occasion, hijri).key,
      'start': dayKey(occasion.start),
      'occurrence':
          hijri?.months
              .where((month) => !month.$1.isAfter(occasion.start))
              .lastOrNull
              ?.$2
              .toString() ??
          dayKey(occasion.start),
      'end': occasion.end == null ? null : dayKey(occasion.end!),
      'bs': occasion.kind == OccasionKind.sacredMonths
          ? hijri!.monthName(occasion.start, true)
          : occasion.title(true),
      'en': occasion.kind == OccasionKind.sacredMonths
          ? hijri!.monthName(occasion.start, false)
          : occasion.title(false),
      'projected': occasion.projected,
      'evening': occasion.evening,
    },
];
