import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaktija/features/prayer_times/angle_timetable.dart';
import 'package:vaktija/features/prayer_times/prayer_repository.dart';
import 'package:vaktija/features/prayer_times/timetable.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final reference =
      jsonDecode(
            File(
              '../src/app/core/services/fixtures/vaktija-dev.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  for (final cityData in reference['cities'] as List) {
    test('matches all 2,920 reference times for ${cityData['name']}', () {
      final city = PrayerCity(
        77,
        cityData['name'] as String,
        (cityData['latitude'] as num).toDouble(),
        (cityData['longitude'] as num).toDouble(),
      );
      final days = cityData['days'] as List;
      expect(days, hasLength(365));
      for (var i = 0; i < days.length; i++) {
        final day = DateTime.utc(reference['year'] as int, 1, i + 1);
        final times = anglePrayerTimes(city, day);
        final lookup = {for (final time in times) time.kind: time};
        expect(
          PrayerKind.values.map((kind) => lookup[kind]!.time).toList(),
          days[i],
          reason: '${city.name} ${dayKey(day)}',
        );
        final maghrib = lookup[PrayerKind.maghrib]!.at;
        for (final kind in PrayerKind.values) {
          final at = lookup[kind]!.at;
          if (kind.isNightMarker) {
            expect(at.isAfter(maghrib), isTrue);
            expect([
              dayKey(day),
              dayKey(sarajevoDay(day, 1)),
            ], contains(dayKey(at)));
          } else {
            expect(dayKey(at), dayKey(day));
          }
        }
      }
    });
  }

  test(
    'uses web coordinates and calculates uncached dates without network or losing settings',
    () async {
      final catalog = await PrayerCatalog.load();
      for (final row in reference['cityAudit'] as List) {
        final city = catalog.city(row['vaktijaId'] as int);
        expect(
          [city.latitude, city.longitude],
          [row['lat'], row['lng']],
          reason: city.name,
        );
      }
      SharedPreferences.setMockInitialValues({
        'aladhan.77': 'obsolete',
        'aladhan.77.2026-12-02': 'obsolete',
        'city': 77,
        'method': 'angle',
        'theme': 'dark',
        'clock': '12',
        'prayerReminders': '{"enabled":["fajr.10"]}',
      });
      final prefs = await SharedPreferences.getInstance();
      final saved = {
        for (final key in prefs.getKeys())
          if (!key.startsWith('aladhan.')) key: prefs.get(key),
      };
      await HttpOverrides.runZoned(() async {
        final repo = PrayerRepository(catalog, prefs);
        for (final date in [
          DateTime(2024, 2, 29),
          DateTime(2026, 12, 2),
          DateTime(2030, 1, 1),
        ]) {
          expect(
            await repo.load(catalog.city(77), PrayerMethod.angle, date),
            hasLength(8),
          );
        }
      }, createHttpClient: (_) => throw StateError('Network must not be used'));
      expect(prefs.getKeys().any((key) => key.startsWith('aladhan.')), isFalse);
      for (final entry in saved.entries) {
        expect(prefs.get(entry.key), entry.value);
      }
    },
  );

  test(
    'night events retain their dates and elapsed countdown across both DST transitions',
    () {
      const city = PrayerCity(77, 'Sarajevo', 43.8563, 18.4131);
      for (final transition in [
        DateTime.utc(2026, 3, 29, 1),
        DateTime.utc(2026, 10, 25, 1),
      ]) {
        PrayerInterval interval(DateTime instant) {
          final day = sarajevoDay(sarajevoTime(instant));
          return PrayerInterval.find(
            instant,
            yesterday: anglePrayerTimes(city, sarajevoDay(day, -1)),
            today: anglePrayerTimes(city, day),
            tomorrow: anglePrayerTimes(city, sarajevoDay(day, 1)),
          )!;
        }

        final before = interval(
          transition.subtract(const Duration(seconds: 1)),
        );
        final after = interval(transition);
        expect(before.next.at, after.next.at);
        expect(before.remaining, after.remaining + 1);
        final midnight = sarajevoDay(sarajevoTime(transition));
        expect(
          interval(midnight.subtract(const Duration(seconds: 1))).next.at,
          interval(midnight).next.at,
        );
      }
      final invalid = PrayerCity(0, 'Invalid', double.nan, 18);
      expect(() => anglePrayerTimes(invalid, DateTime(2026)), throwsRangeError);
      expect(
        () => anglePrayerTimes(
          const PrayerCity(0, 'Polar', 80, 18),
          DateTime(2026, 6, 21),
        ),
        throwsRangeError,
      );
    },
  );
}
