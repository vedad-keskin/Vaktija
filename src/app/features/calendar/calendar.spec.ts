import { TestBed } from '@angular/core/testing';
import { By } from '@angular/platform-browser';
import { provideRouter, Router } from '@angular/router';
import { RouterTestingHarness } from '@angular/router/testing';
import { firstValueFrom } from 'rxjs';
import bundled from '../../../../vaktija_mobile/assets/calendar/occasions.json';
import hijri from '../../../../vaktija_mobile/assets/calendar/hijri.json';
import { routes } from '../../app.routes';
import { BOSNIA_PRESET_CITIES } from '../../core/constants/bosnia-preset-cities.constants';
import { CalculationMethodService } from '../../core/services/calculation-method.service';
import { LanguageService } from '../../core/services/language.service';
import { PrayerTimeService } from '../../core/services/prayer-time.service';
import { sarajevoAt } from '../../core/utils/sarajevo-date';
import { CitySelectorComponent } from '../prayer-times/components/city-selector/city-selector.component';
import { CalendarService } from './calendar.service';
import { moveCalendarMonth } from './calendar.page';
import {
  DAY,
  calendarOccasions,
  contains,
  dateKey,
  hijriMonth,
  parseDate,
  parseHijri,
  parseOccasionYear,
} from './occasions';

const response = (value: unknown) => Promise.resolve(new Response(JSON.stringify(value)));
beforeEach(() => {
  localStorage.clear();
  localStorage.setItem('vaktija_method', 'iz');
  localStorage.setItem('vaktija_lang', 'bs');
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(new Date('2027-03-05T12:00:00Z'));
  vi.stubGlobal(
    'ResizeObserver',
    class {
      observe() {}
      disconnect() {}
    },
  );
  vi.stubGlobal(
    'fetch',
    vi.fn((url: string) =>
      response(
        url.includes('hijri')
          ? hijri
          : url.startsWith('/assets')
            ? bundled
            : (bundled as Record<string, unknown>)[/\d{4}/.exec(url)![0]],
      ),
    ),
  );
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  localStorage.clear();
});

it('matches mobile occasion ranges, all odd nights, Hijri coverage and rejects invalid dates', () => {
  const years = Object.entries(bundled).map(([year, value]) =>
    parseOccasionYear(value, Number(year)),
  );
  const events = calendarOccasions(years, parseHijri(hijri));
  expect(
    events.filter((event) => contains(event, parseDate('2027-03-05'))).map((event) => event.kind),
  ).toEqual(['ramadan', 'qadr']);
  expect(
    events
      .filter((event) => event.kind === 'qadr' && new Date(event.start).getUTCFullYear() === 2027)
      .map((event) => [dateKey(event.start), event.night]),
  ).toEqual([
    ['2027-02-27', 21],
    ['2027-03-01', 23],
    ['2027-03-03', 25],
    ['2027-03-05', 27],
    ['2027-03-07', 29],
  ]);
  const fitr = events.find(
    (event) => event.kind === 'fitr' && dateKey(event.start) === '2027-03-09',
  )!;
  expect(dateKey(fitr.end!)).toBe('2027-03-11');
  expect(contains(fitr, parseDate('2027-03-12'))).toBe(false);
  expect(
    events.filter((event) => contains(event, parseDate('2027-05-15'))).map((event) => event.kind),
  ).toEqual(['arafah', 'sacredMonths']);
  const parsed = parseHijri(hijri);
  expect(hijriMonth(parsed, parseDate('2027-03-05'))).toEqual([parseDate('2027-02-08'), 1448, 9]);
  expect(hijriMonth(parsed, parsed.end)).toBeUndefined();
  expect(() => parseDate('2027-02-30')).toThrow();
  expect(() => parseOccasionYear(bundled['2027'], 2028)).toThrow();
  expect(() => parseOccasionYear({ ...bundled['2027'], events: [] }, 2027)).toThrow();
  expect(() => parseHijri({ ...hijri, months: [...hijri.months].reverse() })).toThrow();
  expect(dateKey(moveCalendarMonth(parseDate('2028-01-31'), 1))).toBe('2028-02-29');
  expect(dateKey(moveCalendarMonth(parseDate('2027-01-31'), 1))).toBe('2027-02-28');
});

