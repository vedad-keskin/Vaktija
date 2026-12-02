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
 * TypeScript adaptation of the six prayer calculations, fixed to our 14.6°
 * configuration. Source pinned at:
 * https://github.com/abodehq/Pray-Times/blob/465910d8431d2cefc91419e0e0b15db07b7fe21f/Code/v2/python/praytimes.py
 */

const radians = Math.PI / 180;
const sin = (degrees: number) => Math.sin(degrees * radians);
const cos = (degrees: number) => Math.cos(degrees * radians);
const tan = (degrees: number) => Math.tan(degrees * radians);
const mod = (value: number, period: number) => ((value % period) + period) % period;
const sarajevoHour = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Sarajevo',
  hour: 'numeric',
  hourCycle: 'h23',
});

function sunPosition(julianDay: number) {
  const days = julianDay - 2451545;
  const anomaly = mod(357.529 + 0.98560028 * days, 360);
  const meanLongitude = mod(280.459 + 0.98564736 * days, 360);
  const longitude = mod(meanLongitude + 1.915 * sin(anomaly) + 0.02 * sin(2 * anomaly), 360);
  const obliquity = 23.439 - 0.00000036 * days;
  const ascension = Math.atan2(cos(obliquity) * sin(longitude), cos(longitude)) / radians / 15;
  return {
    declination: Math.asin(sin(obliquity) * sin(longitude)) / radians,
    equation: meanLongitude / 15 - mod(ascension, 24),
  };
}

/** Fajr, sunrise, Dhuhr, Asr, Maghrib, Isha, in Europe/Sarajevo wall time. */
export function getAnglePrayerTimes(
  latitude: number,
  longitude: number,
  year: number,
  month: number,
  day: number,
): string[] {
  const date = new Date(Date.UTC(year, month - 1, day, 12));
  if (
    !Number.isFinite(latitude) ||
    Math.abs(latitude) > 90 ||
    !Number.isFinite(longitude) ||
    Math.abs(longitude) > 180 ||
    date.getUTCFullYear() !== year ||
    date.getUTCMonth() + 1 !== month ||
    date.getUTCDate() !== day
  )
    throw new RangeError('Invalid prayer coordinates or date');

  // Gregorian midnight in Julian days, adjusted for the observer's longitude.
  const julianDay = date.getTime() / 86400000 + 2440587 - longitude / 360;
  const noon = (estimate: number) => mod(12 - sunPosition(julianDay + estimate / 24).equation, 24);
  const sunAngle = (angle: number, estimate: number, direction = 1) => {
    const { declination } = sunPosition(julianDay + estimate / 24);
    const arc =
      (-sin(angle) - sin(declination) * sin(latitude)) / (cos(declination) * cos(latitude));
    return noon(estimate) + (direction * Math.acos(arc)) / radians / 15;
  };
  const { declination } = sunPosition(julianDay + 13 / 24);
  const asrAngle = -Math.atan(1 / (1 + tan(Math.abs(latitude - declination)))) / radians;
  const offset = Number(sarajevoHour.format(date)) - 12 - longitude / 15;

  // ponytail: no polar fallback; our BiH/Sandžak cities reach 14.6° year-round.
  // Add an explicitly chosen high-latitude rule if the supported region expands.
  const hours = [
    sunAngle(14.6, 5, -1),
    sunAngle(0.833, 6, -1),
    noon(12),
    sunAngle(asrAngle, 13),
    sunAngle(0.833, 18),
    sunAngle(14.6, 18),
  ];
  if (hours.some((hour) => !Number.isFinite(hour))) {
    throw new RangeError('Prayer angle is not reached on this date at this location');
  }
  return hours.map((hour) => {
    // Preserve v2's nearest-minute formatting, including its order of operations.
    const rounded = mod(hour + offset + 0.5 / 60, 24);
    const h = Math.floor(rounded);
    const m = Math.floor((rounded - h) * 60);
    return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
  });
}
