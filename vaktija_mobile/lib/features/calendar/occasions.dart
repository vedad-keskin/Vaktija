import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../prayer_times/timetable.dart';

DateTime calendarDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

enum OccasionKind {
  ramadan('Ramazan', 'Ramadan'),
  qadr('Neparne noći ramazana', 'Odd nights of Ramadan'),
  fitr('Ramazanski bajram', 'Eid al-Fitr'),
  arafah('Dan Arefata', 'Day of Arafah'),
  adha('Kurban-bajram', 'Eid al-Adha'),
  ashura('Dan Ašure', 'Day of Ashura'),
  sacredMonths('Sveti mjeseci', 'Sacred months'),
  whiteDays('Bijeli dani', 'White Days');

  const OccasionKind(this.bosnian, this.english);
  final String bosnian, english;
  String title(bool bs) => bs ? bosnian : english;
}

enum CalendarTarget {
  ramadan(OccasionKind.ramadan),
  fitr(OccasionKind.fitr),
  adha(OccasionKind.adha),
  arafah(OccasionKind.arafah),
  ashura(OccasionKind.ashura),
  muharram(OccasionKind.sacredMonths, 1),
  rajab(OccasionKind.sacredMonths, 7),
  qidah(OccasionKind.sacredMonths, 11),
  hijjah(OccasionKind.sacredMonths, 12),
  night21(OccasionKind.qadr, 21),
  night23(OccasionKind.qadr, 23),
  night25(OccasionKind.qadr, 25),
  night27(OccasionKind.qadr, 27),
  night29(OccasionKind.qadr, 29),
  whiteDays(OccasionKind.whiteDays);

  const CalendarTarget(this.kind, [this.number]);
  final OccasionKind kind;
  final int? number;
  String get key => '${kind.name}${number == null ? '' : '.$number'}';
  bool get evening => kind == OccasionKind.qadr;
  String title(bool bs) => switch (kind) {
    OccasionKind.qadr => Occasion.nightTitle(number!, bs),
    OccasionKind.sacredMonths =>
      '${bs ? 'Sveti mjesec' : 'Sacred month'} – ${HijriCalendar.monthTitle(number!, bs)}',
    _ => kind.title(bs),
  };

  static CalendarTarget forEvent(Occasion event, HijriCalendar? hijri) =>
      values.firstWhere(
        (target) =>
            target.kind == event.kind &&
            target.number ==
                switch (event.kind) {
                  OccasionKind.qadr => event.night,
                  OccasionKind.sacredMonths => hijri!.monthNumber(event.start),
                  _ => null,
                },
      );
}

class Occasion {
  const Occasion(
    this.kind,
    this.start,
    this.end, {
    required this.projected,
    this.night,
  });
  final OccasionKind kind;
  final DateTime start;
  final DateTime? end;
  final bool projected;
  final int? night;
  bool get evening => kind == OccasionKind.qadr;
  String title(bool bs) =>
      evening && night != null ? nightTitle(night!, bs) : kind.title(bs);
  static String nightTitle(int night, bool bs) => (bs
      ? '$night. noć ramazana'
      : '$night${night == 21
            ? 'st'
            : night == 23
            ? 'rd'
            : 'th'} night of Ramadan');
  String get id => '${kind.name}.${dayKey(start)}';
  bool contains(DateTime day) {
    final date = calendarDate(day);
    return !date.isBefore(start) && !date.isAfter(end ?? start);
  }
}

const _allowedKeys = {
  'ramadanStart',
  'rb1',
  'rb2',
  'rb3',
  'kbEve',
  'kb1',
  'kb2',
  'kb3',
  'kb4',
  'ashura',
};

DateTime _parseDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Invalid occasion date');
  }
  final date = DateTime.parse(value);
  if (dayKey(date) != value) throw const FormatException('Invalid civil date');
  return calendarDate(date);
}

class OccasionYear {
  OccasionYear._(this.year, this.projected, this.dates, this.ramadanEnd);

