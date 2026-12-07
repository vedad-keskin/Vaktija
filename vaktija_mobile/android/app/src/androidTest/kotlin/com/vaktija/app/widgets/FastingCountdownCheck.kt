package com.vaktija.app.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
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
import android.content.res.Configuration
import android.view.ContextThemeWrapper
import android.widget.LinearLayout

internal fun checkFastingCountdown(context: Context) {
    val reference = BitmapFactory.decodeResource(context.resources, R.drawable.widget_fajr)
    for (resource in listOf(R.drawable.widget_sehur, R.drawable.widget_iftar)) {
        val icon = BitmapFactory.decodeResource(context.resources, resource)
        check(icon.width == reference.width && icon.height == reference.height)
        for (y in 0 until icon.height) for (x in 0 until icon.width) {
            check(icon.getPixel(x, y) ushr 24 == reference.getPixel(x, y) ushr 24) { "Fasting frame differs at $x,$y" }
        }
        for (y in listOf(18, 40, 70, 100, 130, 146)) {
            val x = (0 until reference.width).first { reference.getPixel(it, y) ushr 24 >= 250 }
            check(icon.getPixel(x, y) == reference.getPixel(x, y)) { "Fasting rim color differs at $x,$y" }
        }
        icon.recycle()
    }
    reference.recycle()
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
                val localizedTitle = if (title == "Sehur" && !bosnian) "Suhoor" else title
                check(label.text.toString() == if (wide) "$localizedTitle · $target" else localizedTitle) { label.text }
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
    checkFastingReminderTable(context)
}

private fun checkFastingReminderTable(target: Context) {
    for (night in listOf(Configuration.UI_MODE_NIGHT_NO, Configuration.UI_MODE_NIGHT_YES)) {
        for (fontScale in listOf(1f, 2f)) {
            val context = ContextThemeWrapper(target.createConfigurationContext(Configuration(target.resources.configuration).apply {
                uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
                this.fontScale = fontScale
            }), R.style.CountdownSettingsTheme)
            val preferences = context.getSharedPreferences("fasting_table_check", Context.MODE_PRIVATE)
            val appearance = PrayerCountdown.appearance(preferences, -1).copy(sehurReminders = 1, iftarReminders = 4)
            var picked: Triple<Boolean, Int, Boolean>? = null
            val table = fastingReminderTable(context, appearance, paused = true) { sehur, bit, checked ->
                picked = Triple(sehur, bit, checked)
                true
            }
            check(table.childCount == 5) { "Table must contain a header, two dividers and two rows" }
            for (index in listOf(0, 2, 4)) check((table.getChildAt(index) as LinearLayout).childCount == 4)
            val sehur = table.findViewWithTag<View>("fasting-sehur-30")
            val iftar = table.findViewWithTag<View>("fasting-iftar-0")
            check(sehur.isSelected && iftar.isSelected)
            val node = sehur.createAccessibilityNodeInfo()
            check(node.isCheckable && node.isChecked && sehur.contentDescription.startsWith(context.getString(R.string.widget_sehur)))
            check(androidx.core.view.ViewCompat.getStateDescription(sehur) != null)
            sehur.performClick()
            check(!sehur.isSelected && iftar.isSelected && picked == Triple(true, 1, false))
            val ten = table.findViewWithTag<View>("fasting-iftar-10")
            ten.performClick()
            check(ten.isSelected && picked == Triple(false, 2, true))
            val denied = fastingReminderTable(context, appearance, paused = false) { _, _, _ -> false }
                .findViewWithTag<View>("fasting-iftar-10")
            denied.performClick()
            check(!denied.isSelected) { "Denied permission must leave the bell off" }
            val density = context.resources.displayMetrics.density
            table.measure(View.MeasureSpec.makeMeasureSpec((320 * density).toInt(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            table.layout(0, 0, table.measuredWidth, table.measuredHeight)
            for (index in listOf(2, 4)) {
                val row = table.getChildAt(index) as LinearLayout
                for (cell in 1..3) check(row.getChildAt(cell).width >= (48 * density).toInt())
            }
        }
    }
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

internal fun checkOccasionOwnership(context: Context) {
    val host = AppWidgetHost(context, 98272)
    val manager = AppWidgetManager.getInstance(context)
    val data = HomeWidgetPlugin.getData(context)
    val preferences = context.getSharedPreferences(SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE)
    val ids = mutableListOf<Int>()
    val calendarBefore = preferences.getString("flutter.prayerReminders", null)
    val before = preferences.getString("flutter.occasionWidgetReminders", null)
    fun keys(raw: String?): Set<String> {
        val values = raw?.let { JSONObject(it).getJSONArray("enabled") } ?: return emptySet()
        return (0 until values.length()).map { values.getString(it) }.toSet()
    }
    fun selection() = keys(preferences.getString("flutter.occasionWidgetReminders", null))
    val shared = "calendar.qadr.21.onDate"
    val unique = "calendar.qadr.23.onDate"
    try {
        for (index in 0..1) {
            val id = host.allocateAppWidgetId()
            ids.add(id)
            check(manager.bindAppWidgetIdIfAllowed(id, PrayerWidgetGallery.provider(context, PrayerWidgetLayout.OCCASION)))
            val editor = data.edit()
            PrayerCountdown.writeAppearance(editor, id, PrayerCountdown.appearance(data, id).copy(
                occasionReminders = if (index == 0) setOf(shared, unique) else setOf(shared)))
            editor.commit()
        }
        syncOccasionReminders(context)
        check(selection() == keys(before) + setOf(shared, unique))
        host.deleteAppWidgetId(ids[0])
        val cleanup = data.edit()
        PrayerCountdown.removeAppearance(cleanup, ids[0])
        cleanup.commit()
        syncOccasionReminders(context)
        check(selection() == keys(before) + shared) { "The second widget must keep its shared reminder" }
        host.deleteAppWidgetId(ids[1])
        val last = data.edit()
        PrayerCountdown.removeAppearance(last, ids[1])
        last.commit()
        syncOccasionReminders(context)
        check(selection() == keys(before))
        check(preferences.getString("flutter.prayerReminders", null) == calendarBefore)
    } finally {
        host.deleteHost()
        val cleanup = data.edit()
        for (id in ids) PrayerCountdown.removeAppearance(cleanup, id)
        cleanup.commit()
        syncOccasionReminders(context)
    }
}
