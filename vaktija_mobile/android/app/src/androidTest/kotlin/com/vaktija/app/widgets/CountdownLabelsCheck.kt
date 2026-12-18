package com.vaktija.app.widgets

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Parcel
import android.util.SizeF
import android.widget.FrameLayout
import android.widget.TextView
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.concurrent.FutureTask

// adb shell am instrument -w app.vaktija.test/com.vaktija.app.widgets.CountdownLabelsCheck
// Countdown only: add -e countdownOnly true -e ownership true after granting appwidget bind access.
class CountdownLabelsCheck : Instrumentation() {
    private var settingsOnly = false
    private var countdownOnly = false
    private var ownership = false
    private var reminderScenario: String? = null
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        settingsOnly = arguments?.getString("settingsOnly") == "true"
        countdownOnly = arguments?.getString("countdownOnly") == "true"
        ownership = arguments?.getString("ownership") == "true"
        reminderScenario = arguments?.getString("reminderScenario")
        start()
    }

    override fun onStart() {
        try {
            reminderScenario?.let {
                prepareReminderPriorityScenario(targetContext, it)
                finish(Activity.RESULT_OK, Bundle().apply { putString("stream", "\nReminder scenario: $it\n") })
                return
            }
            val checks = FutureTask {
                if (countdownOnly) {
                    checkCountdownMarkers(targetContext)
                    if (ownership) checkCountdownOwnership(targetContext)
                    return@FutureTask
                }
                if (settingsOnly) {
                    VaktijaSettingsCheck.run(targetContext)
                    return@FutureTask
                }
                val context = targetContext
                checkWidgetPickerLocales(context)
                checkPrayerChecklist(context)
                val widgetManager = android.appwidget.AppWidgetManager.getInstance(context)
                for (layout in PrayerWidgetLayout.entries) {
                    val id = widgetManager.getAppWidgetIds(PrayerWidgetGallery.provider(context, layout)).lastOrNull()
                        ?: continue
                    val options = widgetManager.getAppWidgetOptions(id)
                    val preview = PrayerWidgetGallery.previewSize(context, layout)
                    @Suppress("DEPRECATION")
                    val sizes = options.getParcelableArrayList<SizeF>(android.appwidget.AppWidgetManager.OPTION_APPWIDGET_SIZES)
                    val landscape = context.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
                    val expected = if (landscape) sizes?.maxByOrNull { it.width } else sizes?.minByOrNull { it.width }
                    if (expected != null) check(preview.size == expected) { "$layout preview must use launcher bounds" }
                    check(preview.hostScale == options.getFloat("hsResizeRatio", 1f).coerceIn(.5f, 2f)) {
                        "$layout preview must use launcher scaling"
                    }
                }
                val galleryData = HomeWidgetPlugin.getData(context)
                val beforeGallery = galleryData.all.toMap()
                val snapshot = PrayerCountdown.appearance(galleryData, -1).copy(
                    opacity = 83, theme = CountdownTheme.DARK, ringThickness = RingThickness.BOLD,
                    occasionReminders = setOf("calendar.qadr.21.onDate"),
                    sunrise = false, midnight = true,
                )
                val parcel = Parcel.obtain()
                try {
                    parcel.writeBundle(Bundle().apply {
                        putSerializable(PrayerWidgetGallery.extraAppearance, snapshot)
                    })
                    parcel.setDataPosition(0)
                    @Suppress("DEPRECATION")
                    val restored = parcel.readBundle(CountdownAppearance::class.java.classLoader)
                        ?.getSerializable(PrayerWidgetGallery.extraAppearance)
                    check(restored == snapshot) { "Pin and saved-state snapshots must preserve appearance" }
                } finally {
                    parcel.recycle()
                }
                PrayerWidgetPinReceiver().onReceive(context, Intent()
                    .putExtra(PrayerWidgetGallery.extraLayout, "COUNTDOWN")
                    .putExtra(PrayerWidgetGallery.extraAppearance, snapshot))
                check(galleryData.all == beforeGallery) { "An unconfirmed pin must not save appearance" }
                WidgetLayoutCheck.run(context)
                OccasionCountdownCheck.run(context)
                checkFastingCountdown(context)
                checkCountdownMarkers(context)
                if (ownership) {
                    checkCountdownOwnership(context)
                    checkFastingOwnership(context)
                    checkOccasionOwnership(context)
                }
                checkTimetableGear(context)
                checkWidgetStates(context)
                val highlightPreferences = context.getSharedPreferences("highlight_color_check", Context.MODE_PRIVATE)
                highlightPreferences.edit().clear().commit()
                try {
                    val original = PrayerCountdown.appearance(highlightPreferences, 101)
                        .copy(highlightNext = true, highlightCurrent = true)
                    check(original.highlightNextColor == CountdownRingColor.GREEN)
                    check(original.highlightCurrentColor == CountdownRingColor.BLUE)
                    val originalEditor = highlightPreferences.edit()
                    PrayerCountdown.writeAppearance(originalEditor, 101, original)
                    originalEditor.commit()
                    for (color in CountdownRingColor.entries) {
                        val editor = highlightPreferences.edit()
                        PrayerCountdown.writeAppearance(editor, 202, original.copy(highlightNextColor = color))
                        editor.commit()
                        check(PrayerCountdown.appearance(highlightPreferences, 202) == original.copy(highlightNextColor = color))
                        check(PrayerCountdown.appearance(highlightPreferences, 101).highlightNextColor == CountdownRingColor.GREEN)
                    }
                    val currentEditor = highlightPreferences.edit()
                    PrayerCountdown.writeAppearance(currentEditor, 202, original.copy(highlightCurrentColor = CountdownRingColor.AMBER))
                    currentEditor.commit()
                    val shifted = PrayerCountdown.appearance(highlightPreferences, 202)
                    check(shifted.highlightCurrentColor == CountdownRingColor.AMBER && shifted.highlightNextColor == CountdownRingColor.GREEN)
                    check(PrayerCountdown.appearance(highlightPreferences, 101).highlightCurrentColor == CountdownRingColor.BLUE)
                    val editor = highlightPreferences.edit()
                    PrayerCountdown.removeAppearance(editor, 202)
                    editor.commit()
                    check(highlightPreferences.all.keys.none { it.endsWith(".202") })
                } finally {
                    highlightPreferences.edit().clear().commit()
                }
                val appearance = PrayerCountdown.appearance(
                    context.getSharedPreferences("countdown_label_check", Context.MODE_PRIVATE), -1,
                ).copy(showPrayerTime = true)
                for ((bosnian, noon) in listOf(true to "Džuma", false to "Jumu'ah", true to "Podne", false to "Dhuhr")) {
                    val day = if (noon in listOf("Džuma", "Jumu'ah")) "2026-11-27" else "2026-11-26"
                    val rows = listOf("fajr" to "05:00", "dhuhr" to "12:00", "asr" to "15:00", "maghrib" to "17:00", "isha" to "19:00").map { (kind, time) ->
                        WidgetPrayer(kind, if (kind == "dhuhr") noon else "unused", time, false, day, "${day}T${time}:00.000Z")
                    }
                    for ((hour, expected) in listOf("09" to noon, "04" to if (bosnian) "Sabah" else "Fajr")) {
                        val now = PrayerCountdown.parseTime("${day}T${hour}:00:00.000Z", PrayerCountdown.timestampParser())!!
                        val render = PrayerCountdown.prepare(
                            context, WidgetSettings("check", "Sarajevo", bosnian, true), now,
                            null, rows, null, null, { R.drawable.widget_dhuhr },
                        )
                        for (wide in listOf(false, true)) {
                            // Both the settings preview and launcher use this renderer.
                            for (id in listOf(null, -1)) {
                                val view = render.views(SizeF(if (wide) 240f else 156f, 72f), 1f, appearance, id)
                                    .apply(context, FrameLayout(context))
                                val title = view.findViewById<TextView>(R.id.widget_countdown_title)
                                val time = if (hour == "09") "12:00" else "05:00"
                                check(title.text.toString() == if (wide) "$expected · $time" else expected) { title.text }
                                check(title.contentDescription.toString() == if (wide) "$expected, $time" else expected) { title.contentDescription }
                            }
                        }
                    }
                }
            }
            runOnMainSync(checks)
            checks.get()
            if (settingsOnly) VaktijaSettingsCheck.checkMarkerInteraction(this)
            if (ownership && !countdownOnly) checkChecklistInteraction(this)
            finish(Activity.RESULT_OK, Bundle().apply {
                putString("stream", if (countdownOnly) "\nCountdown markers: 144 renders, exact boundaries, midnight rollover, labels and persistence passed.\n" +
                    (if (ownership) "Independent widget targets and scheduling passed.\n" else "")
                    else if (settingsOnly) "\nWidget settings controls passed in both themes at large text.\n"
                    else "\nPrayer checklist state, Sabah boundaries, persistence, resize layouts and localization passed. Occasion transitions, DST, odd-night dawn, localization, 14 choices, rendering and independent settings passed. Widget states passed. Timetable gear passed (5 cases). Countdown labels passed (32 cases). Fasting transitions passed (72 cases). Highlight color persistence passed (5 colors).\n")
            })
        } catch (error: Throwable) {
            finish(Activity.RESULT_CANCELED, Bundle().apply { putString("stream", error.stackTraceToString()) })
        }
    }
}

