package com.vaktija.app.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.AbsoluteSizeSpan
import android.util.Log
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import androidx.core.util.TypedValueCompat
import com.vaktija.app.MainActivity
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetFonts
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.math.max
import kotlin.math.ceil
import kotlin.math.roundToInt

internal object PrayerChecklist {
    val kinds = listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
    private val labels = listOf(R.string.widget_countdown_fajr, R.string.widget_countdown_dhuhr,
        R.string.widget_countdown_asr, R.string.widget_countdown_maghrib, R.string.widget_countdown_isha)
    private val pictures = listOf(R.drawable.widget_fajr, R.drawable.widget_dhuhr, R.drawable.widget_asr,
        R.drawable.widget_maghrib, R.drawable.widget_isha)
    private const val prefix = "vaktija.widgets.checklist."
    const val action = "app.vaktija.CHECK_PRAYER"
    data class Day(val date: String, val start: Long, val end: Long)
    enum class Mode { COMPACT, STANDARD, EXPANDED }
    data class Fit(val mode: Mode, val pictureWidth: Float, val logo: Boolean, val nameLines: Int,
        val textWidth: Float, val date: String, val ringSize: Float = 0f,
        val nameSize: Float = 12f, val checkSize: Float = 28f)

    fun activeDay(data: SharedPreferences, now: Long = System.currentTimeMillis()): Day? {
        val settings = PrayerWidgetRenderer.readSettings(data)?.takeIf { it.ready } ?: return null
        val parser = PrayerCountdown.timestampParser()
        fun dawn(offset: Int): Long? = PrayerWidgetRenderer.readDay(data, settings,
            PrayerWidgetRenderer.dayKey(offset, now))?.rows?.firstOrNull { it.kind == "fajr" }
            ?.let { PrayerCountdown.parseTime(it.timestamp, parser) }
        val today = dawn(0) ?: return null
        val offset = if (now < today) -1 else 0
        val start = if (offset == 0) today else dawn(-1) ?: return null
        val end = if (offset == -1) today else dawn(1) ?: return null
        return Day(PrayerWidgetRenderer.dayKey(offset, now), start, end).takeIf { now >= start && now < end }
    }

    fun mask(data: SharedPreferences, date: String) =
        runCatching { data.getInt(prefix + date, 0) }.getOrDefault(0) and 31

    fun toggle(data: SharedPreferences, kind: String?, displayedDate: String?, now: Long = System.currentTimeMillis()): Boolean {
        val index = kinds.indexOf(kind)
        if (index < 0) return false
        val day = activeDay(data, now)?.takeIf { it.date == displayedDate } ?: return false
        val previous = mask(data, day.date)
        if (!data.edit().putInt(prefix + day.date, previous xor (1 shl index)).commit()) {
            // commit also changes the in-memory value on failure; restore the displayed record.
            data.edit().putInt(prefix + day.date, previous).apply()
            Log.e("PrayerChecklist", "Could not save prayer check")
            return false
        }
        return true
    }

    fun nextUpdate(data: SharedPreferences, now: Long = System.currentTimeMillis()): Long? {
        val settings = PrayerWidgetRenderer.readSettings(data)?.takeIf { it.ready } ?: return null
        val parser = PrayerCountdown.timestampParser()
        return (0..7).mapNotNull { offset -> PrayerWidgetRenderer.readDay(data, settings,
            PrayerWidgetRenderer.dayKey(offset, now))?.rows?.firstOrNull { it.kind == "fajr" }
            ?.let { PrayerCountdown.parseTime(it.timestamp, parser) }?.takeIf { it > now }
        }.minOrNull()
    }

