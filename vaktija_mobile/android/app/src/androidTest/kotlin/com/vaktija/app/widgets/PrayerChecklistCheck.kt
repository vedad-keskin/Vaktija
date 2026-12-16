package com.vaktija.app.widgets

import android.content.Context
import android.app.Instrumentation
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.SharedPreferences
import android.content.res.Configuration
import android.os.SystemClock
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.ImageView
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.LocalDate
import kotlin.math.roundToInt

internal fun checkPrayerChecklist(target: Context) {
    val data = target.getSharedPreferences("prayer_checklist_check", Context.MODE_PRIVATE)
    val dawn = Instant.parse("2026-12-15T05:00:00Z").toEpochMilli()
    val date = LocalDate.parse("2026-12-15")
    val key = "0.iz.bs"
    fun configure(language: String = "bs") {
        data.edit().putString("vaktija.widgets.configuration", JSONObject(mapOf(
            "version" to 1, "key" to "0.iz.$language", "timezone" to "Europe/Sarajevo", "method" to "iz",
            "city" to 0, "cityName" to "Sarajevo", "language" to language,
        )).toString()).commit()
    }
    fun saveDay(offset: Long, language: String = "bs") {
        val day = date.plusDays(offset).toString()
        val rows = JSONArray((PrayerChecklist.kinds + "sunrise").map { kind -> mapOf(
            "kind" to kind, "name" to kind, "time" to "06:00", "nextDay" to false,
            "at" to Instant.ofEpochMilli(dawn + offset * 86_400_000).toString().replace("Z", ".000Z"),
        ) })
        data.edit().putString("vaktija.widgets.day.0.iz.$language.$day", JSONObject(mapOf(
            "version" to 2, "configuration" to "0.iz.$language", "day" to day, "weekday" to "Utorak",
            "date" to day, "shortDate" to day, "calendarRows" to rows, "calendarComplete" to true,
        )).toString()).commit()
    }
    data.edit().clear().commit()
    try {
        configure()
        for (offset in -2L..2L) saveDay(offset)
        check(PrayerChecklist.activeDay(data, dawn - 1)?.date == "2026-12-14")
        check(PrayerChecklist.activeDay(data, dawn)?.date == "2026-12-15")
        check(PrayerChecklist.activeDay(data, dawn + 86_400_000)?.date == "2026-12-16")
        check(PrayerChecklist.toggle(data, "isha", "2026-12-14", dawn - 7 * 3_600_000)) // Before midnight.
        check(PrayerChecklist.mask(data, "2026-12-14") == 16)
        check(PrayerChecklist.activeDay(data, dawn - 4 * 3_600_000)?.date == "2026-12-14") // After midnight.
        check(PrayerChecklist.mask(data, PrayerChecklist.activeDay(data, dawn - 1)!!.date) == 16)
        check(PrayerChecklist.mask(data, PrayerChecklist.activeDay(data, dawn)!!.date) == 0)
        check(!PrayerChecklist.toggle(data, "isha", "2026-12-14", dawn)) // Stale tap cannot mark the new day.
        check(!PrayerChecklist.toggle(data, "sunrise", "2026-12-15", dawn))
        check(!PrayerChecklist.toggle(data, "fajr", "bad-date", dawn))
        check(PrayerChecklist.toggle(data, "fajr", "2026-12-15", dawn))
        check(PrayerChecklist.toggle(data, "fajr", "2026-12-15", dawn)) // Undo.
        check(PrayerChecklist.mask(data, "2026-12-15") == 0)
        check(PrayerChecklist.toggle(data, "fajr", "2026-12-15", dawn))
        check(PrayerChecklist.toggle(data, "dhuhr", "2026-12-15", dawn))
        check(PrayerChecklist.mask(target.getSharedPreferences("prayer_checklist_check", Context.MODE_PRIVATE), "2026-12-15") == 3)
        check(PrayerChecklist.nextUpdate(data, dawn) == dawn + 86_400_000)
        check(PrayerChecklist.activeDay(data, dawn + 86_400_001)?.date == "2026-12-16")
        check(PrayerChecklist.mask(data, "2026-12-15") == 3) // Delayed updates never clear records.
        check(PrayerChecklist.mask(data, "2026-12-14") == 16)
        for (offset in -1L..1L) saveDay(offset, "en")
        configure("en")
        check(PrayerChecklist.mask(data, PrayerChecklist.activeDay(data, dawn)!!.date) == 3)
        configure()
        val failedWrites = object : SharedPreferences by data {
            override fun edit(): SharedPreferences.Editor {
                val editor = data.edit()
                return object : SharedPreferences.Editor by editor {
                    override fun putInt(key: String?, value: Int): SharedPreferences.Editor {
                        editor.putInt(key, value)
                        return this
                    }
                    override fun commit(): Boolean { editor.commit(); return false }
                }
            }
        }
        check(!PrayerChecklist.toggle(failedWrites, "asr", "2026-12-15", dawn))
        check(PrayerChecklist.mask(data, "2026-12-15") == 3)
        data.edit().putString("vaktija.widgets.countdown.color.901", "GREEN").commit()
        val legacyColor = PrayerCountdown.appearance(data, 901)
        check(legacyColor.checkmarkColor == CountdownRingColor.GREEN)
        val colorEditor = data.edit()
        val distinctColors = legacyColor.copy(checkmarkColor = CountdownRingColor.RED)
        PrayerCountdown.writeAppearance(colorEditor, 901, distinctColors)
        colorEditor.commit()
        check(PrayerCountdown.appearance(data, 901) == distinctColors)
        check(PrayerCountdown.appearance(data, 901).color == CountdownRingColor.GREEN)
        val removeColors = data.edit()
        PrayerCountdown.removeAppearance(removeColors, 901)
        removeColors.commit()
        check(PrayerCountdown.appearance(data, 901).checkmarkColor == CountdownRingColor.SYSTEM)

        val output = File(target.getExternalFilesDir(null), "checklist-check").apply { mkdirs() }
        for (language in listOf("bs", "en")) {
            configure(language)
            val expected = if (language == "bs") listOf("Sabah", "Podne", "Ikindija", "Akšam", "Jacija")
                else listOf("Fajr", "Dhuhr", "Asr", "Maghrib", "Isha")
            val context = target.createConfigurationContext(Configuration(target.resources.configuration).apply {
                fontScale = 1f
            })
            val appearance = PrayerCountdown.appearance(data, -1).copy(theme = if (language == "bs") CountdownTheme.DARK else CountdownTheme.LIGHT)
            val colorProbe = PrayerChecklist.prepare(context, data, dawn).views(SizeF(360f, 280f), 1f,
                appearance.copy(color = CountdownRingColor.GREEN, checkmarkColor = CountdownRingColor.RED), null)
                .apply(context, FrameLayout(context))
            val firstPrayer = colorProbe.findViewById<ViewGroup>(R.id.checklist_prayers).getChildAt(0)
                .findViewById<ViewGroup>(R.id.checklist_column_content)
            val markBitmap = ((firstPrayer.getChildAt(2) as ImageView).drawable as BitmapDrawable).bitmap
            check(markBitmap.getPixel(markBitmap.width / 2, markBitmap.height / 4) == CountdownRingColor.RED.resolve(context))
            val ringBitmap = (colorProbe.findViewById<ImageView>(R.id.checklist_ring).drawable as BitmapDrawable).bitmap
            val radius = ringBitmap.width * (1 - RingThickness.SLIM.ratio) / 2f
            check(ringBitmap.getPixel((ringBitmap.width / 2f + radius * .5f).roundToInt(),
                (ringBitmap.height / 2f - radius * .866f).roundToInt()) == CountdownRingColor.GREEN.resolve(context))
            check(Color.alpha(ringBitmap.getPixel(ringBitmap.width / 2, (ringBitmap.height * .2f).roundToInt())) == 0) {
                "The checklist ring must leave a larger opening with its slim stroke"
            }
            for ((mode, size) in listOf(
                PrayerChecklist.Mode.STANDARD to SizeF(360f, 190f),
                PrayerChecklist.Mode.COMPACT to SizeF(360f, 82f),
                PrayerChecklist.Mode.EXPANDED to SizeF(360f, 280f),
            )) {
                val renderer = PrayerChecklist.prepare(context, data, dawn)
                val view = renderer.views(size, 1f, appearance, null).apply(context, FrameLayout(context))
                val density = context.resources.displayMetrics.density
                val width = (size.width * density).roundToInt()
                val height = (size.height * density).roundToInt()
                view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                view.layout(0, 0, width, height)
                check(view.findViewById<View>(R.id.widget_state).visibility == View.GONE) { "$language $mode shows an error" }
                val body = view.findViewById<ViewGroup>(R.id.checklist_prayers)
                check(body.childCount == 5)
                for (i in 0..4) {
                    val column = body.getChildAt(i)
                    val checkbox = column.findViewById<CheckBox>(R.id.checklist_toggle)
                    check(checkbox.contentDescription == expected[i])
                    check(checkbox.isChecked == (i < 2))
                    check(column.width / density >= 48f && column.height / density >= 48f)
                    val content = column.findViewById<ViewGroup>(R.id.checklist_column_content)
                    check(content.childCount == if (mode == PrayerChecklist.Mode.COMPACT) 2 else 3) { "$mode pictures missing" }
                    check(content.height <= column.height) { "$mode clips prayer content" }
                }
                val header = view.findViewById<View>(R.id.checklist_header)
                check((header.visibility == View.VISIBLE) == (mode != PrayerChecklist.Mode.COMPACT))
                val divider = view.findViewById<View>(R.id.widget_header_divider)
                check((divider.visibility == View.VISIBLE) == (mode != PrayerChecklist.Mode.COMPACT))
                val ring = view.findViewById<View>(R.id.checklist_ring_container)
                check((ring.visibility == View.VISIBLE) == (mode == PrayerChecklist.Mode.EXPANDED))
                if (mode == PrayerChecklist.Mode.STANDARD) {
                    val headerGroup = header as ViewGroup
                    check(headerGroup.indexOfChild(view.findViewById(R.id.widget_settings)) in 0 until
                        headerGroup.indexOfChild(view.findViewById(R.id.checklist_total)))
                    check(divider.left == body.left && divider.width == body.width && divider.bottom <= body.top)
                    for (i in 0..4) {
                        val content = body.getChildAt(i).findViewById<ViewGroup>(R.id.checklist_column_content)
                        val art = content.getChildAt(0) as ImageView
                        check((art.drawable as BitmapDrawable).bitmap.width / density > 44f)
                        check(art.alpha == if (i < 2) 1f else .45f)
                        check(content.getChildAt(1).alpha == 1f && content.getChildAt(2).alpha == 1f)
                    }
                    val totalBitmap = (view.findViewById<ImageView>(R.id.checklist_total).drawable as BitmapDrawable).bitmap
                    val split = (PrayerWidgetRenderer.measure(context, "2", 28f) * density).roundToInt()
                    fun inkHeight(left: Int, right: Int): Int {
                        val rows = (0 until totalBitmap.height).filter { y ->
                            (left until right).any { x -> Color.alpha(totalBitmap.getPixel(x, y)) > 128 }
                        }
                        return rows.last() - rows.first() + 1
                    }
                    check(inkHeight(0, split) > inkHeight(split, totalBitmap.width) * 1.5f) {
                        "The completed number must be visibly larger than /5"
                    }
                }
                if (mode == PrayerChecklist.Mode.EXPANDED) {
                    check(ring.width / density >= 88f)
                    val dateView = view.findViewById<View>(R.id.checklist_expanded_date)
                    check(dateView.visibility == View.VISIBLE)
                    check(view.findViewById<View>(R.id.widget_weekday).visibility == View.VISIBLE)
                    check(view.findViewById<View>(R.id.widget_date).visibility == View.GONE)
                    val cityView = view.findViewById<View>(R.id.widget_city)
                    val weekdayView = view.findViewById<View>(R.id.widget_weekday)
                    val placeRow = (dateView.parent as ViewGroup).getChildAt(0)
                    check(dateView.top - placeRow.bottom == weekdayView.top - cityView.bottom)
                    check(ring.right == header.width && view.findViewById<View>(R.id.widget_settings).right <= ring.left)
                    val settingsButton = view.findViewById<View>(R.id.widget_settings)
                    check(settingsButton.top == 0 && settingsButton.top <= ring.top)
                    val dayImage = view.findViewById<ImageView>(R.id.checklist_calendar_day)
                    val monthImage = view.findViewById<ImageView>(R.id.widget_calendar_month)
                    val yearImage = view.findViewById<ImageView>(R.id.widget_calendar_year)
                    check(dayImage.drawable != null && monthImage.drawable != null && yearImage.drawable != null)
                    check(dayImage.height > monthImage.height * 1.5f && yearImage.top >= monthImage.bottom)
                    check(header.paddingBottom == (11f * density).roundToInt())
                    check(divider.bottom <= body.top && divider.width == body.width)
                    val total = view.findViewById<ImageView>(R.id.checklist_ring_total)
                    val innerDiameter = ring.width * (1f - 2f * RingThickness.SLIM.ratio)
                    check(Math.hypot(total.width.toDouble(), total.height.toDouble()) <= innerDiameter)
                    check(view.findViewById<View>(R.id.checklist_header).height / density >= 88f)
                }
                Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { bitmap ->
                    view.draw(Canvas(bitmap))
                    File(output, "${mode.name.lowercase()}-$language.png").outputStream().use {
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                    }
                    bitmap.recycle()
                }
            }
            val transparent = PrayerChecklist.prepare(context, data, dawn).views(SizeF(360f, 190f), 1f, appearance.copy(opacity = 0), null)
                .apply(context, FrameLayout(context))
            check(transparent.findViewById<View>(R.id.widget_background).alpha == 0f)
            check(transparent.findViewById<View>(R.id.checklist_content).alpha == 1f)
            val tight = PrayerChecklist.prepare(context, data, dawn).views(SizeF(290f, 150f), 1f, appearance, null)
                .apply(context, FrameLayout(context))
            check(PrayerChecklist.fit(context, SizeF(290f, 150f), 1f, appearance,
                "Bosanska Gradiška – centar", "15. decembar 2026.", "15.12.2026.", expected)?.logo == false)
            check(tight.findViewById<ViewGroup>(R.id.checklist_prayers).getChildAt(0)
                .findViewById<ViewGroup>(R.id.checklist_column_content).childCount == 2)
            val minimum = PrayerChecklist.prepare(context, data, dawn).views(SizeF(266f, 64f), 1f, appearance, null)
                .apply(context, FrameLayout(context))
            val density = context.resources.displayMetrics.density
            minimum.measure(View.MeasureSpec.makeMeasureSpec((266 * density).roundToInt(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec((64 * density).roundToInt(), View.MeasureSpec.EXACTLY))
            minimum.layout(0, 0, minimum.measuredWidth, minimum.measuredHeight)
            check(minimum.findViewById<View>(R.id.widget_state).visibility == View.GONE)
            val minimumColumns = minimum.findViewById<ViewGroup>(R.id.checklist_prayers)
            for (index in 0..4) {
                val column = minimumColumns.getChildAt(index)
                check(column.width / density >= 48f && column.height / density >= 48f)
                check(column.findViewById<View>(R.id.checklist_column_content).height <= column.height)
            }
            check(PrayerChecklist.fit(context, SizeF(360f, 140f), 1f, appearance,
                "Sarajevo", "15. decembar 2026.", "15.12.2026.", expected)?.mode == PrayerChecklist.Mode.STANDARD)
        }
        configure()
        for (dpi in listOf(320, 420, 560)) {
            val context = target.createConfigurationContext(Configuration(target.resources.configuration).apply {
                densityDpi = dpi
                fontScale = 1f
            })
            for ((size, scale) in listOf(SizeF(320f, 190f) to 1f, SizeF(375f, 218.33333f) to .8333333f,
                SizeF(420f, 220f) to 1f, SizeF(320f, 280f) to 1f,
                SizeF(375f, 336f) to .8333333f, SizeF(420f, 320f) to 1f)) {
                val appearance = PrayerCountdown.appearance(data, -1).copy(theme = CountdownTheme.DARK)
                val view = PrayerChecklist.prepare(context, data, dawn).views(size, scale, appearance, null)
                    .apply(context, FrameLayout(context))
                val density = context.resources.displayMetrics.density
                val width = (size.width * density).roundToInt()
                val height = (size.height * density).roundToInt()
                view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
                view.layout(0, 0, width, height)
                check(view.findViewById<View>(R.id.widget_state).visibility == View.GONE)
                val divider = view.findViewById<View>(R.id.widget_header_divider)
                check(divider.visibility == View.VISIBLE)
                val gear = view.findViewById<View>(R.id.widget_settings_gear)
                check(gear.width == (26f * density / scale).roundToInt() && gear.height == gear.width)
                check(gear.paddingLeft == (5f * density / scale).roundToInt())
                check(view.findViewById<View>(R.id.widget_settings).width == (48f * density / scale).roundToInt())
                val columns = view.findViewById<ViewGroup>(R.id.checklist_prayers)
                val expanded = view.findViewById<View>(R.id.checklist_ring_container).visibility == View.VISIBLE
                check(expanded == (size.height >= 280f))
                if (expanded) {
                    val header = view.findViewById<ViewGroup>(R.id.checklist_header)
                    for (childId in listOf(R.id.checklist_ring_container, R.id.widget_city,
                        R.id.widget_weekday, R.id.widget_settings, R.id.checklist_expanded_date)) {
                        val child = view.findViewById<View>(childId)
                        val bounds = android.graphics.Rect(0, 0, child.width, child.height)
                        header.offsetDescendantRectToMyCoords(child, bounds)
                        check(bounds.left >= 0 && bounds.right <= header.width && bounds.bottom <= header.height) {
                            "$dpi $size clips expanded header $childId"
                        }
                    }
                }
                for (i in 0..4) {
                    val column = columns.getChildAt(i)
                    val content = column.findViewById<ViewGroup>(R.id.checklist_column_content)
                    check(content.childCount == 3)
                    check(content.height <= column.height) { "$dpi $size clips a prayer column" }
                    check(column.width * scale / density >= 48f && column.height * scale / density >= 48f)
                    val art = content.getChildAt(0) as ImageView
                    val bitmap = (art.drawable as BitmapDrawable).bitmap
                    check(bitmap.width < column.width && bitmap.width / density <= if (expanded) 80.5f else 64.5f)
                    if (expanded) {
                        check(bitmap.width / density >= 44f)
                        check(((content.getChildAt(2) as ImageView).drawable as BitmapDrawable).bitmap.width / density > 28f)
                    }
                    check(art.alpha == if (i < 2) 1f else .45f)
                }
                Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { bitmap ->
                    view.draw(Canvas(bitmap))
                    File(output, "polish-$dpi-${size.width.toInt()}.png").outputStream().use {
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                    }
                    bitmap.recycle()
                }
            }
        }
        for (fontScale in listOf(1.6f, 2f)) {
            val context = target.createConfigurationContext(Configuration(target.resources.configuration).apply {
                this.fontScale = fontScale
            })
            for (height in listOf(210f, 260f)) {
                val size = SizeF(360f, height)
                val view = PrayerChecklist.prepare(context, data, dawn).views(size, 1f,
                    PrayerCountdown.appearance(data, -1), null).apply(context, FrameLayout(context))
                val density = context.resources.displayMetrics.density
                val widthPx = (size.width * density).roundToInt()
                val heightPx = (size.height * density).roundToInt()
                view.measure(View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY))
                view.layout(0, 0, widthPx, heightPx)
                if (view.findViewById<View>(R.id.widget_state).visibility == View.VISIBLE) {
                    check(view.findViewById<android.widget.TextView>(R.id.widget_state_title).text.toString() ==
                        PrayerWidgetRenderer.countdownContext(context, data).getString(R.string.widget_state_resize))
                    continue
                }
                val columns = view.findViewById<ViewGroup>(R.id.checklist_prayers)
                for (i in 0..4) {
                    val column = columns.getChildAt(i)
                    check(column.findViewById<View>(R.id.checklist_column_content).height <= column.height) {
                        "Text scale $fontScale at height $height clips a prayer column"
                    }
                }
            }
        }
        val large = target.createConfigurationContext(Configuration(target.resources.configuration).apply { fontScale = 2f })
        val fit = PrayerChecklist.fit(large, SizeF(360f, 280f), 1f, PrayerCountdown.appearance(data, -1),
            "Sarajevo", "15. decembar 2026.", "15.12.2026.", listOf("Sabah", "Podne", "Ikindija", "Akšam", "Jacija"))
        check(fit == null || fit.mode != PrayerChecklist.Mode.EXPANDED)
        check(PrayerChecklist.fit(target, SizeF(240f, 190f), 1f, PrayerCountdown.appearance(data, -1),
            "Sarajevo", "15.12.2026.", "15.12.", listOf("Sabah", "Podne", "Ikindija", "Akšam", "Jacija")) == null)
        configure()
        data.edit().remove("vaktija.widgets.day.$key.2026-12-16").commit()
        check(PrayerChecklist.activeDay(data, dawn) == null)
        check(!PrayerChecklist.toggle(data, "asr", "2026-12-15", dawn))
        check(PrayerChecklist.mask(data, "2026-12-15") == 3)
    } finally {
        data.edit().clear().commit()
    }
}

// Run the existing instrumentation with -e ownership true after granting appwidget bind access.
internal fun checkChecklistInteraction(instrumentation: Instrumentation) {
    val context = instrumentation.targetContext
    val data = HomeWidgetPlugin.getData(context)
    val day = checkNotNull(PrayerChecklist.activeDay(data)) { "Open Vaktija to prepare the current timetable before the tap check" }
    val key = "vaktija.widgets.checklist.${day.date}"
    val existed = data.contains(key)
    val original = PrayerChecklist.mask(data, day.date)
    val host = AppWidgetHost(context, 98273)
    val manager = AppWidgetManager.getInstance(context)
    val ids = mutableListOf<Int>()
    try {
        repeat(2) {
            val id = host.allocateAppWidgetId()
            ids.add(id)
            check(manager.bindAppWidgetIdIfAllowed(id, PrayerWidgetGallery.provider(context, PrayerWidgetLayout.CHECKLIST)))
        }
        fun click(id: Int) = instrumentation.runOnMainSync {
            val view = PrayerChecklist.prepare(context, data).views(SizeF(360f, 190f), 1f,
                PrayerCountdown.appearance(data, id), id).apply(context, FrameLayout(context))
            val column = view.findViewById<ViewGroup>(R.id.checklist_prayers).getChildAt(0)
            check(column.findViewById<CheckBox>(R.id.checklist_toggle).performClick())
        }
        fun awaitMask(expected: Int) {
            val deadline = SystemClock.uptimeMillis() + 3_000
            while (PrayerChecklist.mask(data, day.date) != expected && SystemClock.uptimeMillis() < deadline) SystemClock.sleep(20)
            check(PrayerChecklist.mask(data, day.date) == expected) { "The private native tap action did not persist its check" }
        }
        click(ids[0])
        awaitMask(original xor 1)
        instrumentation.runOnMainSync {
            for (id in ids) {
                val view = PrayerChecklist.prepare(context, data).views(SizeF(360f, 190f), 1f,
                    PrayerCountdown.appearance(data, id), id).apply(context, FrameLayout(context))
                check(view.findViewById<ViewGroup>(R.id.checklist_prayers).getChildAt(0)
                    .findViewById<CheckBox>(R.id.checklist_toggle).isChecked == (original and 1 == 0))
            }
        }
        click(ids[1])
        awaitMask(original)
        check(PrayerChecklist.activeDay(data)?.date == day.date)
    } finally {
        host.deleteHost()
        val cleanup = data.edit()
        for (id in ids) PrayerCountdown.removeAppearance(cleanup, id)
        if (existed) cleanup.putInt(key, original) else cleanup.remove(key)
        cleanup.commit()
        PrayerWidgetRenderer.refreshInstalled(context)
    }
}
