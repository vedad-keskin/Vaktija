import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/app/vaktija_palette.dart';
import 'package:vaktija/features/calendar/calendar_page.dart';
import 'package:vaktija/features/calendar/occasions.dart';
import 'package:vaktija/features/calendar/occasion_widget_data.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/prayer_reminder_controller.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> bundled;
  setUp(() async {
    bundled =
        jsonDecode(
              await rootBundle.loadString('assets/calendar/occasions.json'),
            )
            as Map<String, dynamic>;
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'white days include Ramadan and omit the prohibited day of Dhul-Hijjah',
    () async {
      final calendar = HijriCalendar.parse(
        jsonDecode(await rootBundle.loadString('assets/calendar/hijri.json')),
      );
      final ranges = calendar.whiteDays;
      for (final (start, end) in [
        ('2026-12-22', '2026-12-24'),
        ('2027-01-21', '2027-01-23'),
        ('2027-02-20', '2027-02-22'),
        ('2027-03-21', '2027-03-23'),
        ('2027-04-20', '2027-04-22'),
        ('2027-05-20', '2027-05-21'),
        ('2028-01-10', '2028-01-12'),
      ]) {
        final range = ranges.singleWhere(
          (event) => dayKey(event.start) == start,
        );
        expect(dayKey(range.end!), end);
        expect(range.contains(DateTime.parse(end)), isTrue);
        expect(
          range.contains(range.end!.add(const Duration(days: 1))),
          isFalse,
        );
      }
      expect(
        ranges.any((event) => event.contains(DateTime.utc(2027, 5, 19))),
        isFalse,
      );
      expect(ranges.length, calendar.months.length);
      expect(ranges.map((event) => event.id).toSet().length, ranges.length);
      expect(
        ranges.every(
          (event) =>
              !event.start.isBefore(calendar.months.first.$1) &&
              event.end!.isBefore(calendar.end),
        ),
        isTrue,
      );

      final crossing = HijriCalendar.parse({
        'months': [
          ['2027-12-19', 1449, 6],
          ['2028-01-17', 1449, 7],
          ['2028-02-16', 1449, 8],
        ],
        'end': '2028-03-16',
      });
      expect(
        crossing.whiteDays.map(
          (event) => [dayKey(event.start), dayKey(event.end!)],
        ),
        [
          ['2027-12-31', '2028-01-02'],
          ['2028-01-29', '2028-01-31'],
          ['2028-02-28', '2028-03-01'],
        ],
      );
    },
  );

  test(
    'occasion widget exposes separate month/night choices with offline dates',
    () async {
      final repository = OccasionRepository(
        await SharedPreferences.getInstance(),
      );
      await repository.open();
      final rows = occasionWidgetEntries(
        repository.occasions,
        repository.hijri,
      );
      final keys = rows.map((row) => row['key']).toSet();
      expect(
        keys,
        containsAll([
          'ramadan',
          'fitr',
          'adha',
          'arafah',
          'ashura',
          'sacredMonths.1',
          'sacredMonths.7',
          'sacredMonths.11',
          'sacredMonths.12',
          'qadr.21',
          'qadr.23',
          'qadr.25',
          'qadr.27',
          'qadr.29',
        ]),
      );
      expect(keys.length, 14);
      final night = rows.firstWhere(
        (row) =>
            row['key'] == 'qadr.21' &&
            (row['start'] as String).startsWith('2027'),
      );
      expect(
        night['start'],
        '2027-02-27',
      ); // Evening before the 21st fasting day.
      expect(night['en'], '21st night of Ramadan');
      final month = rows.firstWhere(
        (row) =>
            row['key'] == 'sacredMonths.7' &&
            (row['start'] as String).startsWith('2026'),
      );
      expect(month['en'], 'Rajab');
      expect(month['bs'], 'Redžeb');
      expect(
        rows.map((row) => '${row['key']}.${row['start']}').toSet().length,
        rows.length,
      );
      repository.dispose();
    },
  );

  test(
    'Hijri subtitle uses overlapping months and retains valid offline data',
    () async {
      final raw = jsonDecode(
        await rootBundle.loadString('assets/calendar/hijri.json'),
      );
      final calendar = HijriCalendar.parse(raw);
      final sacred = calendar.sacredMonths;
      bool isSacred(int month, int day) =>
          sacred.any((range) => range.contains(DateTime.utc(2027, month, day)));
      expect(
        sacred
            .where((range) => range.start.year == 2027)
            .map((range) => range.start),
        [
          DateTime.utc(2027, 4, 8),
          DateTime.utc(2027, 5, 7),
          DateTime.utc(2027, 6, 6),
          DateTime.utc(2027, 11, 29),
        ],
      );
      expect(isSacred(1, 1), isTrue);
      expect(isSacred(1, 8), isTrue);
      expect(isSacred(1, 9), isFalse);
      expect(isSacred(2, 8), isFalse); // Ramadan is marked separately.
      expect(isSacred(4, 7), isFalse);
      expect(isSacred(4, 8), isTrue);
      expect(isSacred(5, 15), isTrue); // Arafah overlaps a sacred month.
      expect(isSacred(5, 16), isTrue); // Eid retains its own dots.
      expect(isSacred(7, 4), isTrue);
      expect(isSacred(7, 5), isFalse);
      expect(isSacred(11, 29), isTrue);
      expect(isSacred(12, 28), isTrue);
      expect(isSacred(12, 29), isFalse);
      expect(
        calendar.dateLabel(DateTime.utc(2027, 2, 8), true),
        '1. Ramazan 1448.',
      );
      expect(
        calendar.dateLabel(DateTime.utc(2027, 3, 8), false),
        '29 Ramadan 1448',
      );
      expect(
        calendar.dateLabel(DateTime.utc(2027, 3, 9), false),
        '1 Shawwal 1448',
      );
      expect(
        calendar.dateLabel(DateTime.utc(2027, 6, 6), true),
        '1. Muharrem 1449.',
      );
      expect(
        calendar.dateLabel(DateTime.utc(2032, 1, 13), false),
        '30 Ramadan 1453',
      );
      expect(calendar.dateLabel(DateTime.utc(2032, 1, 14), false), isEmpty);
      expect(calendar.dateLabel(DateTime.utc(2025, 12, 20), false), isEmpty);
      expect(
        calendar.subtitle(DateTime.utc(2027, 2), true),
        'Ša’ban – Ramazan 1448',
      );
      expect(
        calendar.subtitle(DateTime.utc(2027, 3), false),
        'Ramadan – Shawwal 1448',
      );
      expect(
        calendar.subtitle(DateTime.utc(2027, 6), true),
        'Zul-hidždže 1448 – Muharrem 1449',
      );
      expect(calendar.subtitle(DateTime.utc(2025, 12), true), isEmpty);
      expect(calendar.subtitle(DateTime.utc(2032, 1), true), isEmpty);
      final threeMonths = HijriCalendar.parse({
        'months': [
          ['2026-12-03', 1448, 6],
          ['2027-01-02', 1448, 7],
          ['2027-01-31', 1448, 8],
          ['2027-03-01', 1448, 9],
        ],
        'end': '2027-03-31',
      });
      expect(
        threeMonths.subtitle(DateTime.utc(2027, 1), true),
        'Džumadel-uhra – Redžeb – Ša’ban 1448',
      );
      expect(
        () => HijriCalendar.parse({
          'months': [
            ['2027-02-30', 1448, 9],
          ],
          'end': '2027-03-30',
        }),
        throwsFormatException,
      );
      final preferences = await SharedPreferences.getInstance();
      var calls = 0;
      var invalid = false;
      final repository = OccasionRepository(
        preferences,
        get: (uri) async {
          expect(uri.path, '/api/v1/hijri.json');
          calls++;
          return invalid ? '{}' : jsonEncode(raw);
        },
      );
      await repository.open();
      final now = DateTime.utc(2026, 12, 3);
      await Future.wait([
        repository.refreshHijri(now),
        repository.refreshHijri(now),
      ]);
      await repository.refreshHijri(now.add(const Duration(hours: 23)));
      expect(calls, 1);
      final saved = preferences.getString('calendar.hijri.v1');
      final previous = repository.hijri;
      invalid = true;
      await repository.refreshHijri(now.add(const Duration(days: 1)));
      expect(repository.hijri, same(previous));
      expect(preferences.getString('calendar.hijri.v1'), saved);
      final offline = OccasionRepository(
        preferences,
        get: (_) async => throw StateError('offline'),
      );
      await offline.open();
      await offline.refreshHijri(now.add(const Duration(days: 2)));
      expect(
        offline.hijri!.subtitle(DateTime.utc(2027, 2), true),
        'Ša’ban – Ramazan 1448',
      );
      repository.dispose();
      offline.dispose();
    },
  );

  test(
    'only the six selected occasions, inclusive ranges and overlapping Qadr',
    () {
      final raw = bundled['2027'] as Map<String, dynamic>;
      (raw['events'] as List).removeWhere((event) => event['key'] == 'kadir');
      (raw['events'] as List).addAll([
        {'key': 'mawlid', 'date': '2027-08-13'},
        {'key': 'hijri', 'date': '2027-06-06'},
      ]);
      final events = calendarOccasions([OccasionYear.parse(raw, 2027)]);
      expect(
        events.map((event) => event.kind).toSet(),
        OccasionKind.values
            .where(
              (kind) =>
                  kind != OccasionKind.sacredMonths &&
                  kind != OccasionKind.whiteDays,
            )
            .toSet(),
      );
      expect(events.length, 10);
      final nights = events
          .where((event) => event.kind == OccasionKind.qadr)
          .toList();
      expect(nights.map((event) => event.night), [21, 23, 25, 27, 29]);
      expect(nights.map((event) => event.start), [
        DateTime.utc(2027, 2, 27),
        DateTime.utc(2027, 3, 1),
        DateTime.utc(2027, 3, 3),
        DateTime.utc(2027, 3, 5),
        DateTime.utc(2027, 3, 7),
      ]);
      expect(nights.first.title(false), '21st night of Ramadan');
      expect(nights[1].title(false), '23rd night of Ramadan');
      expect(nights.last.title(true), '29. noć ramazana');
      expect(
        nights.every((event) => event.evening && event.end == event.start),
        isTrue,
      );
      final ramadan = events.firstWhere(
        (event) => event.kind == OccasionKind.ramadan,
      );
      expect(ramadan.start, DateTime.utc(2027, 2, 8));
      expect(ramadan.end, DateTime.utc(2027, 3, 8));
      expect(ramadan.contains(DateTime.utc(2027, 2, 7)), isFalse);
      expect(ramadan.contains(DateTime.utc(2027, 3, 8)), isTrue);
      expect(ramadan.contains(DateTime.utc(2027, 3, 9)), isFalse);
      expect(
        events
            .where((event) => event.contains(DateTime.utc(2027, 3, 5)))
            .map((event) => event.kind),
        containsAll([OccasionKind.ramadan, OccasionKind.qadr]),
      );
      final fitr = events.firstWhere(
        (event) => event.kind == OccasionKind.fitr,
      );
      expect(fitr.end, DateTime.utc(2027, 3, 11));
      final adha = events.firstWhere(
        (event) => event.kind == OccasionKind.adha,
      );
      expect(adha.end, DateTime.utc(2027, 5, 19));
      expect(
        events.firstWhere((event) => event.kind == OccasionKind.qadr).start,
        DateTime.utc(2027, 2, 27),
      );
      expect(
        events.firstWhere((event) => event.kind == OccasionKind.arafah).start,
        DateTime.utc(2027, 5, 15),
      );
      expect(
        events.firstWhere((event) => event.kind == OccasionKind.ashura).start,
        DateTime.utc(2027, 6, 15),
      );
      final invalid = jsonDecode(jsonEncode(raw)) as Map<String, dynamic>;
      invalid['events'][0]['date'] = '2027-02-30';
      expect(() => OccasionYear.parse(invalid, 2027), throwsFormatException);
      expect(() => OccasionYear.parse(raw, 2028), throwsFormatException);
    },
  );

  test(
    'two Ramadan starts and a range spanning the Gregorian year boundary',
    () {
      Map<String, dynamic> year(int number) {
        final raw =
            jsonDecode(
                  jsonEncode(bundled['2027']).replaceAll('2027', '$number'),
                )
                as Map<String, dynamic>;
        raw['year'] = number;
        raw['projected'] = true;
        return raw;
      }

      void replace(Map<String, dynamic> raw, String key, String date) {
        (raw['events'] as List).firstWhere(
          (entry) => entry['key'] == key,
        )['date'] = date;
      }

      final first = year(2030);
      first['ramadan'] = {'from': '2030-01-05', 'to': '2030-02-03'};
      replace(first, 'ramadanStart', '2030-01-05');
      replace(first, 'rb1', '2030-02-04');
      replace(first, 'rb2', '2030-02-05');
      replace(first, 'rb3', '2030-02-06');
      (first['events'] as List).add({
        'key': 'ramadanStart',
        'date': '2030-12-26',
      });
      final next = year(2031);
      next['ramadan'] = {'from': '2031-12-15', 'to': null};
      replace(next, 'ramadanStart', '2031-12-15');
      replace(next, 'rb1', '2031-01-24');
      replace(next, 'rb2', '2031-01-25');
      replace(next, 'rb3', '2031-01-26');
      final events = calendarOccasions([
        OccasionYear.parse(first, 2030),
        OccasionYear.parse(next, 2031),
      ]);
      final ramadans = events
          .where((event) => event.kind == OccasionKind.ramadan)
          .toList();
      expect(ramadans.length, 3);
      final nextYearNights = events
          .where(
            (event) =>
                event.kind == OccasionKind.qadr &&
                event.start.year == 2031 &&
                event.start.month == 1,
          )
          .toList();
      expect(nextYearNights.map((event) => event.night), [21, 23, 25, 27, 29]);
      expect(nextYearNights.first.start, DateTime.utc(2031, 1, 14));
      expect(nextYearNights.last.start, DateTime.utc(2031, 1, 22));
      expect(ramadans[1].end, DateTime.utc(2031, 1, 23));
      expect(ramadans[1].contains(DateTime.utc(2031, 1, 1)), isTrue);
      expect(ramadans[1].projected, isTrue);
      expect(
        ramadans[2].end,
        isNull,
        reason: 'Never invent an unpublished end',
      );
    },
  );

  test(
    'daily refresh coalesces requests and preserves saved dates on invalid responses',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final response = Completer<String>();
      var requests = 0;
      var invalid = false;
      final repository = OccasionRepository(
        preferences,
        get: (uri) {
          requests++;
          expect(uri.path, '/api/v1/holidays/2027.json');
          return invalid ? Future.value('{"year":2027}') : response.future;
        },
      );
      await repository.open();
      final now = DateTime.utc(2026, 12, 3, 12);
      final first = repository.refresh(2027, now);
      final duplicate = repository.refresh(2027, now);
      response.complete(jsonEncode(bundled['2027']));
      await Future.wait([first, duplicate]);
      expect(requests, 1);
      final saved = preferences.getString('calendar.v1.2027');
      final previous = repository.years[2027];
      await repository.refresh(2027, now.add(const Duration(hours: 23)));
      expect(requests, 1);
      invalid = true;
      await repository.refresh(2027, now.add(const Duration(days: 1)));
      expect(requests, 2);
      expect(repository.years[2027], same(previous));
      expect(repository.errors, contains(2027));
      expect(preferences.getString('calendar.v1.2027'), saved);
      final offline = OccasionRepository(
        preferences,
        get: (_) => Future.error(StateError('offline')),
      );
      await offline.open();
      expect(offline.checkedAt[2027], now);
      await offline.refresh(2027, now.add(const Duration(days: 2)));
      expect(
        offline.occasions.where((event) => event.start.year == 2027).length,
        10,
      );
      await repository.refresh(2032, now);
      expect(requests, 2);
      repository.dispose();
      offline.dispose();
    },
  );

  testWidgets(
    'calendar selects days, shows overlapping occasions and works in both themes/languages',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);
      final catalog = (await tester.runAsync(PrayerCatalog.load))!;
      final preferences = await SharedPreferences.getInstance();
      for (final bs in [false, true]) {
        final occasions = OccasionRepository(
          preferences,
          get: (uri) async {
            if (uri.path == '/api/v1/hijri.json') {
              return rootBundle.loadString('assets/calendar/hijri.json');
            }
            return jsonEncode(
              bundled[RegExp(r'(\d{4})\.json$').firstMatch(uri.path)![1]],
            );
          },
        );
        var now = DateTime.utc(2027, 3, 5, 12);
        final prayers = PrayerRepository(
          catalog,
          preferences,
          clock: () => now,
        );
        final labels = catalog.labels(bs);
        final palette = VaktijaPalette(bs);
        final reminders = PrayerReminderController(
          prayers,
          city: catalog.city(77),
          method: PrayerMethod.iz,
          labels: labels,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: bs ? Brightness.dark : Brightness.light,
              colorScheme: ColorScheme.fromSeed(
                seedColor: palette.accent,
                brightness: bs ? Brightness.dark : Brightness.light,
              ),
            ),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 800),
                textScaler: TextScaler.linear(bs ? 1.5 : 1),
              ),
              child: Scaffold(
                body: CalendarPage(
                  key: ValueKey(bs),
                  header: const SizedBox.shrink(),
                  repository: prayers,
                  reminderController: reminders,
                  city: catalog.city(77),
                  method: PrayerMethod.iz,
                  labels: labels,
                  hour12: bs,
                  occasions: occasions,
                  onBack: () {},
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-legend.qadr')),
            matching: find.text(
              bs ? 'Neparne noći ramazana' : 'Odd nights of Ramadan',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(bs ? 'Ramazan – Ševval 1448' : 'Ramadan – Shawwal 1448'),
          findsOneWidget,
        );
        final todayButton = find.byKey(const ValueKey('calendar-today'));
        final selectedDate = find.byKey(
          const ValueKey('calendar-selected-date'),
        );
        final selectedHijri = find.byKey(
          const ValueKey('calendar-selected-hijri'),
        );
        expect(
          tester.getCenter(selectedDate).dy,
          tester.getCenter(selectedHijri).dy,
        );
        expect(
          DefaultTextStyle.of(tester.element(selectedDate)).style,
          DefaultTextStyle.of(tester.element(selectedHijri)).style,
        );
        expect(
          tester.getSize(
            find.byKey(const ValueKey('calendar-date-divider-top')),
          ),
          tester.getSize(
            find.byKey(const ValueKey('calendar-date-divider-bottom')),
          ),
        );
        expect(
          tester
              .widget<IconButton>(todayButton)
              .style!
              .backgroundColor!
              .resolve({}),
          Colors.transparent,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('calendar-selected-hijri')),
              )
              .data,
          contains(bs ? '26. Ramazan 1448.' : '26 Ramadan 1448'),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('calendar-hijri-subtitle')),
              )
              .style!
              .fontFamily,
          'Cormorant Garamond',
        );
        expect(
          tester
              .widget<IconButton>(todayButton)
              .style!
              .foregroundColor!
              .resolve({}),
          palette.gold,
        );
        expect(
          tester.widget<IconButton>(todayButton).style!.padding!.resolve({}),
          const EdgeInsets.all(6),
        );
        expect(
          tester.getSize(todayButton).width,
          tester.getSize(todayButton).height,
        );
        expect(
          tester.getCenter(todayButton).dy,
          tester
              .getCenter(
                find.byKey(const ValueKey('calendar-selected-date-panel')),
              )
              .dy,
        );
        expect(
          tester
              .getSize(
                find.byKey(const ValueKey('calendar-selected-date-panel')),
              )
              .height,
          greaterThanOrEqualTo(tester.getSize(todayButton).height),
        );
        expect(tester.widget<Text>(selectedDate).data, contains('2027'));
        expect(
          tester.getCenter(todayButton).dy,
          greaterThan(
            tester
                .getBottomLeft(
                  find.byKey(const ValueKey('calendar-month-picker')),
                )
                .dy,
          ),
        );
        expect(find.text(bs ? 'Danas' : 'Today'), findsNothing);
        final grid = find.byKey(const ValueKey('calendar-grid'));
        expect(
          tester.getTopLeft(todayButton).dy,
          greaterThan(
            tester
                .getBottomLeft(
                  find.byKey(const ValueKey('calendar-day.2027-03-31')),
                )
                .dy,
          ),
        );
        expect(
          tester.getCenter(todayButton).dx,
          greaterThan(tester.getCenter(grid).dx),
        );
        expect(
          tester.getBottomLeft(todayButton).dy,
          lessThanOrEqualTo(
            tester
                .getTopLeft(
                  find.byKey(const ValueKey('calendar-legend.ramadan')),
                )
                .dy,
          ),
        );
        final qadrNote = bs
            ? 'Lejletul-kadr je noć bolja od hiljadu mjeseci.'
            : 'Laylat al-Qadr is a night better than a thousand months.';
        final sourceLabel = bs ? 'Izvor' : 'Source';
        final quranSource = bs ? 'Kur’an 97:1–3' : 'Quran 97:1–3';
        final hadithSource = bs ? 'Buharija 2017' : 'Bukhari 2017';
        expect(
          find.textContaining(bs ? 'Laylat al-Qadr' : 'Lejletul-kadr'),
          findsNothing,
        );
        expect(find.textContaining('Počinje nakon akšama'), findsNothing);
        expect(find.textContaining('Begins after Maghrib'), findsNothing);
        expect(find.textContaining('Last checked'), findsNothing);
        expect(find.textContaining('Posljednja provjera'), findsNothing);
        expect(find.textContaining('Saat Tarih'), findsNothing);
        expect(
          find.text(bs ? '27. noć ramazana' : '27th night of Ramadan'),
          findsNWidgets(3),
        );
        final nightDetails = find.byKey(
          const ValueKey('occasion.qadr.2027-03-05.day'),
        );
        final upcomingNight = find.byKey(
          const ValueKey('upcoming.qadr.2027-03-05'),
        );
        expect(
          find.descendant(
            of: nightDetails,
            matching: find.textContaining(qadrNote),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: grid, matching: find.textContaining(qadrNote)),
          findsNothing,
        );
        final note = find.descendant(
          of: upcomingNight,
          matching: find.textContaining(qadrNote),
        );
        final source = find.descendant(
          of: upcomingNight,
          matching: find.text(sourceLabel),
        );
        final quran = find.descendant(
          of: upcomingNight,
          matching: find.text(quranSource),
        );
        final hadith = find.descendant(
          of: upcomingNight,
          matching: find.text(hadithSource),
        );
        final icons = find.descendant(
          of: upcomingNight,
          matching: find.byIcon(Icons.open_in_new_rounded),
        );
        expect(note, findsOneWidget);
        expect(source, findsOneWidget);
        expect(quran, findsOneWidget);
        expect(hadith, findsOneWidget);
        expect(icons, findsNWidgets(2));
        expect(
          find.descendant(of: upcomingNight, matching: find.text('·')),
          findsNWidgets(2),
        );
        expect(
          tester.getCenter(source).dy,
          closeTo(tester.getCenter(quran).dy, 1),
        );
        expect(
          tester.getCenter(quran).dy,
          closeTo(tester.getCenter(hadith).dy, 1),
        );
        expect(
          tester.getTopRight(source).dx,
          lessThan(tester.getTopLeft(quran).dx),
        );
        expect(
          tester.getTopRight(icons.last).dx,
          closeTo(tester.getTopRight(note).dx, 1),
        );
        expect(
          tester.getTopLeft(source).dy - tester.getBottomLeft(note).dy,
          greaterThanOrEqualTo(8),
        );
        final firstDayTimes = calendarTimetable(
          DateTime.utc(2027, 3, 5),
          yesterday: catalog.izTimes(
            catalog.city(77),
            DateTime.utc(2027, 3, 4),
          ),
          today: catalog.izTimes(catalog.city(77), DateTime.utc(2027, 3, 5)),
        );
        expect(
          tester.getTopLeft(nightDetails).dy,
          greaterThan(
            tester
                .getTopLeft(
                  find.text(formatClock(firstDayTimes.last.at, hour12: bs)),
                )
                .dy,
          ),
        );
        final semantics = tester.ensureSemantics();
        final dayLabel = tester
            .getSemantics(find.byKey(const ValueKey('calendar-day.2027-03-05')))
            .getSemanticsData();
        expect(dayLabel.hasAction(SemanticsAction.tap), isTrue);
        expect(
          dayLabel.label,
          contains(bs ? 'Neparne noći ramazana' : 'Odd nights of Ramadan'),
        );
        expect(
          dayLabel.label,
          isNot(contains(bs ? 'neparna noć' : 'odd night')),
        );
        semantics.dispose();
        final qadrCell = tester.widget<InkWell>(
          find.byKey(const ValueKey('calendar-day.2027-03-05')),
        );
        expect(
          find.descendant(
            of: find.byWidget(qadrCell),
            matching: find.byType(Container),
          ),
          findsNWidgets(2),
        );
        final dots = tester.widgetList<Container>(
          find.descendant(
            of: find.byWidget(qadrCell),
            matching: find.byType(Container),
          ),
        );
        expect(dots.every((dot) => dot.constraints!.maxWidth == 9), isTrue);
        expect(
          dots
              .map((dot) => (dot.decoration as BoxDecoration).color)
              .toSet()
              .length,
          2,
        );
        final tomorrow = find.byKey(const ValueKey('calendar-day.2027-03-06'));
        final positionBeforeTap = tester
            .getTopLeft(find.byKey(const ValueKey('calendar-month-picker')))
            .dy;
        await tester.tap(tomorrow);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('calendar-selected-hijri')),
              )
              .data,
          contains(bs ? '27. Ramazan 1448.' : '27 Ramadan 1448'),
        );
        expect(
          tester
              .widget<IconButton>(todayButton)
              .style!
              .foregroundColor!
              .resolve({}),
          palette.secondary,
        );
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('calendar-month-picker')))
              .dy,
          positionBeforeTap,
          reason: 'Selecting a day must not scroll away from the calendar',
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('calendar-legend-highlight.ramadan')),
              )
              .decoration,
          isNotNull,
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('calendar-legend-highlight.qadr')),
              )
              .decoration,
          isNull,
        );
        final selectedHeading = find.text(
          labels.date(DateTime.utc(2027, 3, 6)).toUpperCase(),
        );
        await tester.scrollUntilVisible(
          selectedHeading,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(selectedHeading);
        await tester.pumpAndSettle();
        expect(selectedHeading, findsOneWidget);
        expect(tester.getTopLeft(selectedHeading).dy, inInclusiveRange(0, 800));
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('occasion.ramadan.2027-02-08.list')),
              )
              .decoration,
          isNotNull,
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('occasion.qadr.2027-03-05.list')),
              )
              .decoration,
          isNull,
        );
        expect(tester.takeException(), isNull);
        final times = calendarTimetable(
          DateTime.utc(2027, 3, 6),
          yesterday: catalog.izTimes(
            catalog.city(77),
            DateTime.utc(2027, 3, 5),
          ),
          today: catalog.izTimes(catalog.city(77), DateTime.utc(2027, 3, 6)),
        );
        final fajr = times.firstWhere((time) => time.kind == PrayerKind.fajr);
        expect(find.text(formatClock(fajr.at, hour12: bs)), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar-month-picker')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('calendar-month-picker')));
        await tester.pumpAndSettle();
        expect(
          find.text(bs ? 'Odaberi mjesec' : 'Choose month'),
          findsOneWidget,
        );
        await tester.tap(find.text(bs ? 'Odustani' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(
          find.text('${labels.month(3)} 2027'),
          findsOneWidget,
          reason: 'Cancel must keep the current month',
        );
        await tester.tap(find.byKey(const ValueKey('calendar-month-picker')));
        await tester.pumpAndSettle();
        final monthWheel = find.byKey(const ValueKey('calendar-month-wheel'));
        final yearWheel = find.byKey(const ValueKey('calendar-year-wheel'));
        expect(
          tester.getSize(monthWheel).height,
          tester.widget<ListWheelScrollView>(monthWheel).itemExtent * 3,
        );
        await tester.drag(monthWheel, const Offset(0, -80));
        await tester.pumpAndSettle();
        await tester.drag(yearWheel, const Offset(0, -80));
        await tester.pumpAndSettle();
        final monthIndex =
            (tester.widget<ListWheelScrollView>(monthWheel).controller!
                    as FixedExtentScrollController)
                .selectedItem;
        final yearIndex =
            (tester.widget<ListWheelScrollView>(yearWheel).controller!
                    as FixedExtentScrollController)
                .selectedItem;
        expect(monthIndex, greaterThan(2));
        expect(yearIndex, greaterThan(127));
        await tester.tap(find.text(bs ? 'Odaberi' : 'Select'));
        await tester.pumpAndSettle();
        expect(
          find.text('${labels.month(monthIndex + 1)} ${yearIndex + 1900}'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final upcoming = find.byKey(const ValueKey('upcoming.fitr.2027-03-09'));
        await tester.scrollUntilVisible(
          upcoming,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(upcoming);
        await tester.pumpAndSettle();
        await tester.tap(upcoming);
        await tester.pumpAndSettle();
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('calendar-month-picker')))
              .dy,
          inInclusiveRange(0, 800),
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('calendar-legend-highlight.fitr')),
              )
              .decoration,
          isNotNull,
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('occasion.fitr.2027-03-09.list')),
              )
              .decoration,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar-legend.qadr')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('calendar-legend.qadr')));
        await tester.pumpAndSettle();
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('calendar-month-picker')))
              .dy,
          inInclusiveRange(0, 800),
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('calendar-legend-highlight.qadr')),
              )
              .decoration,
          isNotNull,
        );
        expect(
          tester
              .widget<Container>(
                find.byKey(const ValueKey('occasion.qadr.2027-03-05.list')),
              )
              .decoration,
          isNotNull,
        );
        expect(
          find.byKey(const ValueKey('upcoming.qadr.2027-03-05')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('upcoming.qadr.2027-03-07')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('upcoming.sacredMonths.2027-04-08')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('upcoming.sacredMonths.2027-05-07')),
          findsOneWidget,
        );
        final sacredLegend = find.byKey(
          const ValueKey('calendar-legend.sacredMonths'),
        );
        await tester.ensureVisible(sacredLegend);
        await tester.pumpAndSettle();
        await tester.tap(sacredLegend);
        await tester.pumpAndSettle();
        expect(find.text('${labels.month(4)} 2027'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-legend.sacredMonths')),
            matching: find.text(bs ? 'Sveti mjeseci' : 'Sacred months'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Početak redžeba'), findsNothing);
        final markedDay = find.byKey(const ValueKey('calendar-day.2027-04-09'));
        final material = tester.widget<Material>(
          find.ancestor(of: markedDay, matching: find.byType(Material)).first,
        );
        expect(
          (material.shape! as RoundedRectangleBorder).side,
          BorderSide.none,
        );
        final dot = tester.widget<Container>(
          find.descendant(of: markedDay, matching: find.byType(Container)),
        );
        expect(dot.constraints!.maxWidth, 9);
        expect((dot.decoration! as BoxDecoration).shape, BoxShape.circle);
        expect(
          tester
              .widget<Container>(
                find.byKey(
                  const ValueKey('calendar-legend-highlight.sacredMonths'),
                ),
              )
              .decoration,
          isNotNull,
        );
        expect(
          find.byKey(const ValueKey('occasion.sacredMonths.2027-04-08.day')),
          findsOneWidget,
        );
        expect(
          find.text(
            bs ? 'Sveti mjesec · Zul-ka’de' : 'Sacred month · Dhu al-Qi’dah',
          ),
          findsNWidgets(2),
        );
        final sacredNote = bs
            ? 'Zul-ka’de je jedan od četiri sveta mjeseca.'
            : 'Dhu al-Qi’dah is one of the four sacred months.';
        final fastNote = bs
            ? 'Najvrjedniji post nakon ramazana'
            : 'The most virtuous fast after Ramadan';
        final sacredSource = bs ? 'Et-Tevba, 36.' : 'At-Tawbah 36';
        final zulqadah = find.byKey(
          const ValueKey('upcoming.sacredMonths.2027-04-08'),
        );
        final muharram = find.byKey(
          const ValueKey('upcoming.sacredMonths.2027-06-06'),
        );
        final sacredDay = find.byKey(
          const ValueKey('occasion.sacredMonths.2027-04-08.day'),
        );
        expect(
          find.descendant(
            of: sacredDay,
            matching: find.textContaining(sacredNote),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: zulqadah,
            matching: find.textContaining(sacredNote),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: zulqadah,
            matching: find.textContaining(fastNote),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: zulqadah, matching: find.text(sacredSource)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: muharram,
            matching: find.textContaining(fastNote),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: muharram, matching: find.text('Muslim 1163')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: muharram,
            matching: find.textContaining(
              bs
                  ? 'Muharrem je jedan od četiri sveta mjeseca.'
                  : 'Muharram is one of the four sacred months.',
            ),
          ),
          findsOneWidget,
        );
        final arafahNote = bs
            ? 'Dan Arefata je dan u kojem hadžije stoje na Arefatu.'
            : 'The Day of Arafah is the day the pilgrims stand at Arafah.';
        final arafah = find.byKey(const ValueKey('upcoming.arafah.2027-05-15'));
        expect(
          find.descendant(
            of: arafah,
            matching: find.textContaining(arafahNote),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: arafah,
            matching: find.textContaining(
              bs
                  ? 'Post dana Arefata briše grijehe prethodne i naredne godine.'
                  : 'Fasting the Day of Arafah expiates the sins of the previous year and the coming year.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: arafah, matching: find.text('Muslim 1162')),
          findsOneWidget,
        );
        expect(find.text('Tirmizi 761'), bs ? findsOneWidget : findsNothing);
        expect(find.text('Tirmidhi 761'), bs ? findsNothing : findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-grid')),
            matching: find.textContaining(arafahNote),
          ),
          findsNothing,
        );
        final ashuraNote = bs
            ? 'Dan Ašure je dan u kojem je Allah spasio Musaa i njegov narod.'
            : 'The Day of Ashura is the day on which Allah saved Musa and his people.';
        final ashura = find.byKey(const ValueKey('upcoming.ashura.2027-06-15'));
        expect(
          find.descendant(
            of: ashura,
            matching: find.textContaining(ashuraNote),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: ashura,
            matching: find.textContaining(
              bs
                  ? 'Post dana Ašure briše grijehe prethodne godine.'
                  : 'Fasting the day of Ashura expiates the sins of the previous year.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: ashura, matching: find.text('Buharija 2004')),
          bs ? findsOneWidget : findsNothing,
        );
        expect(
          find.descendant(of: ashura, matching: find.text('Bukhari 2004')),
          bs ? findsNothing : findsOneWidget,
        );
        expect(
          find.descendant(of: ashura, matching: find.text('Muslim 1162')),
          findsOneWidget,
        );
        expect(find.text(bs ? 'Dan Ašure' : 'Day of Ashura'), findsWidgets);
        final reminderHeading = find.text(
          (bs ? 'Kalendarski podsjetnici' : 'Calendar reminders').toUpperCase(),
        );
        final sourceNote = find.textContaining(
          bs
              ? 'Datumi odabranih mubarek dana određeni'
              : 'The dates of the selected blessed days',
        );
        await tester.ensureVisible(reminderHeading);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(reminderHeading).dy,
          greaterThan(tester.getBottomLeft(ashura).dy),
        );
        expect(
          tester.getTopLeft(sourceNote).dy,
          greaterThan(tester.getBottomLeft(ashura).dy),
        );
        expect(
          tester.getBottomLeft(sourceNote).dy,
          lessThan(tester.getTopLeft(reminderHeading).dy),
        );
        expect(
          find.byKey(const ValueKey('calendar.ramadan.dayBefore')),
          findsOneWidget,
        );
        final whiteLegend = find.byKey(
          const ValueKey('calendar-legend.whiteDays'),
        );
        expect(
          find.descendant(
            of: whiteLegend,
            matching: find.text(bs ? 'Bijeli dani' : 'White Days'),
          ),
          findsOneWidget,
        );
        Finder whiteUpcoming() => find.byWidgetPredicate(
          (widget) =>
              widget is InkWell &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'upcoming.whiteDays.',
              ),
        );
        expect(whiteUpcoming(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('upcoming.whiteDays.2027-03-21')),
          findsOneWidget,
        );
        await tester.ensureVisible(whiteLegend);
        await tester.pumpAndSettle();
        await tester.tap(whiteLegend);
        await tester.pumpAndSettle();
        final whiteDay = find.byKey(
          const ValueKey('occasion.whiteDays.2027-03-21.day'),
        );
        expect(
          find.descendant(
            of: whiteDay,
            matching: find.text(
              bs ? 'Bijeli dani · Ševval' : 'White Days · Shawwal',
            ),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('calendar-day.2027-03-24')));
        await tester.pumpAndSettle();
        expect(whiteDay, findsNothing);

        now = DateTime.utc(2027, 4, 21, 12);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(whiteUpcoming(), findsOneWidget);
        final april = find.byKey(
          const ValueKey('upcoming.whiteDays.2027-04-20'),
        );
        expect(april, findsOneWidget);
        expect(
          find.descendant(
            of: april,
            matching: find.text(bs ? 'U toku' : 'Ongoing'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(april);
        await tester.pumpAndSettle();
        await tester.tap(april);
        await tester.pumpAndSettle();
        final overlap = find.byKey(const ValueKey('calendar-day.2027-04-20'));
        expect(
          tester
              .widgetList<Container>(
                find.descendant(of: overlap, matching: find.byType(Container)),
              )
              .length,
          2,
        );
        final whiteSemantics = tester.ensureSemantics();
        expect(
          tester.getSemantics(overlap).label,
          contains(bs ? 'Bijeli dani' : 'White Days'),
        );
        whiteSemantics.dispose();
        now = DateTime.utc(2027, 4, 23, 12);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(whiteUpcoming(), findsOneWidget);
        final hijjah = find.byKey(
          const ValueKey('upcoming.whiteDays.2027-05-20'),
        );
        expect(hijjah, findsOneWidget);
        expect(
          find.descendant(
            of: hijjah,
            matching: find.textContaining(
              bs ? 'dana tešrika' : 'day of Tashreeq',
            ),
          ),
          findsOneWidget,
        );

        now = DateTime.utc(2027, 2, 21, 12);
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        final ramadanWhite = find.byKey(
          const ValueKey('upcoming.whiteDays.2027-02-20'),
        );
        expect(whiteUpcoming(), findsOneWidget);
        expect(
          find.descendant(
            of: ramadanWhite,
            matching: find.textContaining(
              bs
                  ? 'Post tih dana je preporučen i potvrđen hadisima.'
                  : 'Fasting on these days is recommended and supported by hadith.',
            ),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(ramadanWhite);
        await tester.pumpAndSettle();
        await tester.tap(ramadanWhite);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('occasion.whiteDays.2027-02-20.day')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('occasion.ramadan.2027-02-08.day')),
          findsOneWidget,
        );
        final ramadanDay = find.byKey(
          const ValueKey('calendar-day.2027-02-20'),
        );
        expect(
          tester
              .widgetList<Container>(
                find.descendant(
                  of: ramadanDay,
                  matching: find.byType(Container),
                ),
              )
              .length,
          2,
        );
        expect(
          find.byKey(const ValueKey('calendar.whiteDays.dayBefore')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar.whiteDays.onDate')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        occasions.dispose();
        reminders.dispose();
      }
    },
  );
}
