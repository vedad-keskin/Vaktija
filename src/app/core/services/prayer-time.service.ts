import { Injectable, inject } from '@angular/core';
import { Observable, defer, of } from 'rxjs';
import { BS_LABELS, EN_LABELS, type AppLabels } from '../i18n';
import { getAnglePrayerTimes } from './angle-timetable';
import { getIzPrayerTimes } from './iz-timetable';
import { CalculationMethodService } from './calculation-method.service';
import type { LangCode } from './language.service';
import { PrayerTimeData } from '../models/prayer-time.model';
import { Location } from '../models/location.model';
import { sarajevoYmd } from '../utils/sarajevo-date';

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
    return defer(() => {
      const { y, m, d } = sarajevoYmd();
      const angle = this.methodService.method() === '14.6';
      if (!angle && location.vaktijaId == null) throw new Error('Missing IZ location id');
      const vakat = angle
        ? getAnglePrayerTimes(location.lat, location.lng, y, m, d)
        : getIzPrayerTimes(location.vaktijaId!, y, m, d);
      return of({ snapshots: this.dualSnapshots(vakat, location.name, angle) });
    });
  }

  private dualSnapshots(
    vakat: string[],
    locationName: string,
    roundNightDown: boolean,
  ): Record<LangCode, PrayerTimesLangSnapshot> {
    return {
      bs: {
        prayerTimes: this.buildPrayerTimes(vakat, BS_LABELS, roundNightDown),
        locationName,
        dateLabel: this.buildDateLabelFor(BS_LABELS, 'bs'),
      },
      en: {
        prayerTimes: this.buildPrayerTimes(vakat, EN_LABELS, roundNightDown),
        locationName,
        dateLabel: this.buildDateLabelFor(EN_LABELS, 'en'),
      },
    };
  }

  /** Six salat times from vakat[] plus Midnight / Lastthird derived from Maghrib→Fajr night window. */
  private buildPrayerTimes(vakat: string[], labels: AppLabels, roundNightDown: boolean): PrayerTimeData[] {
    if (!Array.isArray(vakat) || vakat.length < 6) {
      throw new Error('Invalid prayer timetable');
    }

    const friday = this.isFridaySarajevo();

    const baseTimes: PrayerTimeData[] = PRAYER_KEYS.map((key, i) => {
      const cleanTime = this.cleanTime(vakat[i]);
      const name =
        key === 'Dhuhr' && friday
          ? labels.dhuhrFridayName
          : labels.prayerNames[key] ?? key;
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
    const midnightMin =
      roundNight(maghribMin + nightMinutes / 2) % (24 * 60);
    const lastThirdMin =
      roundNight(maghribMin + (2 * nightMinutes) / 3) % (24 * 60);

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

    return [...baseTimes, midnightEntry, lastThirdEntry].sort(
      (a, b) => a.minutes - b.minutes,
    );
  }

  /** Friday in Europe/Sarajevo (Podne vs Jumu'a label). */
  private isFridaySarajevo(now = new Date()): boolean {
    const wd = new Intl.DateTimeFormat('en-US', {
      weekday: 'short',
      timeZone: 'Europe/Sarajevo',
    }).format(now);
    return wd.startsWith('Fri');
  }

  private buildDateLabelFor(labels: AppLabels, lang: LangCode): string {
    const { y, m, d } = sarajevoYmd();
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
