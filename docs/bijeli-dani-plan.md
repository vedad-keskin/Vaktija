# Bijeli dani: investigation and delivery plan

Investigated on 12 December 2026 against commit `832bbaa`. Parts 1–2 are implemented: calendar markings and the current/next monthly row, plus one Bijeli dani reminder row covering every Hijri month, including Ramadan. Part 3, native widget support, remains planned.

## Recommended behavior

Treat **Bijeli dani / White Days** as one recurring Hijri-month occasion, with one date range per eligible month. Generate every occurrence from the existing Hijri month starts, then choose what each screen displays. Do not reduce the underlying dates to the one row shown in Upcoming occasions.

| Surface | Behavior |
| --- | --- |
| Calendar legend | One clickable Bijeli dani item, with a distinct color that works in both themes. |
| Calendar days | A dot on each eligible day. Keep overlapping sacred-month dots and the existing background-color priority. Include the name in the accessible day label. |
| Selected day's prayer panel inside the calendar | Show a Bijeli dani event tile under that selected day's prayer times, alongside its other events, when the day belongs to the range. |
| Upcoming occasions | One row for the current range, or the next range if none is active. Include the Hijri month and Gregorian date range. Advance after the range ends; do not list a year's worth of repeated monthly rows. |
| Reminders | One new Bijeli dani row, initially off. Each enabled option repeats once per eligible monthly block. **The user confirmed once per block, not daily alerts.** |
| Android occasion widget | Optional final phase: add a choice to the existing Occasion Countdown widget. Keep it out of the existing general automatic occasion sequence. |

Use the same calendar behavior on web and mobile. The prayer-times placement refers to the existing selected-day panel inside the calendar; the main prayer-times page is outside scope. Reminders and home-screen widgets follow the existing Android support; this feature does not add iOS notification or widget support.

## Date rules and exceptions

