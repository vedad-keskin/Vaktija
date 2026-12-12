// Keep these rules aligned with the mobile calendar's occasions.dart.
export const DAY = 86_400_000;
export const occasionKinds = [
  'ramadan',
  'qadr',
  'fitr',
  'arafah',
  'adha',
  'ashura',
  'sacredMonths',
  'whiteDays',
] as const;
export type OccasionKind = (typeof occasionKinds)[number];
export interface Occasion {
  id: string;
  kind: OccasionKind;
  start: number;
  end: number | null;
  projected: boolean;
  night?: number;
}
export interface OccasionYear {
  projected: boolean;
  dates: Record<string, number[]>;
  ramadanEnd: Record<number, number>;
}
export interface HijriCalendar {
  months: [number, number, number][];
  end: number;
}

const keys = ['ramadanStart', 'rb1', 'rb2', 'rb3', 'kbEve', 'kb1', 'kb2', 'kb3', 'kb4', 'ashura'];
export const occasionNames: Record<OccasionKind, [string, string]> = {
  ramadan: ['Ramazan', 'Ramadan'],
  qadr: ['Neparne noći ramazana', 'Odd nights of Ramadan'],
  fitr: ['Ramazanski bajram', 'Eid al-Fitr'],
  arafah: ['Dan Arefata', 'Day of Arafah'],
  adha: ['Kurban-bajram', 'Eid al-Adha'],
  ashura: ['Dan Ašure', 'Day of Ashura'],
  sacredMonths: ['Sveti mjeseci', 'Sacred months'],
  whiteDays: ['Bijeli dani', 'White Days'],
};
export const hijriNames = {
  bs: [
    'Muharrem',
    'Safer',
    'Rebiul-evvel',
    'Rebiul-ahir',
    'Džumadel-ula',
    'Džumadel-uhra',
    'Redžeb',
    'Ša’ban',
    'Ramazan',
    'Ševval',
    'Zul-ka’de',
    'Zul-hidždže',
  ],
  en: [
    'Muharram',
    'Safar',
    'Rabi al-Awwal',
    'Rabi al-Thani',
    'Jumada al-Ula',
    'Jumada al-Thani',
    'Rajab',
    'Sha’ban',
    'Ramadan',
    'Shawwal',
    'Dhu al-Qi’dah',
    'Dhu al-Hijjah',
  ],
};

export function dateKey(day: number): string {
  return new Date(day).toISOString().slice(0, 10);
}
export function parseDate(raw: unknown): number {
  if (typeof raw !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(raw)) throw new Error('Invalid date');
  const value = Date.parse(raw);
  if (!Number.isFinite(value) || dateKey(value) !== raw) throw new Error('Invalid civil date');
  return value;
}
function object(raw: unknown): Record<string, unknown> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('Invalid calendar');
  return raw as Record<string, unknown>;
}
export function parseOccasionYear(raw: unknown, year: number): OccasionYear {
  const data = object(raw);
  if (
    data['year'] !== year ||
    typeof data['projected'] !== 'boolean' ||
    !Array.isArray(data['events'])
  )
    throw new Error('Invalid occasions');
  const dates: Record<string, number[]> = {};
  for (const rawEvent of data['events']) {
    const event = object(rawEvent);
    const key = event['key'];
    if (typeof key !== 'string' || !keys.includes(key)) continue;
    const date = parseDate(event['date']);
    const list = (dates[key] ??= []);
    if (new Date(date).getUTCFullYear() !== year || list.includes(date))
      throw new Error('Invalid occasion date');
    list.push(date);
  }
  if (!keys.every((key) => dates[key]?.length)) throw new Error('Incomplete occasions');
  for (const [prefix, count] of [
    ['rb', 3],
    ['kb', 4],
  ] as const) {
    for (const first of dates[`${prefix}1`]) {
      for (let i = 2; i <= count; i++) {
        const date = first + (i - 1) * DAY;
        if (new Date(date).getUTCFullYear() === year && !dates[`${prefix}${i}`].includes(date))
          throw new Error('Invalid Eid range');
      }
    }
  }
  const range = object(data['ramadan']);
  const start = parseDate(range['from']);
  if (!dates['ramadanStart'].includes(start)) throw new Error('Inconsistent Ramadan start');
  const ramadanEnd: Record<number, number> = {};
  if (range['to'] != null) {
    const end = parseDate(range['to']);
    if (![29, 30].includes((end - start) / DAY + 1)) throw new Error('Invalid Ramadan length');
    ramadanEnd[start] = end;
  }
  return { projected: data['projected'], dates, ramadanEnd };
}