it('handles two Ramadan starts and cross-year ranges without inventing an unpublished end', () => {
  const makeYear = (year: number) => {
    const raw = JSON.parse(JSON.stringify(bundled['2027']).replaceAll('2027', String(year)));
    raw.year = year;
    raw.projected = true;
    return raw;
  };
  const replace = (raw: ReturnType<typeof makeYear>, key: string, date: string) => {
    raw.events.find((event: { key: string }) => event.key === key).date = date;
  };
  const first = makeYear(2030),
    next = makeYear(2031);
  first.ramadan = { from: '2030-01-05', to: '2030-02-03' };
  replace(first, 'ramadanStart', '2030-01-05');
  for (let i = 1; i <= 3; i++) replace(first, `rb${i}`, `2030-02-0${i + 3}`);
  first.events.push({ key: 'ramadanStart', date: '2030-12-26' });
  next.ramadan = { from: '2031-12-15', to: null };
  replace(next, 'ramadanStart', '2031-12-15');
  for (let i = 1; i <= 3; i++) replace(next, `rb${i}`, `2031-01-${i + 23}`);
  const events = calendarOccasions([parseOccasionYear(first, 2030), parseOccasionYear(next, 2031)]);
  const ramadans = events.filter((event) => event.kind === 'ramadan');
  expect(ramadans).toHaveLength(3);
  expect(dateKey(ramadans[1].end!)).toBe('2031-01-23');
  expect(contains(ramadans[1], parseDate('2031-01-01'))).toBe(true);
  expect(ramadans[2].end).toBeNull();
  expect(
    events
      .filter(
        (event) =>
          event.kind === 'qadr' &&
          event.start >= parseDate('2031-01-01') &&
          event.start < parseDate('2031-02-01'),
      )
      .map((event) => dateKey(event.start)),
  ).toEqual(['2031-01-14', '2031-01-16', '2031-01-18', '2031-01-20', '2031-01-22']);
});

it('derives monthly white days including Ramadan and omits the prohibited Dhul-Hijjah day', () => {
  const calendar = parseHijri(hijri);
  const ranges = calendarOccasions([], calendar).filter((event) => event.kind === 'whiteDays');
  for (const [start, end] of [
    ['2026-12-22', '2026-12-24'],
    ['2027-01-21', '2027-01-23'],
    ['2027-02-20', '2027-02-22'],
    ['2027-03-21', '2027-03-23'],
    ['2027-04-20', '2027-04-22'],
    ['2027-05-20', '2027-05-21'],
    ['2028-01-10', '2028-01-12'],
  ]) {
    const range = ranges.find((event) => dateKey(event.start) === start)!;
    expect(dateKey(range.end!)).toBe(end);
    expect(contains(range, parseDate(end))).toBe(true);
    expect(contains(range, range.end! + DAY)).toBe(false);
  }
  expect(ranges.some((event) => contains(event, parseDate('2027-05-19')))).toBe(false);
  expect(ranges).toHaveLength(calendar.months.length);
  expect(new Set(ranges.map((event) => event.id)).size).toBe(ranges.length);
  expect(
    ranges.every((event) => event.start >= calendar.months[0][0] && event.end! < calendar.end),
  ).toBe(true);
  expect(calendarOccasions([])).toEqual([]);
  const crossing = parseHijri({
    months: [
      ['2027-12-19', 1449, 6],
      ['2028-01-17', 1449, 7],
      ['2028-02-16', 1449, 8],
    ],
    end: '2028-03-16',
  });
  expect(
    calendarOccasions([], crossing)
      .filter((event) => event.kind === 'whiteDays')
      .map((event) => [dateKey(event.start), dateKey(event.end!)]),
  ).toEqual([
    ['2027-12-31', '2028-01-02'],
    ['2028-01-29', '2028-01-31'],
    ['2028-02-28', '2028-03-01'],
  ]);
});

it('matches mobile civil-day times and previous-night markers across DST, preserving the home timetable', async () => {
  const service = TestBed.inject(PrayerTimeService),
    method = TestBed.inject(CalculationMethodService);
  const city = BOSNIA_PRESET_CITIES.find((city) => city.name === 'Jablanica')!;
  const rows = async (city: (typeof BOSNIA_PRESET_CITIES)[number], date: string) =>
    (await firstValueFrom(service.getCalendarPrayerTimes(city, new Date(`${date}T12:00:00Z`))))
      .snapshots.en.prayerTimes;
  expect((await rows(city, '2026-11-24')).map((row) => row.time)).toEqual([
    '00:57',
    '05:14',
    '06:49',
    '11:37',
    '13:56',
    '16:21',
    '17:46',
    '22:48',
  ]);
  const sarajevo = BOSNIA_PRESET_CITIES.find((city) => city.name === 'Sarajevo')!;
  expect((await rows(sarajevo, '2026-03-29')).find((row) => row.name === 'Last Third')?.time).toBe(
    '00:41',
  );
  expect((await rows(sarajevo, '2026-10-25')).find((row) => row.name === 'Last Third')?.time).toBe(
    '01:43',
  );
  expect(sarajevoAt(new Date('2026-03-29'), 60).toISOString()).toBe('2026-03-29T00:00:00.000Z');
  expect(sarajevoAt(new Date('2026-03-29'), 240).toISOString()).toBe('2026-03-29T02:00:00.000Z');
  const friday = await rows(sarajevo, '2027-03-05');
  const saturday = await rows(sarajevo, '2027-03-06');
  expect(friday.some((row) => row.name.includes('Jumu'))).toBe(true);
  expect(saturday.some((row) => row.name.includes('Jumu'))).toBe(false);
  for (const choice of ['iz', '14.6'] as const) {
    method.setMethod(choice);
    for (const date of ['2026-03-29', '2026-10-25', '2027-01-01', '2028-02-29']) {
      const times = await rows(sarajevo, date);
      expect(times.filter((row) => !row.isCalculated)).toHaveLength(6);
      expect(times.every((row, i) => !i || row.minutes >= times[i - 1].minutes)).toBe(true);
    }
  }
});