    fun fit(context: Context, size: SizeF, hostScale: Float, appearance: CountdownAppearance,
            city: String, date: String, shortDate: String, names: List<String>, weekday: String = ""): Fit? {
        val inner = size.width - 26f
        val column = inner / 5f
        val scale = hostScale.coerceIn(.5f, 2f)
        if (column * scale < 48f || size.height <= 26f) return null
        val nameWidth = column - 4f
        val line = PrayerWidgetRenderer.textHeight(context, "Ag", 12f, nameWidth, 400, includePad = true)
        val nameHeight = names.maxOf { PrayerWidgetRenderer.textHeight(context, it, 12f, nameWidth, 400, includePad = true) }
        if (nameHeight > line * 2f + 1f) return null
        val lines = if (nameHeight > line + 1f) 2 else 1
        val body = max(48f / scale, nameHeight + 28f + 8f)
        if (size.height - 4f < body) return null
        val gear = 48f / scale
        val total = PrayerWidgetRenderer.measure(context, "5", 28f) +
            PrayerWidgetRenderer.measure(context, "/5", 13f) + 4f
        val cityHeight = PrayerWidgetRenderer.textHeight(context, city, 17f, max(30f, inner - gear - total - 12f), includePad = true)
        val dateHeight = PrayerWidgetRenderer.textHeight(context, "Ag", 12f, inner, includePad = true)
        val head = maxOf(gear, minOf(cityHeight, PrayerWidgetRenderer.textHeight(context, "Ag", 17f, inner, includePad = true)) + dateHeight,
            PrayerWidgetRenderer.textHeight(context, "5", 28f, inner, includePad = true))
        val ringSize = (size.height * .34f).coerceIn(88f, 104f)
        val calendarWidth = PrayerWidgetRenderer.measure(context, "28", 29f, 700) + 6f +
            max(PrayerWidgetRenderer.measure(context, "2026", 12f), PrayerWidgetRenderer.measure(context, "SEPT", 12f))
        val expandedTextWidth = inner - ringSize - 12f - max(gear, calendarWidth + 8f)
        val expandedHead = maxOf(ringSize, gear + max(
            PrayerWidgetRenderer.textHeight(context, "28", 29f, inner, 700, includePad = true), dateHeight * 2f),
            PrayerWidgetRenderer.textHeight(context, "Ag", 19f, inner, includePad = true) +
                PrayerWidgetRenderer.textHeight(context, "Ag", 13f, inner, includePad = true))
        val expandedNameHeight = names.maxOf { PrayerWidgetRenderer.textHeight(context, it, 14f, nameWidth, 400, includePad = true) }
        val expandedPicture = if (appearance.showPrayerIcon && column >= 42f) minOf(80f, column - 8f,
            (size.height - 26f - expandedHead - 11f - expandedNameHeight - 36f - 12f) * 156f / 161f) else 0f
        val expandedBody = max(48f / scale, expandedNameHeight + 36f + 12f + expandedPicture * 161f / 156f)
        val mode = when {
            size.height * scale >= 240f && expandedTextWidth >= 60f &&
                expandedNameHeight <= PrayerWidgetRenderer.textHeight(context, "Ag", 14f, nameWidth, 400, includePad = true) * 2f + 1f &&
                (!appearance.showPrayerIcon || column < 42f || expandedPicture >= 44f) &&
                size.height - 26f >= expandedHead + 11f + expandedBody -> Mode.EXPANDED
            size.height - 20f >= head + 11f + body && inner - gear - total - 12f >= 60f -> Mode.STANDARD
            else -> Mode.COMPACT
        }
        val pictureWidth = when {
            !appearance.showPrayerIcon || column < 42f -> 0f
            mode == Mode.STANDARD -> minOf(64f, column - 8f,
                (size.height - 20f - head - 11f - body - 4f) * 156f / 161f)
                .takeIf { it * 161f / 156f >= 40f } ?: 0f
            mode == Mode.EXPANDED -> expandedPicture
            else -> 0f
        }
        var textWidth = if (mode == Mode.EXPANDED) expandedTextWidth else inner - gear - total - 12f
        val logo = mode != Mode.COMPACT && appearance.showAppLogo &&
            max(PrayerWidgetRenderer.measure(context, city, if (mode == Mode.EXPANDED) 19f else 17f),
                PrayerWidgetRenderer.measure(context, if (mode == Mode.EXPANDED) weekday else date,
                    if (mode == Mode.EXPANDED) 13f else 12f)) + 36f <= textWidth
        if (logo) textWidth -= 36f
        val dateLabel = listOf(date, shortDate, shortDate.take(6)).firstOrNull {
            PrayerWidgetRenderer.measure(context, it, 12f) <= textWidth
        } ?: shortDate.take(6)
        return Fit(mode, pictureWidth, logo, if (mode == Mode.EXPANDED) 2 else lines, textWidth, dateLabel,
            if (mode == Mode.EXPANDED) ringSize else 0f, if (mode == Mode.EXPANDED) 14f else 12f,
            if (mode == Mode.EXPANDED) 36f else 28f)
    }