  factory OccasionYear.parse(Object? raw, int year) {
    if (raw is! Map<String, dynamic> ||
        raw['year'] != year ||
        raw['projected'] is! bool ||
        raw['events'] is! List) {
      throw const FormatException('Invalid occasions response');
    }
    final dates = <String, List<DateTime>>{};
    for (final entry in raw['events'] as List) {
      if (entry is! Map || !_allowedKeys.contains(entry['key'])) continue;
      final key = entry['key'] as String;
      final day = _parseDate(entry['date']);
      if (day.year != year) throw const FormatException('Wrong occasion year');
      final list = dates.putIfAbsent(key, () => []);
      if (list.contains(day)) throw const FormatException('Duplicate occasion');
      list.add(day);
    }
    if (!_allowedKeys.every(dates.containsKey)) {
      throw const FormatException('Incomplete occasions response');
    }
    for (final (prefix, count) in [('rb', 3), ('kb', 4)]) {
      for (final first in dates['${prefix}1']!) {
        for (var index = 2; index <= count; index++) {
          final day = first.add(Duration(days: index - 1));
          if (day.year == year && !dates['$prefix$index']!.contains(day)) {
            throw const FormatException('Invalid Eid range');
          }
        }
      }
    }
    final range = raw['ramadan'];
    final ramadanEnd = <DateTime, DateTime>{};
    if (range is! Map) throw const FormatException('Missing Ramadan range');
    final start = _parseDate(range['from']);
    if (!dates['ramadanStart']!.contains(start)) {
      throw const FormatException('Inconsistent Ramadan start');
    }
    if (range['to'] != null) {
      final end = _parseDate(range['to']);
      final length = end.difference(start).inDays + 1;
      if (length != 29 && length != 30) {
        throw const FormatException('Invalid Ramadan length');
      }
      ramadanEnd[start] = end;
    }
    return OccasionYear._(year, raw['projected'] as bool, dates, ramadanEnd);
  }

  final int year;
  final bool projected;
  final Map<String, List<DateTime>> dates;
  final Map<DateTime, DateTime> ramadanEnd;
}

List<Occasion> calendarOccasions(Iterable<OccasionYear> years) {
  final data = years.toList();
  final fitrDates = [for (final year in data) ...year.dates['rb1']!];
  final result = <Occasion>[];
  for (final year in data) {
    void add(OccasionKind kind, DateTime start, DateTime? end) =>
        result.add(Occasion(kind, start, end, projected: year.projected));
    for (final start in year.dates['ramadanStart']!) {
      DateTime? end = year.ramadanEnd[start];
      for (final eid in fitrDates) {
        final length = eid.difference(start).inDays;
        if (length == 29 || length == 30) {
          end = eid.subtract(const Duration(days: 1));
          break;
        }
      }
      // ponytail: never guess an unpublished Ramadan end; adjacent-year data resolves it.
      add(OccasionKind.ramadan, start, end);
      for (final night in const [21, 23, 25, 27, 29]) {
        // The night begins after Maghrib on the preceding fasting day.
        final evening = start.add(Duration(days: night - 2));
        result.add(
          Occasion(
            OccasionKind.qadr,
            evening,
            evening,
            projected: year.projected,
            night: night,
          ),
        );
      }
    }
    for (final (key, kind, days) in [
      ('rb1', OccasionKind.fitr, 3),
      ('kbEve', OccasionKind.arafah, 1),
      ('kb1', OccasionKind.adha, 4),
      ('ashura', OccasionKind.ashura, 1),
    ]) {
      for (final start in year.dates[key]!) {
        add(kind, start, start.add(Duration(days: days - 1)));
      }
    }
  }
  return result..sort((a, b) => a.start.compareTo(b.start));
}

class HijriCalendar {
  HijriCalendar._(this.months, this.end);

  factory HijriCalendar.parse(Object? raw) {
    if (raw is! Map || raw['months'] is! List) {
      throw const FormatException('Invalid Hijri calendar');
    }
    final months = <(DateTime, int, int)>[];
    final end = _parseDate(raw['end']);
    for (final row in raw['months'] as List) {
      if (row is! List ||
          row.length != 3 ||
          row[1] is! int ||
          row[2] is! int ||
          row[1] < 1 ||
          row[2] < 1 ||
          row[2] > 12) {
        throw const FormatException('Invalid Hijri month');
      }
      final entry = (_parseDate(row[0]), row[1] as int, row[2] as int);
      if (months.isNotEmpty) {
        final previous = months.last;
        final days = entry.$1.difference(previous.$1).inDays;
        if ((days != 29 && days != 30) ||
            entry.$3 != previous.$3 % 12 + 1 ||
            entry.$2 != previous.$2 + (previous.$3 == 12 ? 1 : 0)) {
          throw const FormatException('Invalid Hijri month sequence');
        }
      }
      months.add(entry);
    }
    if (months.isEmpty ||
        ![29, 30].contains(end.difference(months.last.$1).inDays)) {
      throw const FormatException('Invalid Hijri coverage');
    }
    return HijriCalendar._(months, end);
  }