it('keeps offline data through corrupt storage and invalid refreshes, coalesces requests and retries', async () => {
  localStorage.setItem('vaktija_calendar.v1.2027', '{broken');
  const saved2028 = JSON.parse(JSON.stringify(bundled['2027']).replaceAll('2027', '2028'));
  localStorage.setItem(
    'vaktija_calendar.v1.2028',
    JSON.stringify({ data: saved2028, checkedAt: Date.now() }),
  );
  const service = TestBed.inject(CalendarService);
  await service.open();
  expect(service.years()[2028]).toBeDefined();
  const original = service.events();
  const mock = vi.mocked(fetch);
  mock.mockClear();
  mock.mockImplementation(() => response({ invalid: true }));
  await Promise.all([service.refresh([2027]), service.refresh([2027])]);
  expect(mock).toHaveBeenCalledTimes(2); // One holiday request and one Hijri request.
  expect(service.events()).toEqual(original);
  expect(service.errors()).toEqual(expect.arrayContaining(['hijri', '2027']));
  mock.mockImplementation((url) =>
    response(String(url).includes('hijri') ? hijri : bundled['2027']),
  );
  await service.refresh([2027], true);
  expect(service.errors()).toEqual([]);
  const count = mock.mock.calls.length;
  await service.refresh([2027]);
  expect(mock).toHaveBeenCalledTimes(count);
  expect(JSON.parse(localStorage.getItem('vaktija_calendar.v1.2027')!).data.year).toBe(2027);
  mock.mockImplementation(() => Promise.reject(new Error('offline')));
  vi.setSystemTime(new Date(Date.now() + DAY));
  await service.refresh([2027]);
  expect(service.events()).toEqual(original);
});

it('renders overlapping occasions, navigation order, languages and city-aware direct/back routes', async () => {
  await TestBed.configureTestingModule({ providers: [provideRouter(routes)] }).compileComponents();
  const harness = await RouterTestingHarness.create('/calendar/jablanica');
  await harness.fixture.whenStable();
  const element = () => harness.routeNativeElement!;
  expect(element().querySelector('.section-subtitle')?.textContent).toContain('Jablanica');
  expect(element().querySelector('.calendar-back')?.getAttribute('href')).toBe('/jablanica');
  expect(element().querySelectorAll('.selected-occasions .occasion')).toHaveLength(2);
  expect(element().querySelectorAll('tbody tr')).toHaveLength(8);
  expect(
    [...element().querySelectorAll('.mobile-page-links a')].map((a) => a.getAttribute('href')),
  ).toEqual(['/duas', '/dhikr', '/qibla/jablanica', '/calendar/jablanica']);
  element().querySelector<HTMLButtonElement>('[data-day="2027-03-06"]')!.click();
  await harness.fixture.whenStable();
  expect(element().querySelectorAll('.selected-occasions .occasion')).toHaveLength(1);
  TestBed.inject(LanguageService).setLanguage('en');
  await harness.fixture.whenStable();
  expect(document.title).toBe('Calendar | Vaktija');
  expect(element().querySelector('#selected-day-title')?.textContent).toBe(
    'Saturday, 6 March 2027',
  );
  const selector = harness.routeDebugElement!.query(By.directive(CitySelectorComponent))
    .componentInstance as CitySelectorComponent;
  selector.selectionChange.emit(BOSNIA_PRESET_CITIES.find((city) => city.name === 'Sarajevo')!);
  await harness.fixture.whenStable();
  expect(TestBed.inject(Router).url).toBe('/calendar/sarajevo');
  await harness.navigateByUrl('/calendar');
  expect(element().querySelector('.calendar-back')?.getAttribute('href')).toBe('/sarajevo');
  await harness.navigateByUrl('/calendar/unknown-city');
  expect(TestBed.inject(Router).url).toBe('/sarajevo');
});

