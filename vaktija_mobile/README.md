# Vaktija mobile

Flutter app for Android and iOS. Android is `app.vaktija`. iOS is `com.vaktija.app`.

From the repository root, with an emulator or phone connected:

```sh
cd vaktija_mobile
flutter pub get
flutter run
```

Run `flutter analyze` and `flutter test` from this directory to check the app.

Android checks Google Play for flexible in-app updates after startup and on
resume, once a prayer method is selected. Play's native consent prompt appears
at most once every 24 hours per offered version, so a newer release can prompt
immediately; downloads run in the background. A dismissible
English/Bosnian card shows real download progress, then offers Restart and Later.
Later hides the ready card until the next app launch. Reopening recovers pending
downloads; download and installation failures offer retry in the same card.
Google Play installs and restarts only after Restart is tapped. The timetable
stays usable; iOS skips this flow.
Test the native flow through [Google Play internal app sharing](https://developer.android.com/guide/playcore/in-app-updates/test):
install a build containing this feature, upload one with a higher version code,
open its sharing link without installing it, then reopen the installed app.

`lib/app/` contains the app shell, header, and theme. `lib/features/prayer_times/`
contains the timetable view, calculation, and data loading. The Android and iOS
apps bundle the IZ timetable and calculate 14.6° times locally using a pinned
PrayTimes v2.3 adaptation. Both methods work offline from the first launch.
The 14.6° night markers match the web reference rounding; IZ keeps its existing
next-day Fajr and elapsed-time calculation. Widget payloads and dated reminder
alarms are prepared locally for the following week and refreshed in the background.

Android’s Prayer Checklist widget starts at 4×2 and adapts to a compact 4×1 or
an expanded 4×3 with a completion ring. Tap a prayer to mark it or undo the check.
All checklist instances share a saved five-prayer record, while their appearance
settings remain independent. The record changes at the configured timetable’s
Sabah/Fajr, retaining the previous day’s checks after midnight. Missing timetable
data preserves saved records and shows the existing unavailable state.

The calendar uses Saat Tarih's keyless Diyanet-based occasion dates (CC BY 4.0),
with only Ramadan, the odd nights of its last ten nights (21, 23, 25, 27, 29), both Eids, Arafah, and Ashura.
The existing Hijri month-start feed also marks all days of the four sacred months
(Rajab, Dhul-Qa'dah, Dhul-Hijjah, and Muharram) with one shared calendar legend.
These month markings are separate from prayer-table occasions.
Bundled 2026–2027 dates work offline; valid updates are saved and checked daily
when the calendar opens. The feed covers 2026–2031 and marks later years as
projected. Occasion dates may differ from the official IZ BiH Takvim. Prayer
times on the calendar use the same local calculations as the home screen.

Bijeli dani (White Days) use the existing Hijri month starts: days 13–15,
including Ramadan, and 14–15 in Dhul-Hijjah, excluding the day of Tashreeq.
The calendar shows their legend, dots, and selected-day event; Upcoming occasions
shows only the current or next monthly block. One Android reminder row offers
Day before (08:00) and On date (00:00), Sarajevo time, each repeating once per
Hijri-month block. Bijeli dani widget support is planned separately.

Run `node scripts/sync-mobile-assets.mjs` from the repo root after changes to
the web timetable, cities, prayer labels, or artwork. Commit the regenerated
mobile assets with their source changes.
