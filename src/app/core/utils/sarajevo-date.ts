const clock = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Sarajevo',
  hourCycle: 'h23',
  hour: 'numeric',
  minute: 'numeric',
  second: 'numeric',
});

/** Seconds since Sarajevo midnight, independent of the device timezone. */
export function sarajevoClockSeconds(now: Date): number {
  const parts = clock.formatToParts(now);
  const part = (type: string) => Number(parts.find((p) => p.type === type)!.value);
  return part('hour') * 3600 + part('minute') * 60 + part('second');
}

/** Calendar date parts in Europe/Sarajevo (BiH wall clock). */
export function sarajevoYmd(now = new Date()): { y: number; m: number; d: number } {
  const fmt = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Europe/Sarajevo',
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
  });
  const parts = fmt.formatToParts(now);
  const n = (type: Intl.DateTimeFormatPartTypes) =>
    Number(parts.find((p) => p.type === type)?.value ?? NaN);
  return { y: n('year'), m: n('month'), d: n('day') };
}

/** Stable cache key segment for “today” in Sarajevo (`yyyy-m-d`). */
export function sarajevoDayKey(now = new Date()): string {
  const { y, m, d } = sarajevoYmd(now);
  return `${y}-${m}-${d}`;
}

const offset = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Sarajevo',
  timeZoneName: 'longOffset',
});

/** Civil date is supplied as UTC date parts; minutes may cross midnight. */
export function sarajevoAt(day: Date, minutes: number): Date {
  const wall = Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate(), 0, minutes);
  let instant = wall;
  for (let i = 0; i < 2; i++) {
    const zone = offset
      .formatToParts(new Date(instant))
      .find((part) => part.type === 'timeZoneName')!.value;
    const match = /GMT([+-])(\d{2}):(\d{2})/.exec(zone)!;
    const shift = (Number(match[2]) * 60 + Number(match[3])) * (match[1] === '+' ? 1 : -1);
    instant = wall - shift * 60_000;
  }
  return new Date(instant);
}
