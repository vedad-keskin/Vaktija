/*
 * praytimes.py: Prayer Times Calculator (ver 2.3)
 * Copyright (C) 2007-2011 PrayTimes.org
 * Python Code: Saleem Shafi, Hamid Zarrabi-Zadeh
 * Original js Code: Hamid Zarrabi-Zadeh
 * License: GNU LGPL v3.0
 *
 * TERMS OF USE:
 * Permission is granted to use this code, with or without modification, in any
 * website or application provided that credit is given to the original work
 * with a link back to PrayTimes.org. This program is distributed in the hope
 * that it will be useful, but WITHOUT ANY WARRANTY.
 * PLEASE DO NOT REMOVE THIS COPYRIGHT BLOCK.
 *
 * Dart adaptation of the web's fixed 14.6 degree calculation. Pinned source:
 * https://github.com/abodehq/Pray-Times/blob/465910d8431d2cefc91419e0e0b15db07b7fe21f/Code/v2/python/praytimes.py
 */
import 'dart:math' as math;

import 'timetable.dart';

const _radians = math.pi / 180;
double _sin(double angle) => math.sin(angle * _radians);
double _cos(double angle) => math.cos(angle * _radians);
double _tan(double angle) => math.tan(angle * _radians);
double _mod(double value, double period) =>
    ((value % period) + period) % period;

({double declination, double equation}) _sunPosition(double julianDay) {
  final days = julianDay - 2451545;
  final anomaly = _mod(357.529 + 0.98560028 * days, 360);
  final meanLongitude = _mod(280.459 + 0.98564736 * days, 360);
  final longitude = _mod(
    meanLongitude + 1.915 * _sin(anomaly) + 0.02 * _sin(2 * anomaly),
    360,
  );
  final obliquity = 23.439 - 0.00000036 * days;
  final ascension =
      math.atan2(_cos(obliquity) * _sin(longitude), _cos(longitude)) /
      _radians /
      15;
  return (
    declination: math.asin(_sin(obliquity) * _sin(longitude)) / _radians,
    equation: meanLongitude / 15 - _mod(ascension, 24),
  );
}

/// Six prayers plus the originating evening's dated midnight/last-third markers.
List<PrayerTime> anglePrayerTimes(PrayerCity city, DateTime day) {
  final latitude = city.latitude;
  final longitude = city.longitude;
  if (!latitude.isFinite ||
      latitude.abs() > 90 ||
      !longitude.isFinite ||
      longitude.abs() > 180) {
    throw RangeError('Invalid prayer coordinates');
  }
  final date = DateTime.utc(day.year, day.month, day.day, 12);
  final julianDay =
      date.millisecondsSinceEpoch / Duration.millisecondsPerDay +
      2440587 -
      longitude / 360;
  double noon(double estimate) =>
      _mod(12 - _sunPosition(julianDay + estimate / 24).equation, 24);
  double sunAngle(double angle, double estimate, [int direction = 1]) {
    final declination = _sunPosition(julianDay + estimate / 24).declination;
    final arc =
        (-_sin(angle) - _sin(declination) * _sin(latitude)) /
        (_cos(declination) * _cos(latitude));
    return noon(estimate) + direction * math.acos(arc) / _radians / 15;
  }

  final declination = _sunPosition(julianDay + 13 / 24).declination;
  final asrAngle =
      -math.atan(1 / (1 + _tan((latitude - declination).abs()))) / _radians;
  final offset =
      sarajevoAt(day, 720).timeZoneOffset.inMinutes / 60 - longitude / 15;
  // ponytail: no polar fallback; our BiH/Sandzak cities reach 14.6 degrees year-round.
  // Add an explicitly chosen high-latitude rule if the supported region expands.
  final hours = [
    sunAngle(14.6, 5, -1),
    sunAngle(0.833, 6, -1),
    noon(12),
    sunAngle(asrAngle, 13),
    sunAngle(0.833, 18),
    sunAngle(14.6, 18),
  ];
  if (hours.any((hour) => !hour.isFinite)) {
    throw RangeError(
      'Prayer angle is not reached on this date at this location',
    );
  }
  final minutes = hours.map((hour) {
    // Keep v2's order of operations when rounding to the nearest minute.
    final rounded = _mod(hour + offset + 0.5 / 60, 24);
    final h = rounded.floor();
    return h * 60 + ((rounded - h) * 60).floor();
  }).toList();
  final night = 1440 - minutes[4] + minutes[0];
  final markers = [
    minutes[4] + (night / 2).floor(),
    minutes[4] + (2 * night / 3).floor(),
  ];
  return sortTimetable([
    for (var i = 0; i < 6; i++)
      PrayerTime(
        PrayerKind.values[i],
        sarajevoAt(day, minutes[i]),
        padHours: true,
      ),
    for (var i = 0; i < markers.length; i++)
      PrayerTime(
        PrayerKind.values[i + 6],
        sarajevoAt(sarajevoDay(day, markers[i] ~/ 1440), markers[i] % 1440),
        padHours: true,
      ),
  ]);
}