private fun checkCountdownMarkers(context: Context) {
    val preferences = context.getSharedPreferences("countdown_markers_check", Context.MODE_PRIVATE)
    preferences.edit().clear().commit()
    val defaults = PrayerCountdown.appearance(preferences, 101)
    val parser = PrayerCountdown.timestampParser()
    fun at(day: String, time: String) = PrayerCountdown.parseTime("${day}T${time}:00.000Z", parser)!!
    fun row(day: String, kind: String, time: String) =
        WidgetPrayer(kind, if (kind == "dhuhr") "Podne" else "unused", time, false, day, "${day}T${time}:00.000Z")
    fun rows(day: String) = listOf("midnight" to "00:30", "fajr" to "05:00", "sunrise" to "07:00",
        "dhuhr" to "12:00", "asr" to "15:00", "maghrib" to "17:00", "isha" to "19:00")
        .map { (kind, time) -> row(day, kind, time) }
    val yesterday = rows("2026-12-05")
    val today = rows("2026-12-06")
    val tomorrow = rows("2026-12-07")
    try {
        check(defaults.sunrise && defaults.midnight)
        // Previously selected alternate names remain enabled with their regular labels.
        preferences.edit().putString("vaktija.widgets.countdown.sunrise.303", "END").commit()
        check(PrayerCountdown.appearance(preferences, 303).sunrise)
        for (sunrise in listOf(false, true)) for (midnight in listOf(false, true)) {
            val appearance = defaults.copy(sunrise = sunrise, midnight = midnight)
            val editor = preferences.edit()
            PrayerCountdown.writeAppearance(editor, 202, appearance)
            editor.commit()
            check(PrayerCountdown.appearance(preferences, 202) == appearance)
            check(PrayerCountdown.appearance(preferences, 101) == defaults) { "Widget choices must be independent" }
            for (bosnian in listOf(true, false)) {
                val localized = PrayerCountdown.localizedContext(context, WidgetSettings("check", "Sarajevo", bosnian, true))
                for (time in listOf("00:00", "00:29", "00:30", "04:59", "05:00", "06:59", "07:00", "19:00", "23:59")) {
                    val night = midnight && time in listOf("00:00", "00:29", "19:00", "23:59")
                    val dawnEnd = sunrise && time in listOf("05:00", "06:59")
                    val target = if (night) "00:30" else if (dawnEnd) "07:00"
                        else if (time in listOf("05:00", "06:59", "07:00")) "12:00" else "05:00"
                    val targetDay = if (time in listOf("19:00", "23:59")) "2026-12-07" else "2026-12-06"
                    val render = PrayerCountdown.prepare(context, WidgetSettings("check", "Sarajevo", bosnian, true),
                        at("2026-12-06", time), yesterday, today, tomorrow, null, { R.drawable.widget_fajr },
                        sunrise = sunrise, midnight = midnight)
                    check(render.nextPrayer == at(targetDay, target)) { "$sunrise/$midnight at $time" }
                    check(render.nextMinute == at("2026-12-06", time) + PrayerCountdown.minute)
                    val expected = when {
                        night -> localized.getString(R.string.widget_countdown_midnight)
                        dawnEnd -> localized.getString(R.string.widget_countdown_sunrise)
                        target == "12:00" -> "Podne"
                        else -> localized.getString(R.string.widget_countdown_fajr)
                    }
                    for (id in listOf(null, 202)) {
                        val view = render.views(SizeF(156f, 72f), 1f, appearance, id).apply(context, FrameLayout(context))
                        check(view.findViewById<TextView>(R.id.widget_countdown_title).text.toString() == expected)
                    }
                }
            }
        }
        // Calendar days can have two midpoints, or none. Keep both dated events.
        val double = today + row("2026-12-06", "midnight", "23:45")
        val render = PrayerCountdown.prepare(context, null, at("2026-12-06", "22:00"), yesterday, double, tomorrow,
            null, { R.drawable.widget_midnight }, midnight = true)
        check(render.nextPrayer == at("2026-12-06", "23:45"))
        val missing = PrayerCountdown.prepare(context, null, at("2026-12-06", "19:00"), yesterday,
            today.filter { it.kind != "midnight" }, tomorrow, null, { R.drawable.widget_midnight }, midnight = true)
        check(missing.nextPrayer == at("2026-12-07", "00:30"))
        val noTomorrow = PrayerCountdown.prepare(context, null, at("2026-12-06", "19:00"), yesterday, today,
            null, null, { R.drawable.widget_midnight }, midnight = true)
        check(noTomorrow.nextPrayer == null) { "Never reuse an expired midpoint" }
        val editor = preferences.edit()
        PrayerCountdown.removeAppearance(editor, 202)
        editor.commit()
        check(PrayerCountdown.appearance(preferences, 202) == defaults)
        check(preferences.all.keys.none { it.endsWith(".202") })
    } finally {
        preferences.edit().clear().commit()
    }
}

