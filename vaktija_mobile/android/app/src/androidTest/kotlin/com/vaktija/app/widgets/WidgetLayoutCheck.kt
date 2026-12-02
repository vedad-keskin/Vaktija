package com.vaktija.app.widgets

import android.content.Context
import android.content.res.Configuration
import android.graphics.drawable.BitmapDrawable
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import com.vaktija.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

internal object WidgetLayoutCheck {
    fun run(targetContext: Context) {
        val preferences = targetContext.getSharedPreferences("widget_layout_check", Context.MODE_PRIVATE)
        preferences.edit().clear().commit()
        try {
            val day = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
                timeZone = TimeZone.getTimeZone("Europe/Sarajevo")
            }.format(Date())
            val key = "77.iz.bs"
            val kinds = listOf("lastthird", "fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha", "midnight")
            val names = listOf("Zadnja trećina", "Zora (sabah)", "Izlazak sunca", "Podne", "Ikindija", "Akšam", "Jacija", "Polovina noći")
            val rows = JSONArray()
            for ((index, kind) in kinds.withIndex()) {
                rows.put(JSONObject().put("kind", kind).put("name", names[index]).put("time", "12:34")
                    .put("nextDay", false).put("eventDate", day).put("at", "${day}T23:59:00.000Z"))
            }
            val config = JSONObject().put("version", 1).put("city", 77).put("cityName", "Sarajevo")
                .put("method", "iz").put("language", "bs").put("timezone", "Europe/Sarajevo").put("key", key)
            val data = JSONObject().put("version", 1).put("configuration", key).put("day", day)
                .put("weekday", "Petak").put("date", day).put("shortDate", day)
                .put("calendarRows", rows).put("calendarComplete", true)
            preferences.edit().putString("vaktija.widgets.configuration", config.toString())
                .putString("vaktija.widgets.day.$key.$day", data.toString()).commit()
            val original = PrayerCountdown.appearance(preferences, 1)
            val modified = original.copy(ringThickness = RingThickness.BOLD)
            val editor = preferences.edit()
            PrayerCountdown.writeAppearance(editor, 1, modified)
            editor.commit()
            check(PrayerCountdown.appearance(preferences, 1) == modified)
            check(PrayerCountdown.appearance(preferences, 2) == original)
            val cleanup = preferences.edit()
            PrayerCountdown.removeAppearance(cleanup, 1)
            cleanup.commit()
            check(preferences.all.keys.none { it.endsWith(".1") })

            var cases = 0
            for (fontScale in listOf(1f, 1.5f)) {
                val context = targetContext.createConfigurationContext(Configuration(targetContext.resources.configuration).apply {
                    this.fontScale = fontScale
                })
                val density = context.resources.displayMetrics.density
                for (pictures in listOf(false, true)) for (night in listOf(false, true))
                    for (width in listOf(180f, 480f, 640f)) {
                        val appearance = original.copy(showPrayerIcon = pictures, includeNightTimes = night)
                        val size = SizeF(width, 460f)
                        val views = PrayerWidgetRenderer.timetablePreview(context, preferences, -1, size, 1f, true, appearance)
                            .apply(context, FrameLayout(context))
                        val w = (width * density).roundToInt()
                        val h = (size.height * density).roundToInt()
                        views.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
                        views.layout(0, 0, w, h)
                        val tiles = collect(views, R.id.widget_prayer_row)
                        check(tiles.size == if (night) 8 else 6) { "Missing tiles: width=$width font=$fontScale $appearance" }
                        val gridRows = collect(views, R.id.widget_grid_left)
                        check(gridRows.size == tiles.size / 2) { "Grid must use two columns" }
                        for (tile in tiles) {
                            val name = tile.findViewById<View>(R.id.widget_prayer_name)
                            val time = tile.findViewById<View>(R.id.widget_prayer_time)
                            check(name.left == time.left) { "Grid text must be left aligned" }
                        }
                        cases++
                    }
            }
            val context = targetContext
            val now = System.currentTimeMillis()
            val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            val dhuhrAt = now + 2 * 3_600_000L
            val countdownRows = listOf(
                "fajr" to now - 3_600_000L,
                "sunrise" to now + 1_800_000L,
                "dhuhr" to dhuhrAt,
                "asr" to now + 3 * 3_600_000L,
                "maghrib" to now + 4 * 3_600_000L,
                "isha" to now + 5 * 3_600_000L,
            ).map { (kind, at) -> WidgetPrayer(kind, kind, "12:34", false, day, stamp.format(Date(at))) }
            val render = PrayerCountdown.prepare(context, WidgetSettings(key, "Sarajevo", true, true), now,
                null, countdownRows, null, null, { R.drawable.widget_fajr })
            check(render.nextPrayer == dhuhrAt) { "Countdown must skip sunrise" }
            val pin = PrayerWidgetGallery.preview(context, PrayerWidgetLayout.COUNTDOWN, original, pin = true)
            for (height in listOf(50, 97, 150)) {
                val image = pin.apply(context, FrameLayout(context)) as ImageView
                image.measure(View.MeasureSpec.makeMeasureSpec(275, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                image.layout(0, 0, 275, height)
                val bounds = android.graphics.RectF(image.drawable.bounds)
                image.imageMatrix.mapRect(bounds)
                val bitmap = (image.drawable as BitmapDrawable).bitmap
                check(kotlin.math.abs(bounds.width() / bounds.height() - bitmap.width.toFloat() / bitmap.height) < .001f) {
                    "Pin preview must preserve proportions at host height $height"
                }
                check(bounds.left >= -.01f && bounds.top >= -.01f && bounds.right <= 275.01f && bounds.bottom <= height + .01f) {
                    "Pin preview must fit inside host bounds: $bounds"
                }
            }
            val counts = RingThickness.entries.map { thickness ->
                val view = render.views(SizeF(240f, 72f), 1f, original.copy(ringThickness = thickness), null)
                    .apply(context, FrameLayout(context))
                val bitmap = (view.findViewById<ImageView>(R.id.widget_countdown_progress).drawable as BitmapDrawable).bitmap
                (0 until bitmap.width).sumOf { x -> (0 until bitmap.height).count { y -> bitmap.getPixel(x, y) ushr 24 != 0 } }
            }
            check(counts.zipWithNext().all { (a, b) -> a < b }) { "Ring cache reused wrong thickness: $counts" }
            check(cases == 24)
            val stripAppearance = original.copy(showPrayerIcon = true, includeNightTimes = true)
            fun place(size: SizeF, appearance: CountdownAppearance = stripAppearance): View {
                val root = PrayerWidgetRenderer.timetablePreview(context, preferences, -1, size, 1f, true, appearance)
                    .apply(context, FrameLayout(context))
                val density = context.resources.displayMetrics.density
                val w = (size.width * density).roundToInt()
                val h = (size.height * density).roundToInt()
                root.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
                root.layout(0, 0, w, h)
                return root
            }
            fun sharesHeight(root: View, slots: Int) {
                val headerH = root.findViewById<View>(R.id.widget_list_header).height
                val rowsH = root.findViewById<View>(R.id.widget_rows).height
                check(kotlin.math.abs(headerH * slots - rowsH) <= slots * 2) {
                    "Header and each row share height: header=$headerH rows=$rowsH"
                }
            }
            val strip = place(SizeF(360f, 100f))
            val stripTiles = collect(strip, R.id.widget_prayer_row)
            check(stripTiles.size == 6) { "4×1 grid must keep the six daily prayers" }
            check(collect(strip, R.id.widget_grid_left).size == 3) { "4×1 grid must stay three rows" }
            for (tile in stripTiles) {
                val name = tile.findViewById<View>(R.id.widget_prayer_name)
                val time = tile.findViewById<View>(R.id.widget_prayer_time)
                check(name.width > 0 && time.width > 0 && time.left >= name.right - 1 && name.top < time.bottom && time.top < name.bottom) {
                    "4×1 prayer must be name and time on one line"
                }
                check(tile.findViewById<View>(R.id.widget_prayer_icon) == null) { "4×1 grid hides prayer pictures" }
            }
            val city = strip.findViewById<ImageView>(R.id.widget_city)
            val dateView = strip.findViewById<ImageView>(R.id.widget_date)
            check(city.visibility == View.VISIBLE && city.drawable != null) { "4×1 header must show the city" }
            check(dateView.visibility == View.VISIBLE && dateView.drawable != null) { "4×1 header must show the date" }
            check(strip.findViewById<View>(R.id.widget_weekday).visibility != View.VISIBLE) { "4×1 header is one line" }
            sharesHeight(strip, 3)
            // Taller than the strip, still too short to stack under the calendar header.
            val short = place(SizeF(360f, 130f), original.copy(showPrayerIcon = false, includeNightTimes = false))
            val shortTiles = collect(short, R.id.widget_prayer_row)
            check(shortTiles.size == 6) { "Short grid must keep the six daily prayers" }
            check(collect(short, R.id.widget_grid_left).size == 3) { "Short grid must stay three rows" }
            for (tile in shortTiles) {
                val name = tile.findViewById<View>(R.id.widget_prayer_name)
                val time = tile.findViewById<View>(R.id.widget_prayer_time)
                check(name.width > 0 && time.width > 0 && time.left >= name.right - 1 && name.top < time.bottom && time.top < name.bottom) {
                    "Short grid prayers stay on one line"
                }
            }
            check(short.findViewById<View>(R.id.widget_weekday).visibility != View.VISIBLE) { "Short grid header is one line" }
            check(short.findViewById<View>(R.id.widget_settings).visibility != View.VISIBLE) { "Short grid does not grow a calendar header" }
            val shortHeader = short.findViewById<View>(R.id.widget_list_header).height
            val shortRows = short.findViewById<View>(R.id.widget_rows).height
            check(shortHeader * 3 <= shortRows + 6) { "Short header stays within a row: header=$shortHeader rows=$shortRows" }
            val daily = original.copy(showPrayerIcon = false, includeNightTimes = false)
            val capped = place(SizeF(360f, 320f), daily)
            val taller = place(SizeF(360f, 460f), daily)
            val cappedHeader = capped.findViewById<View>(R.id.widget_list_header).height
            val tallerHeader = taller.findViewById<View>(R.id.widget_list_header).height
            check(cappedHeader == tallerHeader) { "Header stops at its own height: $cappedHeader vs $tallerHeader" }
            check(taller.findViewById<View>(R.id.widget_rows).height > capped.findViewById<View>(R.id.widget_rows).height) {
                "Extra height goes to the rows"
            }
            val cramped = place(SizeF(360f, 48f))
            check(cramped.findViewById<View>(R.id.widget_state).visibility == View.VISIBLE) { "Shorter than the strip shows resize" }
            check(collect(cramped, R.id.widget_prayer_row).isEmpty()) { "Shorter than the strip must not clip prayers" }
        } finally {
            preferences.edit().clear().commit()
        }
    }

    private fun collect(root: View, id: Int): List<View> {
        val result = mutableListOf<View>()
        if (root.id == id) result.add(root)
        if (root is ViewGroup) for (index in 0 until root.childCount) result.addAll(collect(root.getChildAt(index), id))
        return result
    }
}
