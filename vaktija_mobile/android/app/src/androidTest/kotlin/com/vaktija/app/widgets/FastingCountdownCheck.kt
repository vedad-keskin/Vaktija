package com.vaktija.app.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.SizeF
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import com.vaktija.app.R
import java.io.File
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import es.antonborri.home_widget.HomeWidgetPlugin
import io.flutter.plugins.sharedpreferences.SHARED_PREFERENCES_NAME
import org.json.JSONObject

internal fun checkFastingCountdown(context: Context) {
    val parser = PrayerCountdown.timestampParser()
    fun at(day: String, time: String) = PrayerCountdown.parseTime("${day}T${time}:00.000Z", parser)!!
    fun rows(day: String) = listOf("fajr" to "05:00", "maghrib" to "17:00").map { (kind, time) ->
        WidgetPrayer(kind, "unused", time, false, day, "${day}T${time}:00.000Z")
    }
    val yesterday = rows("2026-12-05")
    val today = rows("2026-12-06")
    val tomorrow = rows("2026-12-07")
    val preferences = context.getSharedPreferences("fasting_countdown_check", Context.MODE_PRIVATE)
    val appearance = PrayerCountdown.appearance(preferences, 1).copy(showPrayerTime = true, theme = CountdownTheme.DARK)
    var cases = 0
    for ((time, title, day, target) in listOf(
        listOf("04:59", "Sehur", "2026-12-06", "05:00"),
        listOf("05:00", "Iftar", "2026-12-06", "17:00"),
        listOf("12:00", "Iftar", "2026-12-06", "17:00"),
        listOf("16:59", "Iftar", "2026-12-06", "17:00"),
        listOf("17:00", "Sehur", "2026-12-07", "05:00"),
        listOf("23:59", "Sehur", "2026-12-07", "05:00"),
    )) {
        for (bosnian in listOf(true, false)) {
            val render = PrayerCountdown.prepare(context, WidgetSettings("check", "Sarajevo", bosnian, true),
                at("2026-12-06", time), yesterday, today, tomorrow, null,
                { if (it == "fajr") R.drawable.widget_sehur else R.drawable.widget_iftar }, fasting = true)
            check(render.nextPrayer == at(day, target)) { "Wrong fasting target at $time" }
            check(render.nextMinute == at("2026-12-06", time) + PrayerCountdown.minute)
            for (theme in CountdownTheme.entries) for (wide in listOf(true, false)) {
                val view = render.views(SizeF(if (wide) 300f else 156f, 72f), 1f, appearance.copy(theme = theme), null)
                    .apply(context, FrameLayout(context))
                val label = view.findViewById<TextView>(R.id.widget_countdown_title)
                check(label.text.toString() == if (wide) "$title · $target" else title) { label.text }
                check(view.findViewById<View>(R.id.widget_countdown_icon).visibility == if (wide) View.VISIBLE else View.GONE)
                check(view.findViewById<TextView>(R.id.widget_countdown_timer).text.isNotBlank())
                cases++
            }
            if (time == "12:00" && !bosnian) {
                val size = SizeF(300f, 72f)
                val view = render.views(size, 1f, appearance, null).apply(context, FrameLayout(context))
                val density = context.resources.displayMetrics.density
                val width = (size.width * density).toInt()
                val height = (size.height * density).toInt()
                view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                view.layout(0, 0, width, height)
                val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                view.draw(Canvas(bitmap))
                File(context.getExternalFilesDir(null), "fasting-preview.png").outputStream().use {
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
                bitmap.recycle()
            }
        }
    }
    val missing = PrayerCountdown.prepare(context, null, at("2026-12-06", "17:00"),
        yesterday, today, null, null, { R.drawable.widget_sehur }, fasting = true)
    check(missing.nextPrayer == null) { "Never reuse yesterday's fasting time" }
    val changed = appearance.copy(sehurReminders = 3, iftarReminders = 4)
    val editor = preferences.edit()
    PrayerCountdown.writeAppearance(editor, 1, changed)
    editor.commit()
    check(PrayerCountdown.appearance(preferences, 1) == changed)
    check(PrayerCountdown.appearance(preferences, 2).sehurReminders == 0)
    preferences.edit().clear().commit()
    check(cases == 72)
}

// adb shell appwidget grantbind --package app.vaktija; run instrumentation with -e ownership true.
internal fun checkFastingOwnership(context: Context) {
    val host = AppWidgetHost(context, 98271)
    val manager = AppWidgetManager.getInstance(context)
    val data = HomeWidgetPlugin.getData(context)
    val preferences = context.getSharedPreferences(SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE)
    val ids = mutableListOf<Int>()
    val before = preferences.getString("flutter.fastingWidgetReminders", null)
    fun selection(): Set<String> {
        val values = JSONObject(preferences.getString("flutter.fastingWidgetReminders", "{}")!!).getJSONArray("enabled")
        return (0 until values.length()).map { values.getString(it) }.toSet()
    }
    try {
        for (ignored in 0..1) {
            val id = host.allocateAppWidgetId()
            ids.add(id)
            check(manager.bindAppWidgetIdIfAllowed(id, PrayerWidgetGallery.provider(context, PrayerWidgetLayout.FASTING)))
            val editor = data.edit()
            PrayerCountdown.writeAppearance(editor, id, PrayerCountdown.appearance(data, id).copy(sehurReminders = 2))
            editor.commit()
        }
        syncFastingReminders(context)
        check(selection().contains("fajr.10"))
        host.deleteAppWidgetId(ids[0])
        val cleanup = data.edit()
        PrayerCountdown.removeAppearance(cleanup, ids[0])
        cleanup.commit()
        syncFastingReminders(context)
        check(selection().contains("fajr.10")) { "Removing one widget must preserve the other's reminder" }
        host.deleteAppWidgetId(ids[1])
        val finalCleanup = data.edit()
        PrayerCountdown.removeAppearance(finalCleanup, ids[1])
        finalCleanup.commit()
        syncFastingReminders(context)
        val previous = before?.let { JSONObject(it).getJSONArray("enabled") }
        check(selection() == if (previous == null) emptySet<String>() else
            (0 until previous.length()).map { previous.getString(it) }.toSet())
    } finally {
        host.deleteHost()
        val cleanup = data.edit()
        for (id in ids) PrayerCountdown.removeAppearance(cleanup, id)
        cleanup.commit()
        syncFastingReminders(context)
    }
}