private fun checkCountdownOwnership(context: Context) {
    val host = android.appwidget.AppWidgetHost(context, 98274)
    val manager = android.appwidget.AppWidgetManager.getInstance(context)
    val data = context.getSharedPreferences("countdown_ownership_check", Context.MODE_PRIVATE)
    val ids = mutableListOf<Int>()
    val now = System.currentTimeMillis()
    val key = "77.iz.bs"
    val day = PrayerWidgetRenderer.dayKey(0, now)
    val sunrise = now + 10 * PrayerCountdown.minute
    val dhuhr = now + 60 * PrayerCountdown.minute
    val rows = org.json.JSONArray()
    for ((kind, offset) in listOf("fajr" to -60, "sunrise" to 10, "dhuhr" to 60,
        "asr" to 120, "maghrib" to 180, "isha" to 240, "midnight" to 300)) {
        val at = now + offset * PrayerCountdown.minute
        rows.put(org.json.JSONObject().put("kind", kind).put("name", if (kind == "dhuhr") "Podne" else kind)
            .put("time", "12:00").put("nextDay", false)
            .put("at", PrayerCountdown.timestampParser().format(java.util.Date(at))))
    }
    data.edit().clear()
        .putString("vaktija.widgets.configuration", org.json.JSONObject().put("version", 1).put("key", key)
            .put("city", 77).put("cityName", "Sarajevo").put("method", "iz").put("language", "bs")
            .put("timezone", "Europe/Sarajevo").toString())
        .putString("vaktija.widgets.day.$key.$day", org.json.JSONObject().put("version", 2).put("configuration", key)
            .put("day", day).put("weekday", "Sunday").put("date", day).put("shortDate", "06.12.2026.")
            .put("calendarRows", rows).put("calendarComplete", true).toString()).commit()
    try {
        for (index in 0..1) {
            val id = host.allocateAppWidgetId()
            ids.add(id)
            check(manager.bindAppWidgetIdIfAllowed(id, PrayerWidgetGallery.provider(context, PrayerWidgetLayout.COUNTDOWN)))
            val editor = data.edit()
            PrayerCountdown.writeAppearance(editor, id, PrayerCountdown.appearance(data, id).copy(
                sunrise = index == 0))
            editor.commit()
        }
        // Updating just one copy must retain the other copy's earlier transition.
        PrayerWidgetRenderer.update(context, manager, intArrayOf(ids[1]), PrayerWidgetLayout.COUNTDOWN, data)
        for ((index, target) in listOf(sunrise, dhuhr).withIndex()) {
            check(PrayerWidgetRenderer.countdownPreview(context, data,
                appearance = PrayerCountdown.appearance(data, ids[index])).nextPrayer == target)
        }
        for ((index, expected) in listOf("Izlazak sunca", "Podne").withIndex()) {
            val view = host.createView(context, ids[index], manager.getAppWidgetInfo(ids[index]))
            check(view.findViewById<TextView>(R.id.widget_countdown_title).text.toString() == expected)
        }
        val stored = context.getSharedPreferences("InternalHomeWidgetPreferences", Context.MODE_PRIVATE)
            .getString("scheduledUpdates.${PrayerCountdownWidget::class.java.name}", null)
        val scheduled = org.json.JSONArray(stored)
        val targets = (0 until scheduled.length()).map { scheduled.getLong(it) }.toSet()
        check(targets == setOf(sunrise, dhuhr)) { "Both widget targets must stay scheduled: $targets" }
    } finally {
        host.deleteHost()
        data.edit().clear().commit()
        PrayerWidgetRenderer.refreshInstalled(context)
    }
}
