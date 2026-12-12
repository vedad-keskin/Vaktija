import {
  Component,
  DestroyRef,
  ElementRef,
  HostListener,
  afterNextRender,
  computed,
  effect,
  inject,
  signal,
  viewChild,
} from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NgTemplateOutlet } from '@angular/common';
import { Title } from '@angular/platform-browser';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { LanguageService } from '../../core/services/language.service';
import { LocationService } from '../../core/services/location.service';
import { CalculationMethodService } from '../../core/services/calculation-method.service';
import {
  PrayerTimeService,
  type PrayerTimesDualLoadResult,
} from '../../core/services/prayer-time.service';
import { sarajevoClockSeconds, sarajevoYmd } from '../../core/utils/sarajevo-date';
import { Location } from '../../core/models/location.model';
import { BS_LABELS, EN_LABELS } from '../../core/i18n';
import { HeaderComponent } from '../prayer-times/components/header/header.component';
import { CitySelectorComponent } from '../prayer-times/components/city-selector/city-selector.component';
import { VaktijaDialog } from '../../shared/vaktija-dialog/vaktija-dialog';
import { CalendarService } from './calendar.service';
import {
  DAY,
  contains,
  dateKey,
  hijriMonth,
  hijriNames,
  occasionKinds,
  occasionNames,
  type Occasion,
  type OccasionKind,
} from './occasions';

export function moveCalendarMonth(day: number, offset: number): number {
  const date = new Date(day);
  const month = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth() + offset, 1));
  const last = new Date(Date.UTC(month.getUTCFullYear(), month.getUTCMonth() + 1, 0)).getUTCDate();
  return Date.UTC(month.getUTCFullYear(), month.getUTCMonth(), Math.min(date.getUTCDate(), last));
}

@Component({
  selector: 'app-calendar-page',
  imports: [HeaderComponent, CitySelectorComponent, RouterLink, NgTemplateOutlet, VaktijaDialog],
  templateUrl: './calendar.page.html',
  styleUrl: './calendar.page.css',
})
export class CalendarPage {
  protected readonly language = inject(LanguageService);
  protected readonly labels = this.language.labels;
  protected readonly method = inject(CalculationMethodService);
  protected readonly calendar = inject(CalendarService);
  private readonly locationsService = inject(LocationService);
  private readonly prayers = inject(PrayerTimeService);
  private readonly router = inject(Router);
  private readonly route = inject(ActivatedRoute);
  private readonly title = inject(Title);
  private readonly host = inject<ElementRef<HTMLElement>>(ElementRef);
  private readonly destroy = inject(DestroyRef);
  protected readonly locations = signal<Location[]>([]);
  protected readonly city = signal(this.locationsService.getSelectedLocation());
  protected readonly timesPath = computed(() => `/${this.locationsService.citySlug(this.city())}`);
  private readonly now = signal(new Date());
  protected readonly today = computed(() => {
    const { y, m, d } = sarajevoYmd(this.now());
    return Date.UTC(y, m - 1, d);
  });
  protected readonly selected = signal(this.today());
  protected readonly month = computed(() => new Date(this.selected()).getUTCMonth());
  protected readonly year = computed(() => new Date(this.selected()).getUTCFullYear());
  protected readonly kinds = occasionKinds;
  protected readonly years = Array.from({ length: 201 }, (_, i) => i + 1900);
  protected readonly weekdays = computed(() =>
    Array.from({ length: 7 }, (_, i) =>
      this.labels().dayNames[(i + 1) % 7].slice(0, 2).toUpperCase(),
    ),
  );
  protected readonly cells = computed(() => {
    const first = Date.UTC(this.year(), this.month(), 1);
    const offset = (new Date(first).getUTCDay() + 6) % 7;
    const count = new Date(Date.UTC(this.year(), this.month() + 1, 0)).getUTCDate();
    return Array.from({ length: Math.ceil((offset + count) / 7) * 7 }, (_, i) => {
      const day = first + (i - offset) * DAY;
      return i < offset || i >= offset + count
        ? null
        : {
            day,
            number: i - offset + 1,
            key: dateKey(day),
            events: this.calendar.events().filter((event) => contains(event, day)),
          };
    });
  });
  protected readonly selectedEvents = computed(() =>
    this.calendar.events().filter((event) => contains(event, this.selected())),
  );
  protected readonly upcoming = computed(() => {
    const horizon = new Date(this.today());
    horizon.setUTCFullYear(horizon.getUTCFullYear() + 1);
    const events = this.calendar
      .events()
      .filter(
        (event) =>
          event.start <= horizon.getTime() &&
          ((event.end ?? event.start) >= this.today() ||
            (event.kind === 'qadr' && event.start + DAY === this.today() && this.beforeFajr())),
      )
      .sort((a, b) => Number(this.ongoing(b)) - Number(this.ongoing(a)) || a.start - b.start);
    const nextWhiteDays = events.find((event) => event.kind === 'whiteDays');
    return events.filter((event) => event.kind !== 'whiteDays' || event === nextWhiteDays);
  });
  protected readonly hijriSubtitle = computed(() => {
    const calendar = this.calendar.hijri();
    const first = Date.UTC(this.year(), this.month(), 1);
    const next = Date.UTC(this.year(), this.month() + 1, 1);
    if (!calendar || first < calendar.months[0][0] || next > calendar.end) return '';
    const months = calendar.months.filter(
      ([start], i) => start < next && (calendar.months[i + 1]?.[0] ?? calendar.end) > first,
    );
    const sameYear = months[0][1] === months.at(-1)![1];
    return (
      months
        .map(
          ([, year, month]) =>
            `${hijriNames[this.language.lang()][month - 1]}${sameYear ? '' : ` ${year}`}`,
        )
        .join(' – ') + (sameYear ? ` ${months[0][1]}` : '')
    );
  });
  private readonly snapshots = signal<PrayerTimesDualLoadResult | null>(null);
  private readonly todaySnapshots = signal<PrayerTimesDualLoadResult | null>(null);
  protected readonly prayerError = signal(false);
  protected readonly rows = computed(
    () => this.snapshots()?.snapshots[this.language.lang()].prayerTimes ?? [],
  );
  protected readonly selectedDateLabel = computed(() => this.formatDate(this.selected(), true));
  protected readonly picker = viewChild.required('picker', { read: ElementRef<HTMLDialogElement> });
  protected readonly monthWheel = viewChild.required<ElementRef<HTMLElement>>('monthWheel');
  protected readonly yearWheel = viewChild.required<ElementRef<HTMLElement>>('yearWheel');
  protected readonly draftMonth = signal(0);
  protected readonly draftYear = signal(2026);
  protected readonly matches = contains;

