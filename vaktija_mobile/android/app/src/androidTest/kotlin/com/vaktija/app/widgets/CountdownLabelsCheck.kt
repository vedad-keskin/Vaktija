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
class CountdownLabelsCheck : Instrumentation() {
    private var settingsOnly = false
    private var ownership = false
    private var reminderScenario: String? = null
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        settingsOnly = arguments?.getString("settingsOnly") == "true"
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
                if (ownership) {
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
            if (ownership) checkChecklistInteraction(this)
            finish(Activity.RESULT_OK, Bundle().apply {
                putString("stream", if (settingsOnly) "\nWidget settings controls passed in both themes at large text.\n"
                    else "\nPrayer checklist state, Sabah boundaries, persistence, resize layouts and localization passed. Occasion transitions, DST, odd-night dawn, localization, 14 choices, rendering and independent settings passed. Widget states passed. Timetable gear passed (5 cases). Countdown labels passed (32 cases). Fasting transitions passed (72 cases). Highlight color persistence passed (5 colors).\n")
            })
        } catch (error: Throwable) {
            finish(Activity.RESULT_CANCELED, Bundle().apply { putString("stream", error.stackTraceToString()) })
        }
    }
}
