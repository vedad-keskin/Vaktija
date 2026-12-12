# Vaktija

Prayer times for cities in Bosnia and Herzegovina and Sandžak. The same product is two apps in this repository:

- **Web** — the Angular site at [vaktija.life](https://vaktija.life). It installs as a progressive web app.
- **Mobile** — the Flutter app in `vaktija_mobile`. Android application id `app.vaktija` (Google Play). iOS bundle id `com.vaktija.app`.

No account and no ads. The chosen city, prayer method, language, theme, and dua bookmarks stay on the device. Both prayer-time methods work offline from the first launch. The privacy policy is the web page at `/privacy`.

Bosnian and English. The clock is Europe/Sarajevo.

## Shared behavior

| | Web | Mobile |
| --- | --- | --- |
| Daily timetable and countdown to the next prayer | yes | yes |
| Fullscreen timetable | yes | yes |
| 14.6° and Islamic Community (IZ) methods | yes | yes |
| 118 preset cities, searchable | yes | yes |
| Calendar of blessed days, with that day’s prayer times | yes | yes |
| Qibla bearing, compass, and optional device location | yes | yes |
| Duas and dhikr, with search and bookmarks | yes | yes |
| Day and night theme | yes | yes |
| 12-hour or 24-hour clock | | yes |
| Prayer reminders and a persistent timetable notification | | Android |
| Home-screen widgets (list, grid, countdown) | | Android |
| Reminders for calendar occasions | | yes |

Prayer rows are Fajr, sunrise, Dhuhr (Jumu'ah on Friday), Asr, Maghrib, and Isha, plus midnight and the last third of the night.

**14.6°** calculates Fajr and Isha from a 14.6° solar depression at the city coordinates, using a pinned PrayTimes v2.3 adaptation. **IZ** reads a compacted snapshot of the timetable published by the Islamic Community in Bosnia and Herzegovina on [vaktija.ba](https://vaktija.ba). The snapshot and the city list live in `src/app/core/`.

The calendar marks Ramadan, the odd nights of its last ten nights (21, 23, 25, 27, 29), both Eids, Arafah, Ashura, and every day of the four sacred months (Rajab, Dhul-Qa'dah, Dhul-Hijjah, Muharram). Dates come from Saat Tarih’s keyless Diyanet-based feed (`time.bumba.tr`, CC BY 4.0), which the Islamic Community also follows. They can differ from the official IZ BiH calendar. Years 2026–2027 are bundled and work offline. Opening the calendar checks 2026–2031 once a day and keeps a valid update; later years are marked projected. The month markings are separate from the prayer-table occasions.

Bijeli dani (White Days) are derived from the same Hijri month starts: days 13–15, including Ramadan, and 14–15 in Dhul-Hijjah because the 13th is a day of Tashreeq. Both calendars show a legend item, daily dots, and an event under the selected day's prayer times. Upcoming occasions lists only the current or next monthly block. Android has one Bijeli dani reminder row: each enabled Day before/On date option repeats once per Hijri-month block. Occasion-widget support is planned separately.

Duas are grouped by occasion (wudu, prayer, travel, fasting, and the rest), with Arabic, transcription, translation, and a source link where one is recorded. Dhikr is a separate collection. The web keeps the text in `src/app/features/duas/`. The phone reads the JSON exported from those files.

Qibla uses the selected city without a location permission. “My location” is optional and is used only in memory to compute the bearing. The compass reads the device orientation on the device and is not uploaded.

## Web

Angular 21. Source is `src/`. Static files are `public/`. Production builds land in `dist/Vaktija/browser` and include the Angular service worker (`ngsw-config.json`).

Routes:

| Path | Page |
| --- | --- |
| `/:city` | Prayer times. `/` redirects to the saved city, or Sarajevo. |
| `/calendar` and `/calendar/:city` | Calendar |
| `/qibla` and `/qibla/:city` | Qibla |
| `/duas` | Duas |
| `/dhikr` | Dhikr |
| `/privacy` | Privacy policy |

An unknown city slug redirects home.

Node.js 22 and npm:

```bash
npm install
npm start
```

Open [http://localhost:4200/](http://localhost:4200/). The dev server reloads on save. `npm start` also loads `proxy.conf.json`, which forwards `/api/vaktija-ba` to `https://api.vaktija.ba`. The current app does not call that path; prayer times are calculated locally.

```bash
npm test       # Vitest
npm run build  # production build plus the service worker
```

`npm run og-banner` (alias `npm run brand-assets`) regenerates the link-preview banner.

Deploy either way:

- **Vercel** — `vercel.json` builds with `npm run build`, serves `dist/Vaktija/browser`, and falls every non-`/api/` path back to `index.html`. `api/vaktija-ba/` is a small serverless proxy of `api.vaktija.ba`. The apps do not use it for prayer times.
- **Docker** — `Dockerfile` builds on `node:22-alpine` and serves the browser bundle with nginx (`nginx.conf`) on port 80, with the same client-side routing fallback.

The web build copies `vaktija_mobile/assets/calendar/*.json` into `assets/calendar`. Change the calendar bundle in the mobile assets folder; both apps pick it up.

## Mobile

Flutter (Dart SDK `^3.12.2`). Version name and Android version code are `version` in `vaktija_mobile/pubspec.yaml`.

`lib/app/` is the shell, header, theme, and shared controls. Feature code:

| Folder | What |
| --- | --- |
| `lib/features/prayer_times/` | Timetable, both calculations, reminders |
| `lib/features/calendar/` | Calendar and occasion reminders |
| `lib/features/qibla/` | Bearing, dial, calibration |
| `lib/features/duas/` | Dua and dhikr reader |
| `lib/features/notifications/` | Reminder and notification settings |
| `lib/features/widgets/` | Android widget setup |
| `lib/features/settings/` | Clock format and reminder pause |

Android widgets and the notification layouts are Kotlin and XML under `vaktija_mobile/android/`. Widgets prepare the coming week locally and refresh in the background. Reminders fire 30 minutes before, 10 minutes before, or at the prayer. iOS builds from the same Flutter project; the home-screen widgets and the ongoing notification are Android.

With a device or emulator connected:

```bash
cd vaktija_mobile
flutter pub get
flutter run
```

From `vaktija_mobile`:

```bash
flutter analyze
flutter test
```

Android release (version bump, signed app bundle, Play Console notes) is [vaktija_mobile/RELEASE.md](vaktija_mobile/RELEASE.md). A shorter mobile-only note is [vaktija_mobile/README.md](vaktija_mobile/README.md).

## Keeping the apps together

Run these from the repository root after the matching web change, and commit the regenerated files with that change.

```bash
node scripts/sync-mobile-assets.mjs
```

Copies the city list, prayer labels, and IZ timetable into `vaktija_mobile/assets/prayer_times/catalog.json`, and rasterizes shared icons and prayer illustrations for the app and the Android widgets. Run it after edits to the web timetable, cities, prayer labels, or artwork.

```bash
node scripts/export-mobile-duas.mjs
```

Writes `vaktija_mobile/assets/duas/catalog.json` and `dhikr.json` from `src/app/features/duas/`.

`scripts/` also contains one-off comparisons against vaktija.ba and Aladhan. They are not part of either app’s build.

## Repository

| Path | What |
| --- | --- |
| `src/` | Angular app: features, prayer math, IZ JSON, Bosnian and English copy |
| `public/` | Fonts, icons, illustrations, web manifest, PrayTimes license |
| `vaktija_mobile/` | Flutter app, Android and iOS projects, bundled assets |
| `api/` | Unused-by-the-apps Vercel proxy of `api.vaktija.ba` |
| `scripts/` | Asset export and timetable comparison scripts |
| `docs/` | Dua transcription notes and the Qibla accuracy plan |
| `design/` | Widget and credits mockups; not shipped |
| `output/` | Generated checklist PDF and widget screenshots |
| `Dockerfile`, `nginx.conf`, `vercel.json` | Web deploy |

## Dua research

Working notes, separate from the copy shipped in the apps:

- [Title checklist, 267 numbered entries](docs/hisnul-muslim/README-titles.md)
- [Printable A4 checklist (PDF)](output/pdf/hisnul-muslim-titles-checklist.pdf)
- [Verified full text](docs/hisnul-muslim/README-full.md) for toilet (HM-10–11), wudu (HM-12–13), adhan (HM-25), marriage (HM-190–192), weather (HM-166, 168, 169, 172–175), and fasting and food (HM-176–186)

## License

[MIT](LICENSE). Prayer-time math adapts PrayTimes; see [public/licenses/PrayTimes.txt](public/licenses/PrayTimes.txt). Bundled fonts keep their own licenses under `public/` and `vaktija_mobile/assets/fonts/`.