  constructor() {
    this.locationsService.getLocations().subscribe((locations) => this.locations.set(locations));
    this.route.paramMap
      .pipe(takeUntilDestroyed())
      .subscribe(() => this.city.set(this.locationsService.getSelectedLocation()));
    effect(() => this.title.setTitle(`${this.labels().calendarTitle} | Vaktija`));
    effect(() => {
      this.method.method();
      this.loadPrayers();
    });
    effect(() => {
      this.method.method();
      const day = this.today();
      this.prayers.getCalendarPrayerTimes(this.city(), new Date(day + 12 * 3_600_000)).subscribe({
        next: (value) => this.todaySnapshots.set(value),
        error: () => this.todaySnapshots.set(null),
      });
    });
    effect(() => {
      const today = new Date(this.today()).getUTCFullYear();
      void this.calendar.refresh([today, today + 1, this.year() - 1, this.year(), this.year() + 1]);
    });
    const timer = setInterval(() => this.now.set(new Date()), 60_000);
    this.destroy.onDestroy(() => clearInterval(timer));
    afterNextRender(() => {
      const panel = this.host.nativeElement.querySelector<HTMLElement>('.selected-date p')!;
      const text = panel.firstElementChild as HTMLElement;
      const observer = new ResizeObserver(() => {
        text.style.transform = `scale(${Math.min(1, panel.clientWidth / text.offsetWidth)})`;
      });
      observer.observe(panel);
      observer.observe(text);
      this.destroy.onDestroy(() => observer.disconnect());
    });
  }

