package com.vaktija.app.widgets

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetScheduler
import org.json.JSONArray
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.format.DateTimeFormatter

internal object OccasionCountdown {
    private val zone = ZoneId.of("Europe/Sarajevo")
    val choices = listOf("ramadan", "fitr", "adha", "arafah", "ashura",
        "sacredMonths.1", "sacredMonths.7", "sacredMonths.11", "sacredMonths.12",
        "qadr.21", "qadr.23", "qadr.25", "qadr.27", "qadr.29")

    data class Entry(val choice: String, val start: LocalDate, val end: LocalDate?,
        val bosnian: String, val english: String, val projected: Boolean, val evening: Boolean, val occurrence: String)
    data class Display(val title: String, val text: String, val icon: Int, val nextUpdate: Long, val date: String)

    fun entries(data: SharedPreferences): List<Entry> = try {
        val raw = data.getString("vaktija.widgets.occasions", null)
        if (raw == null) emptyList() else {
            require(raw.length <= 131072)
            val rows = JSONArray(raw)
            require(rows.length() <= 500)
            (0 until rows.length()).map { index ->
                val row = rows.getJSONObject(index)
                val choice = row.getString("key")
                val start = LocalDate.parse(row.getString("start"))
                val end = if (row.isNull("end")) null else LocalDate.parse(row.getString("end"))
                val bs = row.getString("bs")
                val en = row.getString("en")
                require(choice in choices && bs.length in 1..100 && en.length in 1..100)
                require(end == null || end >= start && ChronoUnit.DAYS.between(start, end) <= 30)
                val evening = row.getBoolean("evening")
                require(evening == choice.startsWith("qadr."))
                val occurrence = row.optString("occurrence", start.toString())
                require(occurrence.matches(Regex("\\d{4}(?:-\\d{2}-\\d{2})?")))
                Entry(choice, start, end, bs, en, row.getBoolean("projected"), evening, occurrence)
            }.also { rows -> require(rows.distinctBy { it.choice to it.occurrence }.size == rows.size) }
        }
    } catch (error: Exception) {
        Log.w("OccasionCountdown", "Invalid occasion data", error)
        emptyList()
    }

    private fun day(now: Long) = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    private fun midnight(date: LocalDate) = date.atStartOfDay(zone).toInstant().toEpochMilli()

    fun orderedChoices(data: SharedPreferences, now: Long = System.currentTimeMillis()): List<String> {
        val today = day(now)
        val upcoming = entries(data).filter { entry ->
            (entry.end ?: entry.start) >= today || entry.evening && entry.start.plusDays(1) == today &&
                (dawn(data, today)?.let { it > now } == true)
        }
        fun ongoing(entry: Entry) = if (entry.evening) {
            entry.start < today || entry.start == today &&
                (prayerAt(data, today, "maghrib")?.let { it < now } == true)
        } else entry.start <= today
        val ordered = upcoming.sortedWith(compareBy<Entry> { if (ongoing(it)) 0 else 1 }.thenBy { it.start })
            .map { it.choice }.distinct()
        return ordered + choices.filterNot { it in ordered }
    }

    fun resolve(data: SharedPreferences, appearance: CountdownAppearance, now: Long = System.currentTimeMillis()): CountdownAppearance {
        // Keep the same Hijri-year occurrence when refreshed dates are corrected.
        if (appearance.occasionStart != null || appearance.occasionId != null) {
            val current = selected(data, appearance) ?: return appearance
            val active = follow(data, current, appearance.occasionAutomatic, now)
            return appearance.copy(occasion = active.choice, occasionStart = active.start.toString(), occasionId = active.occurrence)
        }
        val today = day(now)
        val selected = entries(data).filter { it.choice == appearance.occasion }
            .sortedBy { it.start }.firstOrNull {
                (if (it.evening) it.start.plusDays(1) else it.end ?: it.start) >= today
            }
        val active = selected?.let { follow(data, it, appearance.occasionAutomatic, now) }
        return appearance.copy(occasion = active?.choice ?: appearance.occasion,
            occasionStart = active?.start?.toString(), occasionId = active?.occurrence)
    }

    private fun follow(data: SharedPreferences, current: Entry, automatic: Boolean, now: Long): Entry {
        if (!automatic) return current
        val timeline = entries(data)
        fun after(entry: Entry) = timeline.filter { it.start >= entry.start &&
            !(it.choice == entry.choice && it.occurrence == entry.occurrence) && !finished(data, it, now) }
            .minByOrNull { it.start }
        if (current.choice == "ramadan") {
            // The 21st night starts on fasting day 20; day 19 is its "Tomorrow" preview.
            // Use this Ramadan's dated entries rather than another year's odd nights.
            val nights = listOf(21, 23, 25, 27, 29).mapNotNull { night ->
                timeline.firstOrNull { it.choice == "qadr.$night" && it.start == current.start.plusDays(night - 2L) }
            }
            if (nights.size == 5 && day(now) >= nights.first().start.minusDays(1)) {
                return nights.firstOrNull { !finished(data, it, now) } ?: after(nights.last()) ?: nights.last()
            }
        }
        return if (finished(data, current, now)) after(current) ?: current else current
    }

    fun next(data: SharedPreferences, appearance: CountdownAppearance, now: Long = System.currentTimeMillis()): CountdownAppearance? {
        val today = day(now)
        val current = selected(data, resolve(data, appearance, now))
        if (current != null && !finished(data, current, now)) return null
        val selected = entries(data).filter { it.choice == appearance.occasion && it.start > today &&
            (appearance.occasionStart == null || it.start.toString() > appearance.occasionStart) }
            .minByOrNull { it.start } ?: return null
        return appearance.copy(occasionStart = selected.start.toString(), occasionId = selected.occurrence)
    }