    fun prepare(context: Context, data: SharedPreferences, now: Long = System.currentTimeMillis()): PrayerCountdown.Render {
        val localized = PrayerWidgetRenderer.countdownContext(context, data)
        val settings = PrayerWidgetRenderer.readSettings(data)
        val day = activeDay(data, now)
        val checked = day?.let { mask(data, it.date) } ?: 0
        return PrayerCountdown.Render(nextUpdate(data, now), null) { size, scale, appearance, id ->
            views(localized, size, scale, appearance, settings, day, checked, id)
        }
    }

    private fun views(context: Context, size: SizeF, scale: Float, appearance: CountdownAppearance,
                      settings: WidgetSettings?, day: Day?, checked: Int, id: Int?): RemoteViews {
        val preview = id == null
        val views = RemoteViews(context.packageName, R.layout.prayer_widget_checklist)
        val names = labels.map { context.getString(it) }
        val locale = if (settings?.bosnian != false) Locale.forLanguageTag("bs") else Locale.ENGLISH
        val parser = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { timeZone = TimeZone.getTimeZone("Europe/Sarajevo") }
        val parsed = day?.let { parser.parse(it.date) }
        fun date(pattern: String) = parsed?.let { SimpleDateFormat(pattern, locale).apply {
            timeZone = parser.timeZone
        }.format(it) }.orEmpty()
        val city = settings?.city ?: "Vaktija"
        val weekday = date("EEEE").replaceFirstChar { it.titlecase(locale) }
        val fit = fit(context, size, scale, appearance, city, date("d. MMMM yyyy."), date("dd.MM.yyyy."), names, weekday)
        val state = when {
            settings?.ready != true -> WidgetState.SETUP
            day == null -> WidgetState.UNAVAILABLE
            fit == null -> WidgetState.RESIZE
            else -> null
        }
        val night = appearance.theme == CountdownTheme.DARK || appearance.theme == CountdownTheme.SYSTEM &&
            context.applicationContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        views.setInt(R.id.widget_background, "setBackgroundResource",
            if (night) R.drawable.widget_list_panel else R.drawable.widget_list_panel_light)
        views.setFloat(R.id.widget_background, "setAlpha", appearance.opacity / 255f)
        fun tint(target: RemoteViews, view: Int) = PrayerWidgetRenderer.tint(context, target, view, "setColorFilter",
            appearance.theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        PrayerWidgetRenderer.tint(context, views, R.id.widget_background, "setBackgroundTintList", appearance.theme,
            preview, 0xFFF7F7FC.toInt(), Color.BLACK)
        views.setWidgetState(context, state, size.width, size.height, appearance.theme, preview)
        views.setViewVisibility(R.id.checklist_content, if (state == null) View.VISIBLE else View.GONE)
        views.setContentDescription(R.id.widget_root, context.getString(R.string.widget_checklist_name))
        views.setOnClickPendingIntent(R.id.widget_root, if (state != null && !preview)
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("vaktija://widgets")) else null)
        if (state != null || fit == null || day == null) return views
        val count = Integer.bitCount(checked)
        val expanded = fit.mode == Mode.EXPANDED
        views.setViewVisibility(R.id.checklist_header, if (fit.mode == Mode.COMPACT) View.GONE else View.VISIBLE)
        val verticalPadding = when (fit.mode) {
            Mode.COMPACT -> 2f
            Mode.STANDARD -> 10f
            Mode.EXPANDED -> 13f
        }
        val density = context.resources.displayMetrics.density
        views.setViewPadding(R.id.checklist_content, (13f * density).roundToInt(),
            (verticalPadding * density).roundToInt(), (13f * density).roundToInt(), (verticalPadding * density).roundToInt())
        views.setViewVisibility(R.id.widget_logo, if (fit.logo) View.VISIBLE else View.GONE)
        if (fit.logo) views.setImageViewBitmap(R.id.widget_logo, PrayerWidgetRenderer.image(context,
            R.drawable.widget_logo, 28f, 32f, Rect(35, 15, 122, 112)))
        views.setImageViewBitmap(R.id.widget_city, PrayerWidgetRenderer.textBitmap(context, city, if (expanded) 19f else 17f, fit.textWidth))
        views.setImageViewBitmap(R.id.widget_date, PrayerWidgetRenderer.textBitmap(context, fit.date, 12f, fit.textWidth, weight = 400))
        views.setViewVisibility(R.id.widget_date, if (expanded) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.widget_weekday, if (expanded) View.VISIBLE else View.GONE)
        views.setImageViewBitmap(R.id.widget_weekday, PrayerWidgetRenderer.textBitmap(context, weekday, 13f, fit.textWidth, weight = 400))
        views.setViewVisibility(R.id.checklist_calendar, if (expanded) View.VISIBLE else View.GONE)
        if (expanded) {
            views.setImageViewBitmap(R.id.checklist_calendar_day, PrayerWidgetRenderer.textBitmap(context, date("d"), 29f, size.width, fill = false, weight = 700))
            views.setImageViewBitmap(R.id.widget_calendar_month, PrayerWidgetRenderer.textBitmap(context,
                date("MMM").trimEnd('.').uppercase(locale), 12f, size.width, fill = false))
            views.setImageViewBitmap(R.id.widget_calendar_year, PrayerWidgetRenderer.textBitmap(context, date("yyyy"), 12f, size.width, fill = false))
        }
        views.setContentDescription(R.id.checklist_place_date, "$city, $weekday, ${date("d. MMMM yyyy.")}")
        views.setViewVisibility(R.id.checklist_ring_container, if (expanded) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.checklist_total, if (expanded) View.GONE else View.VISIBLE)
        views.setImageViewBitmap(R.id.checklist_total, progressTotal(context, count))
        val accent = appearance.color.resolve(context)
        if (expanded) {
            views.setImageViewBitmap(R.id.checklist_ring_total, progressTotal(context, count, 36f, 16f,
                fit.ringSize * (1f - 2f * appearance.ringThickness.ratio) - 4f))
            views.setImageViewBitmap(R.id.checklist_ring, PrayerCountdown.progressRing(count / 5f, accent,
                (fit.ringSize * density).roundToInt(), appearance.ringThickness).apply { this.density = context.resources.displayMetrics.densityDpi })
        }
        val description = context.getString(R.string.widget_checklist_total, count)
        views.setContentDescription(R.id.checklist_ring_container, description)
        views.setContentDescription(R.id.checklist_total, description)
        for (view in listOf(R.id.widget_logo, R.id.widget_city, R.id.widget_date, R.id.widget_weekday,
            R.id.checklist_calendar_day, R.id.widget_calendar_month, R.id.widget_calendar_year, R.id.checklist_total,
            R.id.checklist_ring_total, R.id.widget_settings_gear)) tint(views, view)
        views.setViewVisibility(R.id.widget_header_divider, if (fit.mode != Mode.COMPACT) View.VISIBLE else View.GONE)
        PrayerWidgetRenderer.tint(context, views, R.id.widget_header_divider, "setBackgroundColor",
            appearance.theme, preview, 0x331E2028, 0x33FFFFFF)
        views.setInt(R.id.widget_settings_gear, "setBackgroundResource", if (night)
            R.drawable.widget_countdown_gear_background else R.drawable.widget_countdown_gear_background_light)
        PrayerWidgetRenderer.tint(context, views, R.id.widget_settings_gear, "setBackgroundTintList",
            appearance.theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setViewLayoutWidth(R.id.widget_settings, 48f / scale, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.widget_settings, 48f / scale, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutWidth(R.id.widget_settings_gear, 26f / scale, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.widget_settings_gear, 26f / scale, TypedValue.COMPLEX_UNIT_DIP)
            val gearPadding = (5f * density / scale).roundToInt()
            views.setViewPadding(R.id.widget_settings_gear, gearPadding, gearPadding, gearPadding, gearPadding)
        }
        // RemoteViews padding is in pixels, unlike the measured fit in dp.
        views.setViewPadding(R.id.checklist_header, 0, 0, 0,
            (5f * density).roundToInt())
        views.setContentDescription(R.id.widget_settings, context.getString(R.string.widget_countdown_settings))
        if (id != null) views.setOnClickPendingIntent(R.id.widget_settings, CountdownSettingsActivity.intent(context, id, size, scale))
        views.removeAllViews(R.id.checklist_prayers)
        for ((index, kind) in kinds.withIndex()) {
            val column = RemoteViews(context.packageName, R.layout.prayer_checklist_column)
            val marked = checked and (1 shl index) != 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                column.setCompoundButtonChecked(R.id.checklist_toggle, marked)
                column.setContentDescription(R.id.checklist_toggle, names[index])
            } else {
                column.setContentDescription(R.id.checklist_toggle, names[index] + ", " + context.getString(
                    if (marked) R.string.widget_checklist_checked else R.string.widget_checklist_unchecked))
            }
            fun add(bitmap: Bitmap, monochrome: Boolean = false, alpha: Float = 1f) {
                val image = RemoteViews(context.packageName, R.layout.prayer_checklist_image)
                image.setImageViewBitmap(R.id.checklist_image, bitmap)
                image.setFloat(R.id.checklist_image, "setAlpha", alpha)
                if (monochrome) tint(image, R.id.checklist_image)
                column.addView(R.id.checklist_column_content, image)
            }
            val check = checkmark(context, marked, appearance.checkmarkColor.resolve(context), fit.checkSize)
            if (fit.mode == Mode.COMPACT) add(check, !marked)
            if (fit.pictureWidth > 0f) add(PrayerWidgetRenderer.image(context, pictures[index], fit.pictureWidth,
                fit.pictureWidth * 161f / 156f), alpha = if (!marked) .45f else 1f)
            add(PrayerWidgetRenderer.textBitmap(context, names[index], fit.nameSize, (size.width - 26f) / 5f - 4f,
                maxLines = fit.nameLines, fill = false, weight = 400), true)
            if (fit.mode != Mode.COMPACT) add(check, !marked)
            if (id != null) {
                val intent = Intent(context, PrayerChecklistAction::class.java).setAction(action)
                    .setData(Uri.parse("vaktija://checklist/$id/${day.date}/$kind"))
                    .putExtra("widgetId", id).putExtra("date", day.date).putExtra("prayer", kind)
                column.setOnClickPendingIntent(R.id.checklist_toggle, PendingIntent.getBroadcast(context, 0, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            }
            views.addView(R.id.checklist_prayers, column)
        }
        return views
    }

    private fun progressTotal(context: Context, count: Int, numberSize: Float = 28f, suffixSize: Float = 13f,
                              innerDiameter: Float? = null): Bitmap {
        val metrics = context.resources.displayMetrics
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = HomeWidgetFonts.typeface(context, "Vaktija Sans", 600, false)
            textSize = TypedValueCompat.spToPx(numberSize, metrics)
            color = Color.WHITE
        }
        val text = SpannableString("$count/5").apply {
            setSpan(AbsoluteSizeSpan(TypedValueCompat.spToPx(suffixSize, metrics).roundToInt()),
                1, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        val width = ceil(Layout.getDesiredWidth(text, paint)).toInt().coerceAtLeast(1)
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, width)
            .setIncludePad(true).setMaxLines(1).build()
        if (innerDiameter != null) {
            val factor = innerDiameter * metrics.density / Math.hypot(width.toDouble(), layout.height.toDouble()).toFloat()
            if (factor < 1f) return progressTotal(context, count, numberSize * factor, suffixSize * factor)
        }
        return Bitmap.createBitmap(width, layout.height, Bitmap.Config.ARGB_8888).also {
            it.density = metrics.densityDpi
            layout.draw(Canvas(it))
        }
    }

    private fun checkmark(context: Context, marked: Boolean, color: Int, diameter: Float): Bitmap {
        val density = context.resources.displayMetrics.density
        val size = (diameter * density).roundToInt()
        return Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also { bitmap ->
            bitmap.density = context.resources.displayMetrics.densityDpi
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = if (marked) color else Color.WHITE
                style = if (marked) Paint.Style.FILL else Paint.Style.STROKE
                strokeWidth = 1.4f * density
            }
            canvas.drawCircle(size / 2f, size / 2f, size / 2f - 2 * density, paint)
            if (marked) {
                paint.color = if (ColorUtils.calculateLuminance(color) > .45) Color.BLACK else Color.WHITE
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 2.2f * density
                paint.strokeCap = Paint.Cap.ROUND
                paint.strokeJoin = Paint.Join.ROUND
                canvas.drawPath(Path().apply {
                    moveTo(size * .29f, size * .5f)
                    lineTo(size * .44f, size * .65f)
                    lineTo(size * .72f, size * .36f)
                }, paint)
            }
        }
    }
}

class PrayerChecklistAction : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != PrayerChecklist.action) return
        val manager = AppWidgetManager.getInstance(context)
        val id = intent.getIntExtra("widgetId", AppWidgetManager.INVALID_APPWIDGET_ID)
        if (manager.getAppWidgetInfo(id)?.provider != ComponentName(context, PrayerChecklistWidget::class.java)) return
        val data = HomeWidgetPlugin.getData(context)
        PrayerChecklist.toggle(data, intent.getStringExtra("prayer"), intent.getStringExtra("date"))
        val ids = manager.getAppWidgetIds(ComponentName(context, PrayerChecklistWidget::class.java))
        PrayerWidgetRenderer.update(context, manager, ids, PrayerWidgetLayout.CHECKLIST, data)
    }
}
