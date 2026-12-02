import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'angle_timetable.dart';
import 'timetable.dart';

class PrayerRepository {
  PrayerRepository(this.catalog, this.preferences, {this._clock = sarajevoNow});

  final PrayerCatalog catalog;
  final SharedPreferences preferences;
  final DateTime Function() _clock;
  Future<void>? _cacheRetirement;

  DateTime now() => sarajevoTime(_clock());

  Future<List<PrayerTime>> load(
    PrayerCity city,
    PrayerMethod method,
    DateTime day,
  ) async {
    await (_cacheRetirement ??= _retireAladhanCache());
    return method == PrayerMethod.iz
        ? catalog.izTimes(city, day)
        : anglePrayerTimes(city, day);
  }

  Future<void> _retireAladhanCache() async {
    final legacy = RegExp(r'^aladhan\.\d+(?:\.\d{4}-\d{2}-\d{2})?$');
    for (final key in preferences.getKeys().where(legacy.hasMatch)) {
      try {
        await preferences.remove(key);
      } catch (error) {
        // Cache cleanup must not block fresh, locally calculated times.
        debugPrint('Could not retire a legacy prayer cache: $error');
      }
    }
  }
}