it.each(['bs', 'en'])(
  'shows white days in the calendar prayer panel and one current/next block (%s)',
  async (language) => {
    vi.stubGlobal('matchMedia', () => ({ matches: true }));
    localStorage.setItem('vaktija_lang', language);
    vi.setSystemTime(new Date('2027-04-21T12:00:00Z'));
    await TestBed.configureTestingModule({
      providers: [provideRouter(routes)],
    }).compileComponents();
    const harness = await RouterTestingHarness.create('/calendar/sarajevo');
    await harness.fixture.whenStable();
    const element = () => harness.routeNativeElement!;
    element().querySelector<HTMLElement>('.calendar-grid')!.scrollIntoView = vi.fn();
    const upcoming = () => element().querySelectorAll('.upcoming-item [data-kind="whiteDays"]');
    const selected = () => element().querySelector('.selected-occasions [data-kind="whiteDays"]');
    const legend = element().querySelector<HTMLButtonElement>(
      '.calendar-legend [data-kind="whiteDays"]',
    )!;
    expect(legend.textContent).toContain(language === 'bs' ? 'Bijeli dani' : 'White Days');
    expect(legend.disabled).toBe(false);
    expect(legend.classList.contains('highlighted')).toBe(true);
    expect(selected()?.textContent).toContain(
      language === 'bs' ? 'Bijeli dani · Zul-ka’de' : 'White Days · Dhu al-Qi’dah',
    );
    const day = element().querySelector('[data-day="2027-04-21"]')!;
    expect(day.querySelectorAll('.day-dots .dot')).toHaveLength(2);
    expect(day.getAttribute('data-kind')).toBe('sacredMonths');
    expect(day.getAttribute('aria-label')).toContain(
      language === 'bs' ? 'Bijeli dani' : 'White Days',
    );
    expect(upcoming()).toHaveLength(1);
    expect(
      upcoming()[0].querySelector('a[href="https://sunnah.com/tirmidhi:761"]')?.textContent,
    ).toContain(language === 'bs' ? 'Tirmizi 761' : 'Tirmidhi 761');
    expect(upcoming()[0].querySelector('a[href*="islam.ba"]')).toBeNull();
    expect(upcoming()[0].querySelector('.occasion-status')?.textContent).toContain(
      language === 'bs' ? 'U toku' : 'Ongoing',
    );
    expect(element().querySelector('[data-event="whiteDays.2027-04-20"]')).not.toBeNull();

    element().querySelector<HTMLButtonElement>('[data-day="2027-04-23"]')!.click();
    await harness.fixture.whenStable();
    expect(selected()).toBeNull();
    legend.click();
    await harness.fixture.whenStable();
    expect(element().querySelector('[data-day="2027-04-20"]')?.getAttribute('aria-pressed')).toBe(
      'true',
    );

    vi.setSystemTime(new Date('2027-04-23T12:00:00Z'));
    document.dispatchEvent(new Event('visibilitychange'));
    await harness.fixture.whenStable();
    expect(upcoming()).toHaveLength(1);
    expect(element().querySelector('[data-event="whiteDays.2027-05-20"]')).not.toBeNull();
    expect(upcoming()[0].textContent).toContain(
      language === 'bs' ? 'dana tešrika' : 'day of Tashreeq',
    );

    vi.setSystemTime(new Date('2027-02-21T12:00:00Z'));
    document.dispatchEvent(new Event('visibilitychange'));
    await harness.fixture.whenStable();
    expect(upcoming()).toHaveLength(1);
    expect(element().querySelector('[data-event="whiteDays.2027-02-20"]')).not.toBeNull();
    expect(upcoming()[0].textContent).toContain(
      language === 'bs'
        ? 'Post tih dana je preporučen i potvrđen hadisima.'
        : 'Fasting on these days is recommended and supported by hadith.',
    );
    upcoming()[0].querySelector<HTMLButtonElement>('.occasion-link')!.click();
    await harness.fixture.whenStable();
    expect(selected()).not.toBeNull();
    expect(element().querySelector('.selected-occasions [data-kind="ramadan"]')).not.toBeNull();
    const ramadan = element().querySelector('[data-day="2027-02-20"]')!;
    expect(ramadan.querySelectorAll('.day-dots .dot')).toHaveLength(2);
    expect(ramadan.getAttribute('data-kind')).toBe('ramadan');
  },
);