  final List<(DateTime, int, int)> months;
  final DateTime end;

  // Calendar markings only; these ranges are not selected-day occasions.
  List<Occasion> get sacredMonths => [
    for (var i = 0; i < months.length; i++)
      if (const {1, 7, 11, 12}.contains(months[i].$3))
        Occasion(
          OccasionKind.sacredMonths,
          months[i].$1,
          (i + 1 < months.length ? months[i + 1].$1 : end).subtract(
            const Duration(days: 1),
          ),
          projected: false,
        ),
  ];

  // Separate ranges let reminders and widgets opt in independently.
  List<Occasion> get whiteDays => [
    for (final (start, _, month) in months)
      Occasion(
        OccasionKind.whiteDays,
        // The 13th of Dhul-Hijjah is a day of Tashreeq, when fasting is prohibited.
        start.add(Duration(days: month == 12 ? 13 : 12)),
        start.add(const Duration(days: 14)),
        projected: false,
      ),
  ];

  String subtitle(DateTime month, bool bs) {
    final start = DateTime.utc(month.year, month.month);
    final next = DateTime.utc(month.year, month.month + 1);
    if (start.isBefore(months.first.$1) || next.isAfter(end)) return '';
    final names = _monthNames(bs);
    final matches = [
      for (var i = 0; i < months.length; i++)
        if (months[i].$1.isBefore(next) &&
            (i + 1 < months.length ? months[i + 1].$1 : end).isAfter(start))
          months[i],
    ];
    final sameYear = matches.first.$2 == matches.last.$2;
    return '${matches.map((m) => '${names[m.$3 - 1]}${sameYear ? '' : ' ${m.$2}'}').join(' – ')}${sameYear ? ' ${matches.first.$2}' : ''}';
  }

  String monthName(DateTime date, bool bs) => monthTitle(monthNumber(date), bs);

  static String monthTitle(int month, bool bs) => _monthNames(bs)[month - 1];

  int monthNumber(DateTime date) =>
      months.lastWhere((month) => !month.$1.isAfter(calendarDate(date))).$3;

  String dateLabel(DateTime date, bool bs) {
    final day = calendarDate(date);
    if (day.isBefore(months.first.$1) || !day.isBefore(end)) return '';
    final month = months.lastWhere((month) => !month.$1.isAfter(day));
    final number = day.difference(month.$1).inDays + 1;
    return '$number${bs ? '.' : ''} ${_monthNames(bs)[month.$3 - 1]} ${month.$2}${bs ? '.' : ''}';
  }

  static List<String> _monthNames(bool bs) => bs
      ? const [
          'Muharrem',
          'Safer',
          'Rebiul-evvel',
          'Rebiul-ahir',
          'Džumadel-ula',
          'Džumadel-uhra',
          'Redžeb',
          'Ša’ban',
          'Ramazan',
          'Ševval',
          'Zul-ka’de',
          'Zul-hidždže',
        ]
      : const [
          'Muharram',
          'Safar',
          'Rabi al-Awwal',
          'Rabi al-Thani',
          'Jumada al-Ula',
          'Jumada al-Thani',
          'Rajab',
          'Sha’ban',
          'Ramadan',
          'Shawwal',
          'Dhu al-Qi’dah',
          'Dhu al-Hijjah',
        ];
}

class OccasionRepository extends ChangeNotifier {
  OccasionRepository(this.preferences, {Future<String> Function(Uri)? get})
    : _get = get ?? _readResponse;

  final SharedPreferences preferences;
  final Future<String> Function(Uri) _get;
  final years = <int, OccasionYear>{};
  final checkedAt = <int, DateTime>{};
  final errors = <int>{};
  final _pending = <int, Future<void>>{};
  HijriCalendar? hijri;
  DateTime? _hijriCheckedAt;
  Future<void>? _hijriPending;
  bool _disposed = false;
  bool loading(int year) => _pending.containsKey(year);
  List<Occasion> get occasions => calendarOccasions(years.values);
  static bool supports(int year) => year >= 2026 && year <= 2031;