  protected copy(bs: string, en: string): string {
    return this.language.lang() === 'bs' ? bs : en;
  }
  protected formatDate(day: number, weekday = false): string {
    const date = new Date(day);
    const bs = this.language.lang() === 'bs';
    const month = this.labels().monthNames[date.getUTCMonth()];
    const monthLabel = weekday && bs ? month[0].toUpperCase() + month.slice(1) : month;
    const label = `${date.getUTCDate()}${bs ? '.' : ''} ${monthLabel} ${date.getUTCFullYear()}${bs ? '.' : ''}`;
    if (!weekday) return label;
    const name = this.labels().dayNames[date.getUTCDay()];
    return `${name[0].toUpperCase()}${name.slice(1)}, ${label}`;
  }
  protected hijriDate(day: number): string {
    const month = hijriMonth(this.calendar.hijri(), day);
    return month
      ? `${(day - month[0]) / DAY + 1}${this.copy('.', '')} ${hijriNames[this.language.lang()][month[2] - 1]} ${month[1]}${this.copy('.', '')}`
      : '';
  }
  protected kindTitle(kind: OccasionKind): string {
    return occasionNames[kind][this.language.lang() === 'bs' ? 0 : 1];
  }
  protected eventTitle(event: Occasion): string {
    if (event.kind === 'qadr' && event.night)
      return this.copy(
        `${event.night}. noć ramazana`,
        `${event.night}${event.night === 21 ? 'st' : event.night === 23 ? 'rd' : 'th'} night of Ramadan`,
      );
    if (event.kind === 'sacredMonths')
      return `${this.copy('Sveti mjesec', 'Sacred month')} · ${this.hijriMonthName(event)}`;
    if (event.kind === 'whiteDays')
      return `${this.kindTitle(event.kind)} · ${this.hijriMonthName(event)}`;
    return this.kindTitle(event.kind);
  }
  private hijriMonthName(event: Occasion): string {
    const month = hijriMonth(this.calendar.hijri(), event.start);
    return month ? hijriNames[this.language.lang()][month[2] - 1] : '';
  }
  protected eventDate(event: Occasion): string {
    if (event.kind === 'qadr')
      return `${this.formatDate(event.start)} · ${this.copy('uvečer', 'evening')}`;
    if (event.end === null)
      return `${this.formatDate(event.start)} · ${this.copy('početak; kraj još nije objavljen', 'start; end not yet published')}`;
    if (event.start === event.end) return this.formatDate(event.start);
    const start = new Date(event.start),
      end = new Date(event.end);
    return start.getUTCFullYear() === end.getUTCFullYear() &&
      start.getUTCMonth() === end.getUTCMonth()
      ? `${start.getUTCDate()}–${this.formatDate(event.end)}`
      : `${this.formatDate(event.start)} – ${this.formatDate(event.end)}`;
  }
  protected dayLabel(day: number, events: Occasion[]): string {
    return [
      this.formatDate(day, true),
      day === this.today() ? this.copy('danas', 'today') : '',
      ...events.map((event) => this.kindTitle(event.kind)),
    ]
      .filter(Boolean)
      .join(', ');
  }
  protected select(day: number, reveal = false): void {
    const year = new Date(day).getUTCFullYear();
    if (year < 1900 || year > 2100) return;
    this.selected.set(day);
    if (reveal)
      this.host.nativeElement
        .querySelector('.calendar-grid')
        ?.scrollIntoView({
          block: 'start',
          behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth',
        });
  }
  protected move(offset: number): void {
    this.select(moveCalendarMonth(this.selected(), offset));
  }
  protected selectKind(kind: OccasionKind): void {
    const events = this.calendar.events().filter((event) => event.kind === kind);
    const event =
      events.find((event) => contains(event, this.selected())) ??
      this.upcoming().find((event) => event.kind === kind) ??
      events.at(-1);
    if (event) this.select(event.start, true);
  }
  protected hasKind(kind: OccasionKind, selectedOnly = false): boolean {
    return (selectedOnly ? this.selectedEvents() : this.calendar.events()).some(
      (event) => event.kind === kind,
    );
  }
  protected onDayKey(event: KeyboardEvent, day: number): void {
    const offsets: Record<string, number> = {
      ArrowLeft: -1,
      ArrowRight: 1,
      ArrowUp: -7,
      ArrowDown: 7,
      Home: -(new Date(day).getUTCDay() + 6) % 7,
      End: 6 - ((new Date(day).getUTCDay() + 6) % 7),
    };
    const next =
      event.key === 'PageUp'
        ? moveCalendarMonth(day, -1)
        : event.key === 'PageDown'
          ? moveCalendarMonth(day, 1)
          : day + (offsets[event.key] ?? 0) * DAY;
    if (!(event.key in offsets) && event.key !== 'PageUp' && event.key !== 'PageDown') return;
    event.preventDefault();
    this.select(next);
    requestAnimationFrame(() =>
      this.host.nativeElement
        .querySelector<HTMLButtonElement>(`[data-day="${dateKey(next)}"]`)
        ?.focus(),
    );
  }
  protected loadPrayers(): void {
    this.prayerError.set(false);
    this.prayers
      .getCalendarPrayerTimes(this.city(), new Date(this.selected() + 12 * 3_600_000))
      .subscribe({
        next: (value) => this.snapshots.set(value),
        error: () => {
          this.snapshots.set(null);
          this.prayerError.set(true);
        },
      });
  }
  protected onCityChange(city: Location): void {
    this.locationsService.setSelectedLocation(city);
    this.city.set(city);
    void this.router.navigate(['/calendar', this.locationsService.citySlug(city)]);
  }
  @HostListener('document:visibilitychange')
  protected onVisible(): void {
    if (!document.hidden) this.now.set(new Date());
  }
  protected refresh(): void {
    const year = new Date(this.today()).getUTCFullYear();
    void this.calendar.refresh(
      [year, year + 1, this.year() - 1, this.year(), this.year() + 1],
      true,
    );
  }
  private beforeFajr(): boolean {
    const fajr = this.todaySnapshots()?.snapshots.bs.prayerTimes.find(
      (time) => time.name === BS_LABELS.prayerNames['Fajr'],
    );
    return !!fajr && sarajevoClockSeconds(this.now()) < fajr.minutes * 60;
  }
  protected ongoing(event: Occasion): boolean {
    if (event.kind !== 'qadr') return contains(event, this.today());
    if (event.start + DAY === this.today()) return this.beforeFajr();
    const sunset = this.todaySnapshots()?.snapshots.en.prayerTimes.find(
      (time) => time.name === EN_LABELS.prayerNames['Maghrib'],
    );
    return (
      event.start === this.today() &&
      !!sunset &&
      sarajevoClockSeconds(this.now()) > sunset.minutes * 60
    );
  }

