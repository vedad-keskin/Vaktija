import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import reference from './fixtures/vaktija-dev.json';
import { BOSNIA_PRESET_CITIES } from '../constants/bosnia-preset-cities.constants';
import { EN_LABELS } from '../i18n';
import { sarajevoClockSeconds } from '../utils/sarajevo-date';
import { getAnglePrayerTimes } from './angle-timetable';
import { LocationService } from './location.service';
import { PrayerTimeService } from './prayer-time.service';

for (const city of reference.cities) {
  it(`matches all eight vaktija.dev times for every day of 2026 in ${city.name}`, () => {
    localStorage.clear();
    vi.useFakeTimers({ toFake: ['Date'] });
    TestBed.configureTestingModule({
      providers: [provideHttpClient(), provideHttpClientTesting()],
    });
    const service = TestBed.inject(PrayerTimeService);
    const keys = ['Fajr', 'Sunrise', 'Dhuhr', 'Asr', 'Maghrib', 'Isha', 'Midnight', 'Lastthird'];
    try {
      expect(city.days).toHaveLength(365);
      for (const [index, expected] of city.days.entries()) {
        const date = new Date(Date.UTC(reference.year, 0, index + 1, 12));
        vi.setSystemTime(date);
        let actual: string[] = [];
        service
          .getTodayPrayerTimes({ name: city.name, lat: city.latitude, lng: city.longitude })
          .subscribe(({ snapshots }) => {
            actual = keys.map((key) =>
              snapshots.en.prayerTimes
                .find(
                  (time) =>
                    time.name === EN_LABELS.prayerNames[key] ||
                    (key === 'Dhuhr' && time.name === EN_LABELS.dhuhrFridayName),
                )!
                .time.padStart(5, '0'),
            );
            expect(snapshots.en).not.toHaveProperty('hijriDate');
          });
        expect(actual, `${city.name} ${date.toISOString().slice(0, 10)}`).toEqual(expected);
      }
      TestBed.inject(HttpTestingController).expectNone(() => true);
    } finally {
      vi.useRealTimers();
      localStorage.clear();
    }
  });
}

it('uses the audited city coordinates and upgrades saved presets without changing custom points', () => {
  localStorage.clear();
  const locations = TestBed.inject(LocationService);
  for (const city of reference.cityAudit) {
    const preset = BOSNIA_PRESET_CITIES.find((entry) => entry.vaktijaId === city.vaktijaId)!;
    expect([preset.lat, preset.lng], city.name).toEqual([city.lat, city.lng]);
  }
  for (const legacy of [
    { name: 'Sarajevo', lat: 43.8486, lng: 18.3564, vaktijaId: 77 },
    { name: 'Sarajevo', lat: 43.8486, lng: 18.3564 },
  ]) {
    localStorage.setItem('vaktija_selected_location', JSON.stringify(legacy));
    expect(locations.getSelectedLocation()).toEqual(
      expect.objectContaining({ lat: 43.8563, lng: 18.4131, vaktijaId: 77 }),
    );
  }
  const custom = { name: 'Custom point', lat: 43.8, lng: 18.3 };
  localStorage.setItem('vaktija_selected_location', JSON.stringify(custom));
  expect(locations.getSelectedLocation()).toEqual(custom);
  localStorage.clear();
});

it('rejects invalid inputs and explicitly reports unavailable polar times', () => {
  expect(() => getAnglePrayerTimes(NaN, 18, 2026, 1, 1)).toThrow(RangeError);
  expect(() => getAnglePrayerTimes(43, 181, 2026, 1, 1)).toThrow(RangeError);
  expect(() => getAnglePrayerTimes(43, 18, 2026, 2, 29)).toThrow(RangeError);
  expect(() => getAnglePrayerTimes(80, 18, 2026, 6, 21)).toThrow(RangeError);
  expect(sarajevoClockSeconds(new Date('2026-03-29T00:59:59Z'))).toBe(7199);
  expect(sarajevoClockSeconds(new Date('2026-03-29T01:00:00Z'))).toBe(10800);
});