  Future<void> open() async {
    hijri = HijriCalendar.parse(
      jsonDecode(await rootBundle.loadString('assets/calendar/hijri.json')),
    );
    try {
      final cached = jsonDecode(
        preferences.getString('calendar.hijri.v1') ?? 'null',
      );
      if (cached is Map) {
        final parsed = HijriCalendar.parse(cached['data']);
        final checked = DateTime.parse(cached['checkedAt'] as String);
        hijri = parsed;
        _hijriCheckedAt = checked;
      }
    } catch (_) {
      // Keep the bundled month starts if the cache is damaged.
    }
    final bundled =
        jsonDecode(
              await rootBundle.loadString('assets/calendar/occasions.json'),
            )
            as Map<String, dynamic>;
    for (final entry in bundled.entries) {
      final year = int.parse(entry.key);
      years[year] = OccasionYear.parse(entry.value, year);
    }
    for (var year = 2026; year <= 2031; year++) {
      final cached = preferences.get('calendar.v1.$year');
      if (cached is! String) continue;
      try {
        final entry = jsonDecode(cached) as Map<String, dynamic>;
        final parsed = OccasionYear.parse(entry['data'], year);
        final checked = DateTime.parse(entry['checkedAt'] as String);
        years[year] = parsed;
        checkedAt[year] = checked;
      } catch (_) {
        // A damaged cache must not hide the bundled calendar.
      }
    }
    _notify();
  }

  Future<void> refresh(int year, DateTime now, {bool force = false}) {
    if (_disposed || !supports(year)) return Future.value();
    final checked = checkedAt[year];
    if (!force &&
        checked != null &&
        !now.isBefore(checked) &&
        now.difference(checked) < const Duration(days: 1)) {
      return Future.value();
    }
    return _pending.putIfAbsent(year, () async {
      // Start after putIfAbsent has registered the request.
      await Future<void>.delayed(Duration.zero);
      _notify();
      try {
        final raw = jsonDecode(
          await _get(Uri.https('time.bumba.tr', '/api/v1/holidays/$year.json')),
        );
        final parsed = OccasionYear.parse(raw, year);
        years[year] = parsed;
        checkedAt[year] = now;
        errors.remove(year);
        try {
          await preferences.setString(
            'calendar.v1.$year',
            jsonEncode({
              'checkedAt': now.toUtc().toIso8601String(),
              'data': raw,
            }),
          );
        } catch (error) {
          debugPrint('Could not save calendar: $error');
        }
      } catch (_) {
        errors.add(year);
      } finally {
        _pending.remove(year);
        _notify();
      }
    });
  }

  Future<void> refreshHijri(DateTime now, {bool force = false}) {
    if (_disposed) return Future.value();
    final checked = _hijriCheckedAt;
    if (!force &&
        checked != null &&
        !now.isBefore(checked) &&
        now.difference(checked) < const Duration(days: 1)) {
      return Future.value();
    }
    return _hijriPending ??= (() async {
      await Future<void>.delayed(Duration.zero);
      try {
        final raw = jsonDecode(
          await _get(Uri.https('time.bumba.tr', '/api/v1/hijri.json')),
        );
        hijri = HijriCalendar.parse(raw);
        _hijriCheckedAt = now;
        await preferences.setString(
          'calendar.hijri.v1',
          jsonEncode({'checkedAt': now.toUtc().toIso8601String(), 'data': raw}),
        );
      } catch (_) {
        // Keep the last valid month starts while offline.
      } finally {
        _hijriPending = null;
        _notify();
      }
    })();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static Future<String> _readResponse(Uri uri) async {
    final client = HttpClient();
    try {
      return await (() async {
        final response = await (await client.getUrl(uri)).close();
        if (response.statusCode != 200) {
          throw HttpException('Calendar unavailable', uri: uri);
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 512 * 1024) {
            throw const FormatException('Calendar response too large');
          }
        }
        return utf8.decode(bytes);
      })().timeout(const Duration(seconds: 12));
    } finally {
      client.close(force: true);
    }
  }
}
