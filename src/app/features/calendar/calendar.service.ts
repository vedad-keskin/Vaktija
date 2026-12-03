import { Injectable, computed, signal } from '@angular/core';
import {
  DAY,
  calendarOccasions,
  parseHijri,
  parseOccasionYear,
  type HijriCalendar,
  type OccasionYear,
} from './occasions';

@Injectable({ providedIn: 'root' })
export class CalendarService {
  readonly years = signal<Record<number, OccasionYear>>({});
  readonly hijri = signal<HijriCalendar | null>(null);
  readonly events = computed(() => calendarOccasions(Object.values(this.years()), this.hijri()));
  readonly errors = signal<string[]>([]);
  readonly loading = signal<string[]>([]);
  private readonly checked = new Map<string, number>();
  private readonly pending = new Map<string, Promise<void>>();
  private opening?: Promise<void>;

  open(): Promise<void> {
    return (this.opening ??= this.loadBundle().catch(() => {
      this.opening = undefined;
      this.errors.update((errors) => [...new Set([...errors, 'bundle'])]);
    }));
  }

  private async loadBundle(): Promise<void> {
    const [occasions, hijri] = await Promise.all([
      this.read('/assets/calendar/occasions.json'),
      this.read('/assets/calendar/hijri.json'),
    ]);
    const years: Record<number, OccasionYear> = {};
    for (const [key, value] of Object.entries(occasions))
      years[Number(key)] = parseOccasionYear(value, Number(key));
    this.years.set(years);
    this.hijri.set(parseHijri(hijri));
    for (const key of ['hijri', ...Array.from({ length: 6 }, (_, i) => String(2026 + i))]) {
      try {
        const saved = JSON.parse(localStorage.getItem(`vaktija_calendar.v1.${key}`) ?? 'null');
        if (saved) {
          this.apply(key, saved.data);
          if (Number.isFinite(saved.checkedAt)) this.checked.set(key, saved.checkedAt);
        }
      } catch {
        /* Keep bundled dates if storage is unavailable or corrupt. */
      }
    }
    this.errors.update((errors) => errors.filter((key) => key !== 'bundle'));
  }

  async refresh(years: number[], force = false): Promise<void> {
    await this.open();
    await Promise.all(
      ['hijri', ...new Set(years.filter((year) => year >= 2026 && year <= 2031).map(String))].map(
        (key) => this.refreshOne(key, force),
      ),
    );
  }

  private refreshOne(key: string, force: boolean): Promise<void> {
    const running = this.pending.get(key);
    if (running) return running;
    const now = Date.now();
    const checked = this.checked.get(key);
    if (!force && checked !== undefined && now >= checked && now - checked < DAY)
      return Promise.resolve();
    this.loading.update((keys) => [...keys, key]);
    const request = this.read(
      `https://time.bumba.tr/api/v1/${key === 'hijri' ? 'hijri' : `holidays/${key}`}.json`,
    )
      .then((data) => {
        this.apply(key, data);
        this.checked.set(key, now);
        this.errors.update((keys) => keys.filter((value) => value !== key));
        try {
          localStorage.setItem(
            `vaktija_calendar.v1.${key}`,
            JSON.stringify({ data, checkedAt: now }),
          );
        } catch {
          /* A full or disabled cache must not hide valid dates. */
        }
      })
      .catch(() => this.errors.update((keys) => [...new Set([...keys, key])]))
      .finally(() => {
        this.pending.delete(key);
        this.loading.update((keys) => keys.filter((value) => value !== key));
      });
    this.pending.set(key, request);
    return request;
  }

  private apply(key: string, data: unknown): void {
    if (key === 'hijri') this.hijri.set(parseHijri(data));
    else {
      const year = parseOccasionYear(data, Number(key));
      this.years.update((years) => ({ ...years, [key]: year }));
    }
  }

  private async read(url: string): Promise<Record<string, unknown>> {
    const response = await fetch(url, { signal: AbortSignal.timeout(10_000) });
    if (!response.ok) throw new Error('Calendar unavailable');
    return response.json();
  }
}