  protected description(event: Occasion): string {
    switch (event.kind) {
      case 'whiteDays':
        return (
          this.copy(
            'Bijeli dani su 13., 14. i 15. dan svakog hidžretskog mjeseca. Post tih dana je preporučen i potvrđen hadisima.',
            'The White Days are the 13th, 14th and 15th of each Hijri month. Fasting on these days is recommended and supported by hadith.',
          ) +
          (hijriMonth(this.calendar.hijri(), event.start)?.[2] === 12
            ? this.copy(
                ' U zul-hidždžetu prikazani su samo 14. i 15. dan, jer je 13. dan jedan od dana tešrika, kada se ne posti.',
                ' In Dhul-Hijjah, only the 14th and 15th are shown because the 13th is a day of Tashreeq, when fasting is prohibited.',
              )
            : '')
        );
      case 'sacredMonths':
        return (
          this.copy(
            `${this.hijriMonthName(event)} je jedan od četiri sveta mjeseca. U njemu se treba posebno čuvati loših djela i činiti dobra.`,
            `${this.hijriMonthName(event)} is one of the four sacred months. In it one should especially guard against wrong deeds and do good.`,
          ) +
          (hijriMonth(this.calendar.hijri(), event.start)?.[2] === 1
            ? this.copy(
                ' Najvrjedniji post nakon ramazana je post u muharremu.',
                ' The most virtuous fast after Ramadan is the fast in Muharram.',
              )
            : '')
        );
      case 'ashura':
        return this.copy(
          'Dan Ašure je dan u kojem je Allah spasio Musaa i njegov narod. Post dana Ašure briše grijehe prethodne godine.',
          'The Day of Ashura is the day on which Allah saved Musa and his people. Fasting the day of Ashura expiates the sins of the previous year.',
        );
      case 'arafah':
        return this.copy(
          'Dan Arefata je dan u kojem hadžije stoje na Arefatu. Post dana Arefata briše grijehe prethodne i naredne godine.',
          'The Day of Arafah is the day the pilgrims stand at Arafah. Fasting the Day of Arafah expiates the sins of the previous year and the coming year.',
        );
      case 'qadr':
        return this.copy(
          'Lejletul-kadr je noć bolja od hiljadu mjeseci. Treba je tražiti u neparnim noćima posljednjih deset dana ramazana.',
          'Laylat al-Qadr is a night better than a thousand months. It should be sought in the odd nights of the last ten days of Ramadan.',
        );
      default:
        return '';
    }
  }
  protected sources(event: Occasion): { title: string; url: string }[] {
    switch (event.kind) {
      case 'whiteDays':
        return [
          {
            title: 'Islam.ba',
            url: 'https://www.islam.ba/pitanja-i-odgovori/post-i-ramazan/nagrada-za-post-bijelih-dana',
          },
          ...(hijriMonth(this.calendar.hijri(), event.start)?.[2] === 9
            ? [
                {
                  title: this.copy('Ramazanski post', 'Ramadan fasting'),
                  url: 'https://www.islam.ba/teme/fikh/kako-i-kada-je-propisan-post',
                },
              ]
            : []),
          ...(hijriMonth(this.calendar.hijri(), event.start)?.[2] === 12
            ? [
                {
                  title: 'Dar al-Ifta',
                  url: 'https://www.dar-alifta.org/en/fatwa/details/917/fasting-on-the-days-of-tashreeq',
                },
              ]
            : []),
        ];
      case 'sacredMonths':
        return [
          { title: this.copy('Et-Tevba, 36.', 'At-Tawbah 36'), url: 'https://quran.com/9/36' },
          ...(hijriMonth(this.calendar.hijri(), event.start)?.[2] === 1
            ? [{ title: 'Muslim 1163', url: 'https://sunnah.com/muslim:1163' }]
            : []),
        ];
      case 'ashura':
        return [
          {
            title: this.copy('Buharija 2004', 'Bukhari 2004'),
            url: 'https://sunnah.com/bukhari:2004',
          },
          { title: 'Muslim 1162', url: 'https://sunnah.com/muslim:1162' },
        ];
      case 'arafah':
        return [{ title: 'Muslim 1162', url: 'https://sunnah.com/muslim:1162' }];
      case 'qadr':
        return [
          { title: this.copy('Kur’an 97:1–3', 'Quran 97:1–3'), url: 'https://quran.com/97' },
          {
            title: this.copy('Buharija 2017', 'Bukhari 2017'),
            url: 'https://sunnah.com/bukhari:2017',
          },
        ];
      default:
        return [];
    }
  }