1. Normally use Hijri days **13–15**, calculated as month start + 12 days through month start + 14 days, inclusive. This is the rule described by [Islam.ba / the Islamic Community in Bosnia and Herzegovina](https://www.islam.ba/pitanja-i-odgovori/post-i-ramazan/nagrada-za-post-bijelih-dana).
2. **Include Ramadan's 13th–15th in the calendar.** The name refers to the middle days of every lunar month, including Ramadan; those days fall within the obligatory Ramadan fast, not an additional voluntary fast. Sources: [Dar Al-Ifta's definition](https://www.dar-alifta.org/en/fatwa/details/22370/the-white-days-and-the-basis-of-their-designation) and [Islam.ba on obligatory Ramadan fasting](https://www.islam.ba/teme/fikh/kako-i-kada-je-propisan-post). The restriction concerns the widget's automatic occasion sequence: selecting Ramadan must never advance to Bijeli dani or interrupt its odd-night transitions.
3. In **Zul-hidždže, use 14–15 only** for this fasting feature. The 13th is a day of Tashreeq, on which ordinary voluntary fasting is prohibited. Explain the omission in the occasion's detail copy; do not silently shift the range to 14–16. Source: [Egypt's Dar Al-Ifta](https://www.dar-alifta.org/en/fatwa/details/917/fasting-on-the-days-of-tashreeq).
4. Use the app's existing calendar source and retain its date-source disclaimer. No second Hijri library, moon-phase calculation, new endpoint, or manually maintained list is needed.
5. Generate dates only inside validated Hijri coverage. If month data is unavailable, omit the occurrence rather than guessing. Keep civil date calculations in UTC and derive today's date and reminder instants using the existing Europe/Sarajevo helpers.
6. A Gregorian month can contain parts of two Hijri-month blocks. Recurrence must follow Hijri month starts, never a Gregorian monthly repeat or a fixed 30-day interval.

Examples calculated from the repository's current bundled data, not independent official date announcements:

| Hijri month | Result |
| --- | --- |
| Redžeb 1448 | 22–24 December 2026 |
| Ša'ban 1448 | 21–23 January 2027 |
| Ramadan 1448 | 20–22 February 2027, alongside Ramadan |
| Ševval 1448 | 21–23 March 2027 |
| Zul-hidždže 1448 | 20–21 May 2027; 19 May excluded |
| Ša'ban 1449 | 10–12 January 2028, despite its month starting in December 2027 |

## What exists and what needs care

- [`occasions.dart`](../vaktija_mobile/lib/features/calendar/occasions.dart) already parses and validates Hijri month starts and derives sacred-month ranges. The bundled [`hijri.json`](../vaktija_mobile/assets/calendar/hijri.json) covers 21 December 2025 through 13 January 2032 inclusive. This is enough to calculate the monthly ranges offline.
- [`calendar_page.dart`](../vaktija_mobile/lib/features/calendar/calendar_page.dart) already renders a legend, overlapping dots, selected-day occasions, and a 12-month upcoming list. Adding all monthly ranges directly to that list would create unnecessary repeated rows. Group only the presentation of Bijeli dani.
- Web has a matching model in [`occasions.ts`](../src/app/features/calendar/occasions.ts) and a matching calendar in [`calendar.page.ts`](../src/app/features/calendar/calendar.page.ts). Both apps consume the same JSON assets, but their date-rule code must be kept aligned.
- [`calendar_reminders.dart`](../vaktija_mobile/lib/features/calendar/calendar_reminders.dart) already schedules one alarm per occurrence start and enabled option, up to 366 days ahead. Its existing timings are **08:00 the day before** and **00:00 on the date**, Sarajevo time. Reuse these timings and make the monthly scope explicit in the UI.
- Calendar reminders appear both on the calendar and in notification settings through [`calendar_reminders_panel.dart`](../vaktija_mobile/lib/features/calendar/calendar_reminders_panel.dart). One new target can cover both.
- Notification IDs use `CalendarTarget.index`. **Append the new target; do not insert it among existing targets**, which would renumber existing alarms.
- [`occasion_widget_data.dart`](../vaktija_mobile/lib/features/calendar/occasion_widget_data.dart) currently identifies each occurrence by its Hijri year. Monthly occurrences need a stable **Hijri year + month** identity, such as `1448-07`, to avoid collisions and survive corrected Gregorian dates.
- [`OccasionCountdown.kt`](../vaktija_mobile/android/app/src/main/kotlin/com/vaktija/app/widgets/OccasionCountdown.kt) validates all entries together. An unknown choice or duplicate identity rejects the entire payload, hiding existing occasions too. Update the native reader before publishing monthly widget entries. Preserve the limits on payload size and entry validation.
- The same widget has explicit Ramadan-to-odd-night behavior and otherwise follows the next dated occasion. Putting monthly entries into that generic timeline would change what existing automatic widgets follow. Exclude them from that candidate list.
- App and widget reminder selections already merge into a set in [`prayer_reminders.dart`](../vaktija_mobile/lib/features/prayer_times/prayer_reminders.dart). Reuse that ownership and deduplication behavior.

## Delivery in three parts

Each part should be a working, reviewable change. Keep the new ranges separate from the annual `calendarOccasions` output until a consumer is ready for them, following the existing separate sacred-month ranges. This prevents the first calendar change from feeding an unsupported type into the reminder target mapper or native widget parser.

### 1. Calendar and date rules

- Append `whiteDays` to `OccasionKind`, with Bosnian and English labels.
- Add a small derived range getter beside `HijriCalendar.sacredMonths`. Reuse `Occasion`; no recurrence framework or new dependency.
- Mirror the rule in the web model. Keep annual occasion parsing and the existing Ramadan range calculation unchanged.
- Add ranges to calendar markings and the event tiles under the calendar's selected-day prayer times. Show Bijeli dani only when the selected date is in an eligible range. Add one color and the short explanation/source links using the current occasion-row pattern.
- In Upcoming occasions, retain only the earliest current/future Bijeli dani range while leaving other occasion types alone. Include the Hijri month so the recurring row is identifiable.
- Do not export the new ranges to widgets or reminders in this part.

**Done when:** both calendars show the legend, dots, selected-day entry, and exactly one upcoming Bijeli dani row; Ramadan has both markings; Zul-hidždže excludes the 13th. Existing Ramadan, Eid, sacred-month overlap, navigation, and language behavior still pass.

### 2. Monthly reminders

Implemented on 12 December 2026: **one Bijeli dani entry, with Day before and On date, working in every Hijri month including Ramadan.** The behavior and acceptance criteria are recorded below.

| Setting | When it alerts, Europe/Sarajevo | Repeats |
| --- | --- | --- |
| Dan prije / Day before | 08:00 on the day before the monthly block starts | Every Hijri month |
| Na datum / On date | 00:00 at the start of the first day of the monthly block | Every Hijri month |

Both switches start off and are independent. Turning either on once applies it to all future months; no monthly re-enabling is required. If both are on, send two alerts per monthly block. Do not send additional alerts on its second or third day.

**Dates and notification behavior**

- Reuse `HijriCalendar.whiteDays` as the date source, including its Ramadan ranges and its existing Zul-hidždže exception. Do not calculate a second set of dates or use a Gregorian recurring alarm.
- Ordinarily, Day before means Hijri day 12 at 08:00; On date means day 13 at 00:00. In Zul-hidždže, these are day 13 at 08:00 and day 14 at 00:00 because the fasting block is 14–15.
- Reuse the existing notification titles: `Sutra: Bijeli dani` / `Danas: Bijeli dani`, with English equivalents. Keep the block's Gregorian start date in the body and open that date in the calendar on tap. A day-before notification on 13 Zul-hidždže therefore says tomorrow, never that fasting is recommended today.
- Keep all monthly ranges available to the scheduler. The calendar's one-row Upcoming occasions grouping must not limit reminders to the next occurrence.
- Schedule only future triggers inside the existing 366-day horizon and validated Hijri coverage. Enabling after one trigger has passed does not send a late catch-up alert; any remaining enabled future trigger can still fire.
- Reuse bundled/cached dates offline, refresh when available, and replenish through the existing background/app refresh. Date corrections cancel obsolete alarms and schedule replacements. Keep current notification permissions, exact-alarm handling, global pause, and saved selections.

**Smallest implementation**

1. In `occasions.dart`, append `CalendarTarget.whiteDays` at the end of the enum. It yields `calendar.whiteDays.dayBefore` and `calendar.whiteDays.onDate`. Appending preserves existing target indices and notification IDs; no preference migration is needed.
2. In `calendar_reminders.dart`, add `calendar.hijri?.whiteDays` to the event list in `calendarAlarms`. Every monthly block maps to that same target; its start date keeps its alarm IDs distinct. Reuse `CalendarReminder.trigger` and the existing scheduling/cancellation code.
3. The shared `CalendarRemindersPanel` already iterates over targets, so the new target adds one row in both the calendar and notification settings. Add a short localized note: `Bijeli dani: jednom mjesečno, na početku perioda.` / `White Days: once per month, at the start of the period.` Keep the existing two columns, bells, persistence, and error handling.
4. Extend the existing calendar reminder and calendar UI tests. Do not modify the native widget choices, widget payload, general automatic occasion sequence, or daily Sehur/Iftar reminders in this phase. The existing reminder scheduler already handles refresh and cancellation; no new service or background task is needed.

**Acceptance checks**

- Exactly one Bijeli dani row and two independent options in both locations, with Bosnian/English labels; initially off and still selected after reopening.
- One enabled key schedules successive months, including Redžeb, Ša'ban, Ramadan, and Ševval; both keys produce exactly two alarms per block, not daily duplicates.
- Verify Sarajevo 08:00/00:00 across DST and a Gregorian year boundary, past-trigger exclusion, the 366-day horizon, and the Zul-hidždže start on the 14th.
- Existing target indices and alarm IDs remain unchanged; new IDs are unique across months and options. No new widget entry is exported.
- Disabling cancels future alarms for that key; pausing preserves choices while preventing delivery; corrected Hijri dates replace obsolete alarms. Reuse existing scheduler coverage and add focused regression checks where needed.
- Focused gates: `flutter test test/calendar_reminders_test.dart test/calendar_test.dart test/prayer_reminders_test.dart test/notifications_test.dart`. Existing widget-owned selections continue to merge without duplicate scheduling; no Bijeli dani widget controls are introduced yet.

**Done when:** one saved row controls every month's block, including Ramadan, at the existing two reminder times; all acceptance checks pass and the existing prayer, occasion, and widget flows keep their behavior.

### 3. Optional Android occasion-widget support

- Extend the native choice allowlist, localized choice arrays, icon mapping, and occurrence-ID validation before adding monthly rows to the Flutter payload.
- Publish one entry per eligible month with a `YYYY-MM` Hijri identity. Keep the existing identity format for all old choices.
- Add Bijeli dani to the existing picker, not a new widget type. Keep it out of the generic automatic occasion candidate list so existing widgets retain their current sequence.
- For an explicitly selected Bijeli dani widget, reuse the automatic switch to follow the next eligible monthly block. With automatic mode off, retain the existing pinned-occurrence behavior and the **Track next occurrence** button. Explain monthly advancement in the choice's settings text.
- Reuse the same two reminder keys and existing app/widget deduplication. Do not modify the separate daily Sehur/Iftar widget or its reminders.
- Include Ramadan-month dates for an explicitly chosen Bijeli dani widget. Keep all Bijeli dani entries out of the general automatic sequence so a widget set to Ramadan continues through its existing odd-night and Eid transitions.

**Done when:** successive months have distinct identities, a corrected date retains selection, monthly rollover includes Ramadan, app/widget reminder ownership works, and the existing Ramadan → 21/23/25/27/29 nights → Eid sequence passes with the new monthly entries present.

## Checks to add as the parts land

Extend the existing tests; no new test framework is needed.

- Date rules: 13–15 including Ramadan, 14–15 in Zul-hidždže, 29/30-day transitions, Gregorian year crossing, and no dates outside Hijri coverage.
- Calendar: overlapping sacred-month dots, readable legend in both themes, accessible day labels, one recurring upcoming row, and a Bijeli dani event tile under the selected date's prayer times on eligible days only, in Bosnian and English.
- Reminders: multiple monthly blocks from one key, existing Sarajevo timings including DST, unique IDs, no existing target renumbering, corrected-date cancellation, and app/widget deduplication.
- Widget: year-month ID parsing and uniqueness, corrected-date identity, monthly advancement, and existing Ramadan/odd-night transitions with monthly entries in the same payload.

Baseline checks run during this investigation:

- `flutter test test/calendar_test.dart test/calendar_reminders_test.dart`: **8 passed**.
- `npm.cmd test -- --watch=false --include=src/app/features/calendar/calendar.spec.ts`: **5 passed**. The initial sandboxed run could not resolve local files; the rerun outside the sandbox passed.
- Android device checks were inspected, not run; they are required when the optional widget part changes native behavior.

Part 1 verification:

- Mobile calendar and existing reminder checks: **9 passed**. The widget payload test still exposes exactly the original 14 choices.
- Web calendar checks: **8 passed**, including both languages, overlapping Ramadan/sacred-month markings, selected-day events, and current-to-next monthly rollover.
- Production web build: **passed**, with existing CSS-budget and CommonJS dependency warnings.
- Flutter analysis: **no errors or warnings**. The strict command exits nonzero for 70 informational notices on existing deprecated Material imports and brace-style issues; `flutter analyze --no-pub --no-fatal-infos` passes.

Part 2 verification:

- `flutter test --no-pub test/calendar_reminders_test.dart test/calendar_test.dart test/prayer_reminders_test.dart test/notifications_test.dart`: **24 passed**.
- Checks cover both independent options across months, Ramadan inclusion, the Zul-hidždže exception, Sarajevo time offsets, past-trigger exclusion, year crossing, unique IDs, shared controls, pause, disabling, and replacing alarms after a corrected Hijri calendar.
- Native widget choices and payload are unchanged; existing 14-choice widget export checks still pass.

Parts 1–2 are complete. Optional native widget support remains in part 3. Custom artwork and additional fasting features can wait until they are requested.
