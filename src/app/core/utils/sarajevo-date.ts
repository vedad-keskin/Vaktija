const clock = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Sarajevo', hourCycle: 'h23',
  hour: 'numeric', minute: 'numeric', second: 'numeric',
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