  protected openPicker(): void {
    this.draftMonth.set(this.month());
    this.draftYear.set(this.year());
    this.picker().nativeElement.showModal();
    this.monthWheel().nativeElement.scrollTop = this.month() * 44;
    this.yearWheel().nativeElement.scrollTop = (this.year() - 1900) * 44;
  }
  protected wheelScroll(kind: 'month' | 'year', element: HTMLElement): void {
    const index = Math.round(element.scrollTop / 44);
    if (kind === 'month') this.draftMonth.set(Math.min(11, Math.max(0, index)));
    else this.draftYear.set(Math.min(2100, Math.max(1900, index + 1900)));
  }
  protected wheelSelect(kind: 'month' | 'year', value: number): void {
    const element =
      kind === 'month' ? this.monthWheel().nativeElement : this.yearWheel().nativeElement;
    element.scrollTo({ top: (kind === 'month' ? value : value - 1900) * 44 });
    if (kind === 'month') this.draftMonth.set(value);
    else this.draftYear.set(value);
  }
  protected wheelKey(event: KeyboardEvent, kind: 'month' | 'year'): void {
    const current = kind === 'month' ? this.draftMonth() : this.draftYear();
    const min = kind === 'month' ? 0 : 1900,
      max = kind === 'month' ? 11 : 2100;
    const next =
      event.key === 'Home'
        ? min
        : event.key === 'End'
          ? max
          : event.key === 'ArrowUp'
            ? current - 1
            : event.key === 'ArrowDown'
              ? current + 1
              : undefined;
    if (next === undefined) return;
    event.preventDefault();
    this.wheelSelect(kind, Math.min(max, Math.max(min, next)));
  }
  protected confirmMonth(): void {
    this.select(Date.UTC(this.draftYear(), this.draftMonth(), 1));
    this.picker().nativeElement.close();
  }
  protected closePicker(): void {
    this.picker().nativeElement.close();
  }
}