    fun selected(data: SharedPreferences, appearance: CountdownAppearance): Entry? {
        val candidates = entries(data).filter { it.choice == appearance.occasion }
        return candidates.firstOrNull { appearance.occasionId != null && it.occurrence == appearance.occasionId }
            ?: candidates.firstOrNull { it.start.toString() == appearance.occasionStart }
    }

    private fun dawn(data: SharedPreferences, date: LocalDate) = prayerAt(data, date, "fajr")

    private fun finished(data: SharedPreferences, entry: Entry, now: Long): Boolean {
        val today = day(now)
        if (!entry.evening) return entry.end?.let { today > it } ?: false
        val morning = entry.start.plusDays(1)
        return today > morning || today == morning && (dawn(data, morning)?.let { now >= it } == true)
    }

    private fun prayerAt(data: SharedPreferences, date: LocalDate, kind: String): Long? {
        val settings = PrayerWidgetRenderer.readSettings(data) ?: return null
        val fajr = PrayerWidgetRenderer.readDay(data, settings, date.toString())?.rows
            ?.firstOrNull { it.kind == kind }
        return PrayerCountdown.parseTime(fajr?.timestamp, PrayerCountdown.timestampParser())
    }

    fun display(context: Context, data: SharedPreferences, appearance: CountdownAppearance,
        now: Long = System.currentTimeMillis()): Display? {
        val entry = selected(data, resolve(data, appearance, now)) ?: return null
        val today = day(now)
        val localized = PrayerWidgetRenderer.countdownContext(context, data)
        val resources = localized.resources
        val tomorrow = ChronoUnit.DAYS.between(today, entry.start) == 1L
        var nextUpdate = midnight(today.plusDays(1))
        fun days(count: Long, past: Boolean = false): String {
            val value = resources.getQuantityString(R.plurals.widget_occasion_days, count.toInt(), count)
            return if (past) resources.getString(R.string.widget_occasion_ago, value) else value
        }
        val text = when {
            today < entry.start -> if (tomorrow) resources.getString(R.string.widget_occasion_tomorrow)
                else days(ChronoUnit.DAYS.between(today, entry.start))
            entry.evening && today == entry.start -> resources.getString(R.string.widget_occasion_tonight)
            entry.evening && today == entry.start.plusDays(1) -> {
                val cutoff = dawn(data, today) ?: return null
                if (now < cutoff) {
                    nextUpdate = cutoff
                    resources.getString(R.string.widget_occasion_tonight)
                } else resources.getString(R.string.widget_occasion_earlier_today)
            }
            entry.evening -> days(ChronoUnit.DAYS.between(entry.start.plusDays(1), today), past = true)
            entry.end == null -> return null // Never invent an unpublished range end.
            today <= entry.end -> resources.getString(if (entry.end == entry.start)
                R.string.widget_occasion_today else R.string.widget_occasion_ongoing)
            else -> days(ChronoUnit.DAYS.between(entry.end, today), past = true)
        }
        val bs = PrayerWidgetRenderer.readSettings(data)?.bosnian ?: (resources.configuration.locales[0].language == "bs")
        val name = if (bs) entry.bosnian else entry.english
        val title = if (today < entry.start && !tomorrow) resources.getString(R.string.widget_occasion_in, name) else name
        val date = entry.start.format(DateTimeFormatter.ofPattern(if (bs) "d. MMM" else "d MMM",
            resources.configuration.locales[0]))
        return Display(title, text, icon(entry.choice), nextUpdate, date)
    }

    fun icon(choice: String): Int = when (choice.substringBefore('.')) {
            "ramadan" -> R.drawable.widget_occasion_ramadan
            "fitr" -> R.drawable.widget_occasion_fitr
            "adha" -> R.drawable.widget_occasion_adha
            "arafah" -> R.drawable.widget_occasion_arafah
            "ashura" -> R.drawable.widget_occasion_ashura
            "sacredMonths" -> R.drawable.widget_occasion_sacred_months
            else -> R.drawable.widget_occasion_odd_nights
    }

    fun preview(context: Context, data: SharedPreferences, appearance: CountdownAppearance,
        now: Long = System.currentTimeMillis()): PrayerCountdown.Render = PrayerCountdown.prepare(
        context, PrayerWidgetRenderer.readSettings(data), now, null, null, null, null,
        prayerIcon = { R.drawable.widget_occasion_ramadan },
        occasion = display(context, data, appearance, now), occasionMode = true,
    )

    fun update(context: Context, manager: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        val now = System.currentTimeMillis()
        val updates = (1L..8L).map { midnight(day(now).plusDays(it)) }.toMutableList()
        for (id in ids) {
            val original = PrayerCountdown.appearance(data, id)
            val appearance = resolve(data, original, now)
            if (appearance != original) data.edit().also { PrayerCountdown.writeAppearance(it, id, appearance) }.apply()
            val render = preview(context, data, appearance, now)
            PrayerCountdown.update(context, manager, intArrayOf(id), data, render,
                OccasionCountdownWidget::class.java, schedule = false)
        }
        for (id in manager.getAppWidgetIds(PrayerWidgetGallery.provider(context, PrayerWidgetLayout.OCCASION))) {
            display(context, data, PrayerCountdown.appearance(data, id), now)?.nextUpdate?.let(updates::add)
        }
        HomeWidgetScheduler.schedule(context, OccasionCountdownWidget::class.java.name, updates.distinct())
    }
}