export function parseHijri(raw: unknown): HijriCalendar {
  const data = object(raw);
  if (!Array.isArray(data['months'])) throw new Error('Invalid Hijri calendar');
  const end = parseDate(data['end']);
  const months: HijriCalendar['months'] = [];
  for (const row of data['months']) {
    if (
      !Array.isArray(row) ||
      row.length !== 3 ||
      !Number.isInteger(row[1]) ||
      row[1] < 1 ||
      !Number.isInteger(row[2]) ||
      row[2] < 1 ||
      row[2] > 12
    )
      throw new Error('Invalid Hijri month');
    const entry: [number, number, number] = [parseDate(row[0]), row[1], row[2]];
    const previous = months.at(-1);
    if (
      previous &&
      (![29, 30].includes((entry[0] - previous[0]) / DAY) ||
        entry[2] !== (previous[2] % 12) + 1 ||
        entry[1] !== previous[1] + (previous[2] === 12 ? 1 : 0))
    )
      throw new Error('Invalid Hijri sequence');
    months.push(entry);
  }
  if (!months.length || ![29, 30].includes((end - months.at(-1)![0]) / DAY))
    throw new Error('Invalid Hijri coverage');
  return { months, end };
}

export function calendarOccasions(
  years: OccasionYear[],
  hijri: HijriCalendar | null = null,
): Occasion[] {
  const result: Occasion[] = [];
  const fitr = years.flatMap((year) => year.dates['rb1']);
  const add = (
    kind: OccasionKind,
    start: number,
    end: number | null,
    projected: boolean,
    night?: number,
  ) => result.push({ id: `${kind}.${dateKey(start)}`, kind, start, end, projected, night });
  for (const year of years) {
    for (const start of year.dates['ramadanStart']) {
      const eid = fitr.find((day) => [29, 30].includes((day - start) / DAY));
      // ponytail: never guess an unpublished end; adjacent-year data resolves it.
      add('ramadan', start, eid ? eid - DAY : (year.ramadanEnd[start] ?? null), year.projected);
      for (const night of [21, 23, 25, 27, 29]) {
        const evening = start + (night - 2) * DAY;
        add('qadr', evening, evening, year.projected, night);
      }
    }
    for (const [key, kind, length] of [
      ['rb1', 'fitr', 3],
      ['kbEve', 'arafah', 1],
      ['kb1', 'adha', 4],
      ['ashura', 'ashura', 1],
    ] as const) {
      for (const start of year.dates[key])
        add(kind, start, start + (length - 1) * DAY, year.projected);
    }
  }
  result.sort((a, b) => a.start - b.start);
  hijri?.months.forEach(([start, , month], i) => {
    if ([1, 7, 11, 12].includes(month))
      add('sacredMonths', start, (hijri.months[i + 1]?.[0] ?? hijri.end) - DAY, false);
    // The 13th of Dhul-Hijjah is a day of Tashreeq, when fasting is prohibited.
    add('whiteDays', start + (month === 12 ? 13 : 12) * DAY, start + 14 * DAY, false);
  });
  return result;
}
export function contains(event: Occasion, day: number): boolean {
  return day >= event.start && day <= (event.end ?? event.start);
}
export function hijriMonth(
  calendar: HijriCalendar | null,
  day: number,
): [number, number, number] | undefined {
  if (!calendar || day < calendar.months[0][0] || day >= calendar.end) return undefined;
  for (let i = calendar.months.length - 1; i >= 0; i--) {
    if (calendar.months[i][0] <= day) return calendar.months[i];
  }
  return undefined;
}
