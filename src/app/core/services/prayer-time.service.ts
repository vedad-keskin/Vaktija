import { Injectable, inject } from '@angular/core';
import { Observable, defer, of } from 'rxjs';
import { BS_LABELS, EN_LABELS, type AppLabels } from '../i18n';
import { getAnglePrayerTimes } from './angle-timetable';
import { getIzPrayerTimes } from './iz-timetable';
import { CalculationMethodService } from './calculation-method.service';
import type { LangCode } from './language.service';
import { PrayerTimeData } from '../models/prayer-time.model';
import { Location } from '../models/location.model';
import { sarajevoAt, sarajevoClockSeconds, sarajevoYmd } from '../utils/sarajevo-date';

/** vaktija.ba `vakat` indices → canonical keys */
const PRAYER_KEYS = ['Fajr', 'Sunrise', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'] as const;

/** Localized prayer UI slice for one language */
export interface PrayerTimesLangSnapshot {
  prayerTimes: PrayerTimeData[];
  locationName: string;
  dateLabel: string;
}

export interface PrayerTimesDualLoadResult {
  snapshots: Record<LangCode, PrayerTimesLangSnapshot>;
}

@Injectable({ providedIn: 'root' })
export class PrayerTimeService {
  private readonly methodService = inject(CalculationMethodService);

  /** Both methods calculate locally; the 14.6 choice retains its saved setting. */
  getTodayPrayerTimes(location: Location): Observable<PrayerTimesDualLoadResult> {
    return defer(() => this.getPrayerTimes(location, new Date()));
  }

  getPrayerTimes(location: Location, date: Date): Observable<PrayerTimesDualLoadResult> {
    return defer(() => {
      const { y, m, d } = sarajevoYmd(date);
      const angle = this.methodService.method() === '14.6';
      if (!angle && location.vaktijaId == null) throw new Error('Missing IZ location id');
      const vakat = angle
        ? getAnglePrayerTimes(location.lat, location.lng, y, m, d)
        : getIzPrayerTimes(location.vaktijaId!, y, m, d);
      return of({ snapshots: this.dualSnapshots(vakat, location.name, angle, date) });
    });
  }

  /** Rows belonging to a civil date, including markers from the previous evening. */
  getCalendarPrayerTimes(location: Location, date: Date): Observable<PrayerTimesDualLoadResult> {
    return defer(() => {
      const { y, m, d } = sarajevoYmd(date);
      const day = Date.UTC(y, m - 1, d);
      const angle = this.methodService.method() === '14.6';
      if (!angle && location.vaktijaId == null) throw new Error('Missing IZ location id');
      const times = (civil: number) => {
        const at = new Date(civil);
        const args = [at.getUTCFullYear(), at.getUTCMonth() + 1, at.getUTCDate()] as const;
        return (
          angle
            ? getAnglePrayerTimes(location.lat, location.lng, ...args)
            : getIzPrayerTimes(location.vaktijaId!, ...args)
        ).map((time) => this.timeToMinutes(time));
      };
      const today = times(day);
      const markers: { key: 'Midnight' | 'Lastthird'; minutes: number }[] = [];
      for (const evening of [day - 86_400_000, day]) {
        const prayers = evening === day ? today : times(evening);
        const sunset = prayers[4];
        const start = sarajevoAt(new Date(evening), sunset);
        const night = angle
          ? 1440 - sunset + prayers[0]
          : (sarajevoAt(new Date(evening + 86_400_000), times(evening + 86_400_000)[0]).getTime() -
              start.getTime()) /
            60_000;
        for (const [key, fraction] of [
          ['Midnight', 1 / 2],
          ['Lastthird', 2 / 3],
        ] as const) {
          const elapsed = angle ? Math.floor(night * fraction) : Math.round(night * fraction);
          const at = angle
            ? sarajevoAt(new Date(evening), sunset + elapsed)
            : new Date(start.getTime() + elapsed * 60_000);
          const civil = sarajevoYmd(at);
          if (civil.y === y && civil.m === m && civil.d === d)
            markers.push({ key, minutes: sarajevoClockSeconds(at) / 60 });
        }
      }
      const snapshots = this.dualSnapshots(
        today.map((time) => this.minutesToTime(time)),
        location.name,
        angle,
        date,
      );
      for (const lang of ['bs', 'en'] as const) {
        const labels = lang === 'bs' ? BS_LABELS : EN_LABELS;
        snapshots[lang].prayerTimes = [
          ...snapshots[lang].prayerTimes.filter((time) => !time.isCalculated),
          ...markers.map(({ key, minutes }) => ({
            name: labels.prayerNames[key],
            time: this.minutesToTime(minutes),
            minutes,
            isCalculated: true,
          })),
        ]
          .sort((a, b) => a.minutes - b.minutes)
          .map((time) => ({ ...time, time: time.time.padStart(5, '0') }));
      }
      return of({ snapshots });
    });
  }

  private dualSnapshots(
    vakat: string[],
    locationName: string,
    roundNightDown: boolean,
    date: Date,
  ): Record<LangCode, PrayerTimesLangSnapshot> {
    return {
      bs: {
        prayerTimes: this.buildPrayerTimes(vakat, BS_LABELS, roundNightDown, date),
        locationName,
        dateLabel: this.buildDateLabelFor(BS_LABELS, 'bs', date),
      },
      en: {
        prayerTimes: this.buildPrayerTimes(vakat, EN_LABELS, roundNightDown, date),
        locationName,
        dateLabel: this.buildDateLabelFor(EN_LABELS, 'en', date),
      },
    };
  }

  /** Six salat times from vakat[] plus Midnight / Lastthird derived from Maghrib→Fajr night window. */
  private buildPrayerTimes(
    vakat: string[],
    labels: AppLabels,
    roundNightDown: boolean,
    date: Date,
  ): PrayerTimeData[] {
    if (!Array.isArray(vakat) || vakat.length < 6) {
      throw new Error('Invalid prayer timetable');
    }

    const friday = this.isFridaySarajevo(date);

    const baseTimes: PrayerTimeData[] = PRAYER_KEYS.map((key, i) => {
      const cleanTime = this.cleanTime(vakat[i]);
      const name =
        key === 'Dhuhr' && friday ? labels.dhuhrFridayName : (labels.prayerNames[key] ?? key);
      return {
        name,
        time: cleanTime,
        minutes: this.timeToMinutes(cleanTime),
        isCalculated: false,
      };
    });

    const fajrMin = this.timeToMinutes(this.cleanTime(vakat[0]));
    const maghribMin = this.timeToMinutes(this.cleanTime(vakat[4]));

    // Reference 14.6 timetables use displayed, same-day Fajr/Maghrib and floor.
    // IZ retains its existing nearest-minute rule.
    const roundNight = roundNightDown ? Math.floor : Math.round;
    const nightMinutes = 24 * 60 - maghribMin + fajrMin;
    const midnightMin = roundNight(maghribMin + nightMinutes / 2) % (24 * 60);
    const lastThirdMin = roundNight(maghribMin + (2 * nightMinutes) / 3) % (24 * 60);

    const midnightTime = this.minutesToTime(midnightMin);
    const lastThirdTime = this.minutesToTime(lastThirdMin);

    const midnightEntry: PrayerTimeData = {
      name: labels.prayerNames['Midnight'] ?? 'Midnight',
      time: midnightTime,
      minutes: midnightMin,
      isCalculated: true,
    };

    const lastThirdEntry: PrayerTimeData = {
      name: labels.prayerNames['Lastthird'] ?? 'Lastthird',
      time: lastThirdTime,
      minutes: lastThirdMin,
      isCalculated: true,
    };

    return [...baseTimes, midnightEntry, lastThirdEntry].sort((a, b) => a.minutes - b.minutes);
  }

  /** Friday in Europe/Sarajevo (Podne vs Jumu'a label). */
  private isFridaySarajevo(now = new Date()): boolean {
    const wd = new Intl.DateTimeFormat('en-US', {
      weekday: 'short',
      timeZone: 'Europe/Sarajevo',
    }).format(now);
    return wd.startsWith('Fri');
  }

  private buildDateLabelFor(labels: AppLabels, lang: LangCode, date: Date): string {
    const { y, m, d } = sarajevoYmd(date);
    const day = labels.dayNames[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
    const month = labels.monthNames[m - 1];

    if (lang === 'en') {
      return `${day}, ${d} ${month} ${y}`;
    }
    return `${day}, ${d}. ${month} ${y}.`;
  }

  private cleanTime(raw: string): string {
    return raw.replace(/\s*\(.*\)$/, '').trim();
  }

  private timeToMinutes(time: string): number {
    const [hours, minutes] = time.split(':').map(Number);
    return hours * 60 + minutes;
  }

  private minutesToTime(totalMinutes: number): string {
    const normalized = ((totalMinutes % (24 * 60)) + 24 * 60) % (24 * 60);
    const h = Math.floor(normalized / 60);
    const m = normalized % 60;
    return `${h}:${m.toString().padStart(2, '0')}`;
  }
}
