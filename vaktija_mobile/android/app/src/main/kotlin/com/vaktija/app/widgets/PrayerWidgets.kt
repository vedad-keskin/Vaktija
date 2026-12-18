package com.vaktija.app.widgets

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.Log
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.util.TypedValueCompat
import androidx.glance.text.TextAlign
import androidx.work.WorkManager
import com.vaktija.app.MainActivity
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetFonts
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetScheduler
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import org.json.JSONObject
import org.json.JSONArray
import io.flutter.plugins.sharedpreferences.SHARED_PREFERENCES_NAME

class PrayerListWidget : PrayerWidgetProvider(PrayerWidgetLayout.LIST)
class PrayerGridWidget : PrayerWidgetProvider(PrayerWidgetLayout.GRID)
class PrayerCountdownWidget : PrayerWidgetProvider(PrayerWidgetLayout.COUNTDOWN) {
    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        PrayerCountdown.cancelVisualUpdate(context)
    }
}

class FastingCountdownWidget : PrayerWidgetProvider(PrayerWidgetLayout.FASTING) {
    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        PrayerCountdown.cancelVisualUpdate(context, javaClass)
    }
}

class OccasionCountdownWidget : PrayerWidgetProvider(PrayerWidgetLayout.OCCASION)
class PrayerChecklistWidget : PrayerWidgetProvider(PrayerWidgetLayout.CHECKLIST)

internal enum class PrayerWidgetLayout {
    LIST, GRID, COUNTDOWN, OCCASION, FASTING, CHECKLIST;
    val countdown get() = this == COUNTDOWN || this == FASTING || this == OCCASION
}

abstract class PrayerWidgetProvider internal constructor(
    private val layout: PrayerWidgetLayout,
) : HomeWidgetProvider() {
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        requestPrayerWidgetRefresh(context)
    }

    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
        data: SharedPreferences,
    ) {
        PrayerWidgetRenderer.update(context, manager, ids, layout, data)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        PrayerWidgetRenderer.update(context, manager, intArrayOf(id), layout, HomeWidgetPlugin.getData(context))
    }

    override fun onRestored(context: Context, oldIds: IntArray, newIds: IntArray) {
        val data = HomeWidgetPlugin.getData(context)
        val editor = data.edit()
        for (id in oldIds) PrayerCountdown.removeAppearance(editor, id)
        for ((oldId, newId) in oldIds.zip(newIds)) {
            PrayerCountdown.writeAppearance(editor, newId, PrayerCountdown.appearance(data, oldId))
        }
        editor.apply()
        super.onRestored(context, oldIds, newIds)
        requestPrayerWidgetRefresh(context)
        if (layout == PrayerWidgetLayout.FASTING || layout == PrayerWidgetLayout.OCCASION) {
            if (layout == PrayerWidgetLayout.FASTING) syncFastingReminders(context) else syncOccasionReminders(context)
            requestPrayerWidgetRefresh(context, includeReminders = true)
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val editor = HomeWidgetPlugin.getData(context).edit()
        for (id in appWidgetIds) PrayerCountdown.removeAppearance(editor, id)
        editor.apply()
        if (layout == PrayerWidgetLayout.FASTING) syncFastingReminders(context)
        if (layout == PrayerWidgetLayout.OCCASION) syncOccasionReminders(context)
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        HomeWidgetScheduler.cancel(context, javaClass.name)
        if (!PrayerTimetableNotification.enabled(context) &&
            prayerWidgetProviders.keys.all { widgetIds(context, it).isEmpty() }) {
            WorkManager.getInstance(context).cancelAllWorkByTag("vaktija.widgets")
        }
    }
}

class PrayerWidgetRecovery : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED) {
            if (PrayerCountdown.canSchedulePreciseUpdates(context)) {
                PrayerWidgetRenderer.refreshInstalled(context)
                PrayerTimetableNotification.update(context)
            }
            return
        }
        if (intent.action !in listOf(
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
            )) return
        PrayerWidgetRenderer.refreshInstalled(context)
        PrayerTimetableNotification.update(context)
        requestPrayerWidgetRefresh(context, includeReminders = true)
    }
}

private val prayerWidgetProviders = mapOf(
    PrayerListWidget::class.java to PrayerWidgetLayout.LIST,
    PrayerGridWidget::class.java to PrayerWidgetLayout.GRID,
    PrayerCountdownWidget::class.java to PrayerWidgetLayout.COUNTDOWN,
    OccasionCountdownWidget::class.java to PrayerWidgetLayout.OCCASION,
    FastingCountdownWidget::class.java to PrayerWidgetLayout.FASTING,
    PrayerChecklistWidget::class.java to PrayerWidgetLayout.CHECKLIST,
)

private fun widgetIds(context: Context, provider: Class<*>) =
    AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, provider))

internal fun requestPrayerWidgetRefresh(context: Context, includeReminders: Boolean = false) {
    if (HomeWidgetPlugin.getDispatcherHandle(context) == 0L) return
    if (!includeReminders && !PrayerTimetableNotification.enabled(context) &&
        prayerWidgetProviders.keys.all { widgetIds(context, it).isEmpty() }) return
    try {
        val host = if (includeReminders) "maintenance" else "widgets"
        HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("vaktija://$host/sync")).send()
    } catch (error: Exception) {
        Log.e("PrayerWidgets", "Could not enqueue widget maintenance", error)
    }
}

internal data class WidgetSettings(val key: String, val city: String, val bosnian: Boolean, val ready: Boolean)

// Keep widget ownership separate from the app's reminder selection; scheduling merges them.
internal fun syncFastingReminders(context: Context) {
    val data = HomeWidgetPlugin.getData(context)
    var sehur = 0
    var iftar = 0
    for (id in widgetIds(context, FastingCountdownWidget::class.java)) {
        val appearance = PrayerCountdown.appearance(data, id)
        sehur = sehur or appearance.sehurReminders
        iftar = iftar or appearance.iftarReminders
    }
    val enabled = JSONArray()
    for ((kind, mask) in listOf("fajr" to sehur, "maghrib" to iftar)) {
        for ((index, minutes) in listOf(30, 10, 0).withIndex()) {
            if (mask and (1 shl index) != 0) enabled.put("$kind.$minutes")
        }
    }
    saveWidgetReminders(context, "fastingWidgetReminders", enabled)
}

internal fun syncOccasionReminders(context: Context) {
    val data = HomeWidgetPlugin.getData(context)
    val enabled = widgetIds(context, OccasionCountdownWidget::class.java)
        .flatMap { PrayerCountdown.appearance(data, it).occasionReminders }.toSortedSet()
    saveWidgetReminders(context, "occasionWidgetReminders", JSONArray(enabled.toList()))
}

private fun saveWidgetReminders(context: Context, key: String, enabled: JSONArray) {
    val data = HomeWidgetPlugin.getData(context)
    val settings = PrayerWidgetRenderer.readSettings(data)?.takeIf { it.ready } ?: return
    val configuration = JSONObject(data.getString("vaktija.widgets.configuration", null) ?: return)
    val raw = JSONObject().put("city", configuration.getInt("city"))
        .put("method", configuration.getString("method")).put("bosnian", settings.bosnian)
        .put("enabled", enabled).toString()
    val preferences = context.getSharedPreferences(SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE)
    if (preferences.getString("flutter.$key", null) == raw) return
    preferences.edit().putString("flutter.$key", raw).apply()
    requestPrayerWidgetRefresh(context, includeReminders = true)
}
internal data class WidgetPrayer(
    val kind: String, val name: String, val time: String?, val nextDay: Boolean, val eventDate: String,
    val timestamp: String?,
)
internal data class WidgetDay(
    val day: String, val weekday: String, val date: String, val shortDate: String,
    val rows: List<WidgetPrayer>, val complete: Boolean, val previousIsha: String,
)

internal object PrayerWidgetRenderer {
    private const val tag = "PrayerWidgets"
    private const val configurationKey = "vaktija.widgets.configuration"
    private const val headerHorizontalInsets = 13f + 13f + 8f
    private const val headerVerticalPadding = 5f
    private const val headerDividerHeight = 1f
    private const val headerVerticalInsets = 2 * headerVerticalPadding + headerDividerHeight
    private const val logoHeightRatio = 0.8f
    // Crop the transparent margins in widget_logo.png before sizing the mark.
    private val logoBounds = Rect(35, 15, 122, 112)
    private val zone = TimeZone.getTimeZone("Europe/Sarajevo")
    private val datePattern = Regex("\\d{4}-\\d{2}-\\d{2}")
    private val timePattern = Regex("(?:[01]\\d|2[0-3]):[0-5]\\d")
    private val twelveHourPattern = Regex("(?:1[0-2]|[1-9]):[0-5]\\d [AP]M")
    private val kinds = listOf("fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha", "midnight", "lastthird")
    private val icons = listOf(R.drawable.widget_fajr, R.drawable.widget_sunrise, R.drawable.widget_dhuhr,
        R.drawable.widget_asr, R.drawable.widget_maghrib, R.drawable.widget_isha,
        R.drawable.widget_midnight, R.drawable.widget_lastthird)
    private data class Header(
        val city: Bitmap, val date: Bitmap, val height: Float, val logo: Bitmap? = null,
        val weekday: Bitmap? = null, val month: Bitmap? = null, val year: Bitmap? = null,
        val settings: Boolean = false, val gear: Float = 0f,
    )

    private data class Body(
        val dense: Boolean, val showIcon: Boolean, val nameWidth: Float, val rows: List<WidgetPrayer>,
        val nameLines: Int = Int.MAX_VALUE, val timeWidth: Float = 0f, val inline: Boolean = false,
    )

    fun refreshInstalled(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val data = HomeWidgetPlugin.getData(context)
        for ((provider, layout) in prayerWidgetProviders) {
            update(context, manager, widgetIds(context, provider), layout, data)
        }
    }

    fun update(
        context: Context, manager: AppWidgetManager, ids: IntArray, layout: PrayerWidgetLayout,
        data: SharedPreferences,
    ) {
        if (ids.isEmpty()) return
        if (layout == PrayerWidgetLayout.CHECKLIST) {
            PrayerCountdown.update(context, manager, ids, data, PrayerChecklist.prepare(context, data),
                PrayerChecklistWidget::class.java)
            return
        }
        if (layout == PrayerWidgetLayout.OCCASION) {
            syncOccasionReminders(context)
            OccasionCountdown.update(context, manager, ids, data)
            return
        }
        val now = System.currentTimeMillis()
        val settings = readSettings(data)
        val today = dayKey(0, now)
        val current = settings?.let { readDay(data, it, today) }
        if (layout.countdown) {
            val fasting = layout == PrayerWidgetLayout.FASTING
            if (fasting) syncFastingReminders(context)
            val countdownIds = if (fasting) ids else
                (widgetIds(context, PrayerCountdownWidget::class.java).toList() + ids.toList()).distinct().toIntArray()
            PrayerCountdown.update(
                context, manager, countdownIds, data, prepareCountdown(context, data, settings, now, current, fasting),
                if (fasting) FastingCountdownWidget::class.java else PrayerCountdownWidget::class.java,
                renderFor = if (fasting) null else { id ->
                    prepareCountdown(context, data, settings, now, current, appearance = PrayerCountdown.appearance(data, id))
                },
            )
            prune(data)
            return
        }
        val day = current ?: settings?.let { active ->
            (1..7).firstNotNullOfOrNull { readDay(data, active, dayKey(-it)) }
        }
        for (id in ids) updateTimetable(context, manager, id, layout == PrayerWidgetLayout.GRID, settings, day, today, data)
        scheduleTimetableUpdates(context, layout, settings, data, now)
        prune(data)
    }

    private fun scheduleTimetableUpdates(
        context: Context, layout: PrayerWidgetLayout, settings: WidgetSettings?, data: SharedPreferences, now: Long,
    ) {
        val provider = if (layout == PrayerWidgetLayout.GRID) PrayerGridWidget::class.java else PrayerListWidget::class.java
        val active = widgetIds(context, provider).map { PrayerCountdown.appearance(data, it) }
            .filter { it.highlightNext || it.highlightCurrent }
        val includeNight = active.any { it.includeNightTimes }
        val parser = PrayerCountdown.timestampParser()
        val midnight = Calendar.getInstance(zone).apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val updates = (1..8).map {
            (midnight.clone() as Calendar).apply { add(Calendar.DATE, it) }.timeInMillis
        }.toMutableList()
        if (settings != null && active.isNotEmpty()) {
            for (offset in 0..7) {
                val rows = readDay(data, settings, dayKey(offset, now))?.rows.orEmpty()
                for (row in rows) {
                    if (row.time == null ||
                        !includeNight && row.kind in listOf("midnight", "lastthird")) continue
                    PrayerCountdown.parseTime(row.timestamp, parser)?.takeIf { it > now }?.let(updates::add)
                }
            }
        }
        HomeWidgetScheduler.schedule(context, provider.name, updates)
    }

    internal fun nextHighlightedPrayer(rows: List<WidgetPrayer>, now: Long): WidgetPrayer? {
        val parser = PrayerCountdown.timestampParser()
        return rows.filter { it.time != null }.mapNotNull { row ->
            PrayerCountdown.parseTime(row.timestamp, parser)?.takeIf { it > now }?.let { row to it }
        }.minByOrNull { it.second }?.first
    }

    internal fun currentHighlightedPrayer(rows: List<WidgetPrayer>, now: Long): WidgetPrayer? {
        val parser = PrayerCountdown.timestampParser()
        return rows.filter { it.time != null }.mapNotNull { row ->
            PrayerCountdown.parseTime(row.timestamp, parser)?.takeIf { it <= now }?.let { row to it }
        }.maxByOrNull { it.second }?.first
    }

    fun nextTimetablePreviewUpdate(data: SharedPreferences, appearance: CountdownAppearance): Long {
        val now = System.currentTimeMillis()
        val midnight = Calendar.getInstance(zone).apply {
            timeInMillis = now
            add(Calendar.DATE, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        if (!appearance.highlightNext && !appearance.highlightCurrent) return midnight
        val settings = readSettings(data) ?: return midnight
        val rows = readDay(data, settings, dayKey(0, now))?.rows.orEmpty().filter {
            appearance.includeNightTimes || it.kind != "midnight" && it.kind != "lastthird"
        }
        val next = nextHighlightedPrayer(rows, now) ?: return midnight
        return minOf(midnight, PrayerCountdown.parseTime(next.timestamp, PrayerCountdown.timestampParser()) ?: midnight)
    }

    fun countdownContext(context: Context, data: SharedPreferences): Context =
        PrayerCountdown.localizedContext(context, readSettings(data))

    fun countdownPreview(context: Context, data: SharedPreferences, fasting: Boolean = false,
        appearance: CountdownAppearance? = null): PrayerCountdown.Render {
        val now = System.currentTimeMillis()
        val settings = readSettings(data)
        val current = settings?.let { readDay(data, it, dayKey(0, now)) }
        return prepareCountdown(context, data, settings, now, current, fasting, appearance)
    }

    fun timetablePreview(
        context: Context, data: SharedPreferences, id: Int, size: SizeF, hostScale: Float,
        grid: Boolean, appearance: CountdownAppearance,
    ): RemoteViews {
        val settings = readSettings(data)
        val today = dayKey(0)
        val day = settings?.let { active ->
            (0..7).firstNotNullOfOrNull { readDay(data, active, dayKey(-it)) }
        }
        return render(context, size, grid, settings, day, today, data, id, hostScale, appearance, preview = true)
    }

    private fun prepareCountdown(
        context: Context, data: SharedPreferences, settings: WidgetSettings?, now: Long, current: WidgetDay?, fasting: Boolean = false,
        appearance: CountdownAppearance? = null,
    ): PrayerCountdown.Render {
        val previous = settings?.let { readDay(data, it, dayKey(-1, now)) }
        val tomorrow = settings?.let { readDay(data, it, dayKey(1, now)) }
        return PrayerCountdown.prepare(
            context, settings, now, previous?.rows, current?.rows, tomorrow?.rows, current?.previousIsha,
            prayerIcon = { kind -> if (fasting) {
                if (kind == "fajr") R.drawable.widget_sehur else R.drawable.widget_iftar
            } else icons[kinds.indexOf(kind)] }, fasting = fasting,
            sunrise = appearance?.sunrise ?: true,
            midnight = appearance?.midnight ?: true,
        )
    }

    private fun updateTimetable(
        context: Context, manager: AppWidgetManager, id: Int, grid: Boolean,
        settings: WidgetSettings?, day: WidgetDay?, today: String, data: SharedPreferences,
    ) {
        val options = manager.getAppWidgetOptions(id)
        val hostScale = options.getFloat("hsResizeRatio", 1f).coerceIn(0.5f, 2f)
        val appearance = PrayerCountdown.appearance(data, id)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                @Suppress("DEPRECATION")
                val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                if (!sizes.isNullOrEmpty()) {
                    val views = sizes.distinct().associateWith { size ->
                        render(context, size, grid, settings, day, today, data, id, hostScale, appearance)
                    }
                    manager.updateAppWidget(id, RemoteViews(views))
                    return
                }
            }
            val portrait = context.resources.configuration.orientation != android.content.res.Configuration.ORIENTATION_LANDSCAPE
            val widthKey = if (portrait) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH
            val heightKey = if (portrait) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
            val size = SizeF(options.getInt(widthKey, 344).toFloat(), options.getInt(heightKey, if (grid) 322 else 366).toFloat())
            manager.updateAppWidget(id, render(context, size, grid, settings, day, today, data, id, hostScale, appearance))
        } catch (error: Exception) {
            Log.e(tag, "Could not render widget $id", error)
        }
    }

    private fun render(
        context: Context,
        size: SizeF,
        grid: Boolean,
        settings: WidgetSettings?,
        day: WidgetDay?,
        today: String,
        data: SharedPreferences,
        id: Int,
        hostScale: Float,
        appearance: CountdownAppearance,
        preview: Boolean = false,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.prayer_widget_list)
        val locale = if (settings?.bosnian != false) Locale.forLanguageTag("bs") else Locale.ENGLISH
        val localized = context.createConfigurationContext(Configuration(context.resources.configuration).apply { setLocale(locale) })
        val width = size.width.coerceIn(140f, 1000f)
        val city = settings?.city ?: "Vaktija"
        val displayedDay = day?.day ?: today
        val calendar = Calendar.getInstance(zone, locale).apply {
            set(displayedDay.take(4).toInt(), displayedDay.substring(5, 7).toInt() - 1, displayedDay.takeLast(2).toInt())
        }
        val weekday = day?.weekday ?: SimpleDateFormat("EEEE", locale).apply { timeZone = zone }.format(calendar.time)
            .replaceFirstChar { it.titlecase(locale) }
        val date = day?.shortDate ?: SimpleDateFormat("dd.MM.yyyy.", locale)
            .apply { timeZone = zone }.format(calendar.time)
        val state = when {
            settings?.ready != true -> WidgetState.SETUP
            day != null && day.day != today -> WidgetState.STALE
            day != null && !day.complete -> WidgetState.PARTIAL
            day == null && data.getBoolean("vaktija.widgets.failure.${settings.key}.$today", false) -> WidgetState.UNAVAILABLE
            day == null -> WidgetState.LOADING
            else -> null
        }
        val notice = state?.takeIf { it == WidgetState.STALE || it == WidgetState.PARTIAL }?.let { localized.getString(it.title) }
        val statusHeight = if (notice == null) 0f else textHeight(context, "Ag", 12f, width - 26f, 400, includePad = true) + 4f
        val rows = day?.takeUnless { state == WidgetState.SETUP }?.rows.orEmpty().filter {
            appearance.includeNightTimes || it.kind != "midnight" && it.kind != "lastthird"
        }
        // Header matches a row until its own height, then extra space goes to the rows.
        fun gridShare(slots: Int) = (size.height - statusHeight - 1f) / (slots + 1f)
        fun headerBand(slots: Int, cap: Float) = min(gridShare(slots), cap)
        fun fittedBody(headerHeight: Float): Body {
            if (!grid || rows.isEmpty()) {
                return fitBody(context, width, size.height - headerHeight, statusHeight, grid, rows, appearance.showPrayerIcon)
            }
            val requested = ceil(rows.size / 2f).toInt()
            fun fit(slots: Int) = fitBody(
                context, width, size.height - statusHeight - 1f - headerBand(slots, headerHeight),
                statusHeight, grid, rows, appearance.showPrayerIcon,
            )
            val first = fit(requested)
            val used = if (first.rows.isEmpty()) requested else ceil(first.rows.size / 2f).toInt()
            return if (used == requested) first else fit(used)
        }
        fun fitsShare(headerHeight: Float, fitted: Body) = !grid || fitted.rows.isEmpty() ||
            headerHeight <= gridShare(ceil(fitted.rows.size / 2f).toInt()) + 1f
        val compact = compactHeader(context, width, city, date, displayedDay)
        val compactBody = fittedBody(compact.height)
        val (originalHeader, originalBody) = calendarHeader(context, width, city, weekday, calendar, locale, appearance.showAppLogo)?.let { calendarHeader ->
            val body = fittedBody(calendarHeader.height)
            (calendarHeader to body).takeIf {
                if (rows.isEmpty()) size.height - calendarHeader.height >= 32f
                else body.rows.isNotEmpty() && body.rows.size >= compactBody.rows.size &&
                    body.nameLines >= compactBody.nameLines && !body.inline && fitsShare(calendarHeader.height, body)
            }
        } ?: (compact to compactBody)

        val settingsWidth = 48f / hostScale
        // Full target first. A short header keeps a smaller gear instead of dropping the button.
        fun withGear(gear: Float, grow: Boolean): Pair<Header, Body>? {
            val fitted = calendarHeader(context, width - gear, city, weekday, calendar, locale, appearance.showAppLogo)
                ?: return null
            val heights = if (grow) {
                listOf(
                    max(fitted.height, gear + headerVerticalInsets),
                    max(fitted.height, gear + headerDividerHeight),
                ).distinct()
            } else if (fitted.height <= originalHeader.height && gear <= originalHeader.height - headerDividerHeight) {
                listOf(originalHeader.height)
            } else {
                emptyList()
            }
            return heights.firstNotNullOfOrNull { height ->
                val candidate = fitted.copy(height = height, settings = true, gear = gear)
                val fittedBody = fittedBody(height)
                (candidate to fittedBody).takeIf {
                    if (fittedBody.rows.isEmpty()) originalBody.rows.isEmpty() && size.height - candidate.height >= 32f
                    else fittedBody.rows.size >= originalBody.rows.size &&
                        fittedBody.nameLines >= originalBody.nameLines && !fittedBody.inline && fitsShare(height, fittedBody)
                }
            }
        }
        val clampedGear = min(settingsWidth, originalHeader.height - headerDividerHeight)
        val withSettings = withGear(settingsWidth, grow = true)
            ?: clampedGear.takeIf { it > 0f && it < settingsWidth }?.let { withGear(it, grow = false) }
        val (header, body) = withSettings ?: (originalHeader to originalBody)
        val gear = if (header.settings) header.gear else settingsWidth
        views.setViewVisibility(R.id.widget_settings, if (header.settings) View.VISIBLE else View.GONE)
        if (header.settings) {
            val padding = ((header.height - gear - headerDividerHeight) / 2).coerceIn(0f, headerVerticalPadding)
            views.setViewPadding(R.id.widget_list_header, dp(context, 13f), dp(context, padding), dp(context, 13f), dp(context, padding))
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val inset = min(5f / hostScale, gear / 2f)
            val icon = min(26f / hostScale, (gear - 2f * inset).coerceAtLeast(0f))
            views.setViewLayoutWidth(R.id.widget_settings, gear, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.widget_settings, gear, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutWidth(R.id.widget_settings_gear, icon, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(R.id.widget_settings_gear, icon, TypedValue.COMPLEX_UNIT_DIP)
            val gearPadding = dp(context, inset)
            views.setViewPadding(R.id.widget_settings_gear, gearPadding, gearPadding, gearPadding, gearPadding)
        }
        val night = appearance.theme == CountdownTheme.DARK ||
            appearance.theme == CountdownTheme.SYSTEM &&
            context.applicationContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        views.setInt(R.id.widget_background, "setBackgroundResource",
            if (night) R.drawable.widget_list_panel else R.drawable.widget_list_panel_light)
        views.setInt(R.id.widget_settings_gear, "setBackgroundResource",
            if (night) R.drawable.widget_countdown_gear_background else R.drawable.widget_countdown_gear_background_light)
        views.setFloat(R.id.widget_background, "setAlpha", appearance.opacity / 255f)
        tint(context, views, R.id.widget_background, "setBackgroundTintList", appearance.theme, preview, 0xFFF7F7FC.toInt(), 0xFF000000.toInt())
        for (viewId in listOf(R.id.widget_logo, R.id.widget_city, R.id.widget_date, R.id.widget_weekday, R.id.widget_calendar_month,
                R.id.widget_calendar_year, R.id.widget_settings_gear)) {
            tint(context, views, viewId, "setColorFilter", appearance.theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        }
        tint(context, views, R.id.widget_settings_gear, "setBackgroundTintList", appearance.theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        tint(context, views, R.id.widget_status, "setTextColor", appearance.theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        tint(context, views, R.id.widget_header_divider, "setBackgroundColor", appearance.theme, preview, 0x331E2028, 0x33FFFFFF)
        if (header.settings && !preview) {
            views.setOnClickPendingIntent(R.id.widget_settings, CountdownSettingsActivity.intent(context, id, size, hostScale))
            views.setContentDescription(R.id.widget_settings,
                localized.getString(R.string.widget_countdown_settings))
        }
        views.setImageViewBitmap(R.id.widget_city, header.city)
        views.setImageViewBitmap(R.id.widget_date, header.date)
        views.setImageViewBitmap(R.id.widget_weekday, header.weekday)
        views.setImageViewBitmap(R.id.widget_calendar_month, header.month)
        views.setImageViewBitmap(R.id.widget_calendar_year, header.year)
        views.setViewVisibility(R.id.widget_weekday, if (header.weekday != null) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.widget_calendar_details, if (header.month != null) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.widget_logo, if (header.logo != null) View.VISIBLE else View.GONE)
        views.setImageViewBitmap(R.id.widget_logo, header.logo)
        if (!preview) {
            views.setOnClickPendingIntent(R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("vaktija://widgets/prayers")))
        }
        views.removeAllViews(R.id.widget_rows)

        val (dense, showIcon, nameWidth, visible, nameLines) = body
        val nowMillis = System.currentTimeMillis()
        val highlightToday = day?.day == today
        val currentPrayer = if (appearance.highlightCurrent && highlightToday) {
            currentHighlightedPrayer(visible, nowMillis)
        } else null
        val nextPrayer = if (appearance.highlightNext && highlightToday) {
            nextHighlightedPrayer(visible, nowMillis)
        } else null
        fun highlight(prayer: WidgetPrayer) = when (prayer) {
            currentPrayer -> localized.getString(R.string.widget_timetable_current_label) to appearance.highlightCurrentColor
            nextPrayer -> localized.getString(R.string.widget_timetable_next_label) to appearance.highlightNextColor
            else -> null to appearance.highlightNextColor
        }
        if (grid && body.rows.isNotEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val share = (size.height - statusHeight - 1f) / (ceil(body.rows.size / 2f) + 1f)
            views.setViewLayoutHeight(R.id.widget_list_header, min(share, header.height), TypedValue.COMPLEX_UNIT_DIP)
        }
        views.setViewPadding(R.id.widget_rows, dp(context, 13f),
            dp(context, if (grid || body.inline) 0f else if (dense) 2f else 5f), dp(context, 13f),
            dp(context, if (grid || body.inline) 0f else if (dense) 6f else 11f))
        if (grid) {
            val pairs = visible.chunked(2)
            for ((index, pair) in pairs.withIndex()) {
                val row = RemoteViews(context.packageName, R.layout.prayer_widget_grid_row)
                val (leftLabel, leftColor) = highlight(pair[0])
                row.addView(R.id.widget_grid_left, prayerView(
                    context, pair[0], true, nameWidth, body.timeWidth, dense, showIcon, nameLines, appearance.theme, preview,
                    leftLabel, leftColor, body.inline,
                ))
                pair.getOrNull(1)?.let { prayer ->
                    val (label, color) = highlight(prayer)
                    row.addView(R.id.widget_grid_right, prayerView(
                        context, prayer, true, nameWidth, body.timeWidth, dense, showIcon, nameLines, appearance.theme, preview,
                        label, color, body.inline,
                    ))
                }
                for (viewId in listOf(R.id.widget_grid_divider, R.id.widget_grid_column_divider)) {
                    tint(context, row, viewId, "setBackgroundColor", appearance.theme, preview, 0x331E2028, 0x33FFFFFF)
                }
                row.setViewVisibility(R.id.widget_grid_divider, if (index == pairs.lastIndex) View.GONE else View.VISIBLE)
                row.setViewVisibility(R.id.widget_grid_column_divider, if (pair.size == 2) View.VISIBLE else View.GONE)
                views.addView(R.id.widget_rows, row)
            }
        } else {
            for ((index, prayer) in visible.withIndex()) {
                val (label, color) = highlight(prayer)
                val row = prayerView(context, prayer, false, nameWidth, body.timeWidth, dense, showIcon, nameLines,
                    theme = appearance.theme, preview = preview, highlightLabel = label,
                    highlightColor = color, inline = false)
                row.setViewVisibility(R.id.widget_list_divider, if (index == visible.lastIndex) View.GONE else View.VISIBLE)
                views.addView(R.id.widget_rows, row)
            }
        }
        if (day != null) Log.d(tag, "Widget ${if (grid) "grid" else "list"} ${day.day} ${settings?.key} ${size.width}x${size.height} rows=${visible.size}")
        views.setTextViewText(R.id.widget_status, notice.orEmpty())
        views.setViewVisibility(R.id.widget_status, if (notice != null && visible.isNotEmpty()) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.widget_rows, if (visible.isNotEmpty()) View.VISIBLE else View.GONE)
        val emptyState = if (visible.isEmpty()) state ?: WidgetState.RESIZE else null
        val statusDescription = emptyState?.let { localized.getString(it.title) } ?: notice
        views.setContentDescription(R.id.widget_root, listOfNotNull(city, weekday, date, statusDescription).joinToString(", "))
        views.setWidgetState(localized, emptyState, size.width, size.height - header.height, appearance.theme, preview)
        return views
    }

    private fun calendarHeader(
        context: Context, width: Float, city: String, weekday: String, calendar: Calendar, locale: Locale,
        showLogo: Boolean,
    ): Header? {
        val density = context.resources.displayMetrics.density
        val contentWidth = width - headerHorizontalInsets
        val monthLabel = SimpleDateFormat("MMM", locale).apply { timeZone = zone }.format(calendar.time)
            .trimEnd('.').uppercase(locale)
        val date = textBitmap(context, calendar.get(Calendar.DAY_OF_MONTH).toString(), 29f, contentWidth, fill = false, weight = 700)
        val month = textBitmap(context, monthLabel, 12f, contentWidth, fill = false)
        val year = textBitmap(context, calendar.get(Calendar.YEAR).toString(), 12f, contentWidth, fill = false)
        val dateWidth = (date.width + max(month.width, year.width) + dp(context, 6f)) / density
        val leftWidth = max(measure(context, city, 17f), measure(context, weekday, 12f)) + 2f
        val spareWidth = contentWidth - dateWidth - leftWidth
        if (spareWidth < 0f) return null

        val cityImage = textBitmap(context, city, 17f, leftWidth, fill = false)
        val weekdayImage = textBitmap(context, weekday, 12f, leftWidth, fill = false)
        val cityStackHeight = cityImage.height + weekdayImage.height
        val logoHeight = cityStackHeight * logoHeightRatio / density
        val logoWidth = logoHeight * logoBounds.width() / logoBounds.height()
        val logo = if (showLogo && spareWidth >= logoWidth + 7f) {
            image(context, R.drawable.widget_logo, logoWidth, logoHeight, logoBounds)
        } else null
        val textHeight = max(cityStackHeight, max(date.height, month.height + year.height)) / density
        return Header(cityImage, date, ceil(textHeight) + headerVerticalInsets, logo, weekdayImage, month, year)
    }

    private fun compactHeader(context: Context, width: Float, city: String, date: String, displayedDay: String): Header {
        val density = context.resources.displayMetrics.density
        val contentWidth = width - headerHorizontalInsets
        val cityWidth = measure(context, city, 14f) + 2f
        val dateWidth = measure(context, date, 11f) + 2f
        val showFullDate = cityWidth + dateWidth <= contentWidth
        val dateLabel = if (showFullDate) date
            else "${displayedDay.takeLast(2)}.${displayedDay.substring(5, 7)}."
        val dateImage = textBitmap(context, dateLabel, 11f, if (showFullDate) dateWidth else contentWidth / 2f, fill = false)
        val cityImage = textBitmap(context, city, 14f, contentWidth - dateImage.width / density, fill = false)
        val height = ceil(max(cityImage.height, dateImage.height) / density) + headerVerticalInsets
        return Header(cityImage, dateImage, height)
    }

    private fun fitBody(
        context: Context, width: Float, height: Float, statusHeight: Float, grid: Boolean, rows: List<WidgetPrayer>,
        showPictures: Boolean,
    ): Body {
        val dense = if (grid) width < 300f || height - 16f < 3 * 64f
            else width < 240f || height - 16f < 6 * 39f
        val showIcon = showPictures && (if (grid) width >= 300f else !dense)
        val nameSize = if (grid) { if (dense) 12f else 13f } else if (dense) 14f else 16f
        val timeSize = if (dense) 16f else 21f
        // 24-hour clocks stay on the 23:59 column. Only a wider string grows it.
        val baseline = measure(context, "23:59", timeSize, 700)
        val wider = rows.mapNotNull { it.time }.filterNot { timePattern.matches(it) }
            .maxOfOrNull { measure(context, it, timeSize, 700) }
        val minimumTimeWidth = max(baseline, wider ?: baseline) + 2f
        val nameWidth = if (grid) (width - 27f) / 2f - 16f - (if (showIcon) 33f else 0f)
            else width - 39f - (if (showIcon) 36f else 0f) - minimumTimeWidth
        val blank = Body(dense, showIcon, nameWidth, emptyList(), timeWidth = minimumTimeWidth)
        val primaryRows = rows.filter { it.kind != "midnight" && it.kind != "lastthird" }
        if (rows.isNotEmpty() && nameWidth >= 30f && (!grid || nameWidth >= minimumTimeWidth)) {
            val timeHeight = textHeight(context, "23:59", timeSize, minimumTimeWidth, 700, includePad = true)
            fun rowHeight(nameHeight: Float): Float = when {
                grid && dense -> max(36f, nameHeight + timeHeight)
                grid -> max(40f, nameHeight + timeHeight + 8f)
                dense -> max(26f, max(nameHeight, timeHeight) + 1f)
                else -> max(39f, max(nameHeight, timeHeight) + 11f)
            }
            val heights = rows.associateWith { rowHeight(textHeight(context, it.name, nameSize, nameWidth, 400, includePad = true)) }
            val availableHeight = height - statusHeight - if (dense) 8f else 16f
            fun fits(entries: List<WidgetPrayer>, rowHeight: Float): Boolean {
                val rowCount = if (grid) ceil(entries.size / 2f) else entries.size.toFloat()
                return entries.isNotEmpty() && availableHeight >= rowCount * (rowHeight + if (grid) 1f else 0f)
            }

            if (fits(rows, heights.values.max())) return blank.copy(rows = rows)
            if (fits(primaryRows, primaryRows.maxOfOrNull { heights.getValue(it) } ?: 0f)) return blank.copy(rows = primaryRows)

            // A narrow tile can give the time a full line even when its name has to be ellipsized.
            val oneLineHeight = textHeight(context, "Ag", nameSize, nameWidth, 400, includePad = true)
            if (dense && fits(primaryRows, rowHeight(oneLineHeight))) return blank.copy(rows = primaryRows, nameLines = 1)
        }
        if (!grid || primaryRows.isEmpty()) return blank
        // One home-screen row: name and time share a line, so the stacked 36dp floor can go.
        val inlineTimeSize = 13f
        val inlineNameSize = 12f
        val inlineBaseline = measure(context, "23:59", inlineTimeSize, 700)
        val inlineWider = primaryRows.mapNotNull { it.time }.filterNot { timePattern.matches(it) }
            .maxOfOrNull { measure(context, it, inlineTimeSize, 700) }
        val inlineTimeWidth = max(inlineBaseline, inlineWider ?: inlineBaseline) + 2f
        val inlineNameWidth = (width - 27f) / 2f - 20f - inlineTimeWidth
        if (inlineNameWidth < 24f) return blank
        val line = max(
            textHeight(context, "Ag", inlineNameSize, inlineNameWidth, 400, includePad = true),
            textHeight(context, "23:59", inlineTimeSize, inlineTimeWidth, 700, includePad = true),
        )
        val rowCount = ceil(primaryRows.size / 2f)
        return if (height - statusHeight >= rowCount * (line + 1f))
            Body(true, false, inlineNameWidth, primaryRows, nameLines = 1, timeWidth = inlineTimeWidth, inline = true)
        else blank
    }

    private fun prayerView(
        context: Context, prayer: WidgetPrayer, grid: Boolean, nameWidth: Float, timeWidth: Float,
        dense: Boolean, showIcon: Boolean, nameLines: Int, theme: CountdownTheme, preview: Boolean,
        highlightLabel: String?, highlightColor: CountdownRingColor, inline: Boolean,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, when {
            inline -> R.layout.prayer_widget_tile_inline
            grid -> R.layout.prayer_widget_tile
            else -> R.layout.prayer_widget_list_row
        })
        val panelId = if (grid) R.id.widget_prayer_row else R.id.widget_prayer_content
        views.setInt(panelId, "setBackgroundResource", if (highlightLabel != null) R.drawable.widget_next_prayer_highlight else 0)
        if (highlightLabel != null) {
            val light = highlightColor.highlightTint(context, dark = false)
            val dark = highlightColor.highlightTint(context, dark = true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                tint(context, views, panelId, "setBackgroundTintList", theme, preview, light, dark)
            } else {
                val night = context.applicationContext.resources.configuration.uiMode and
                    Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
                val color = if (theme == CountdownTheme.DARK || theme == CountdownTheme.SYSTEM && night) dark else light
                views.setInt(panelId, "setBackgroundColor", (color and 0x00FFFFFF) or 0x33000000)
            }
        }
        val index = kinds.indexOf(prayer.kind)
        if (!inline) {
            views.setViewVisibility(R.id.widget_prayer_icon, if (showIcon) View.VISIBLE else View.GONE)
            if (showIcon) views.setImageViewBitmap(R.id.widget_prayer_icon, image(context, icons[index], 26f, 27f))
        }
        if (inline) views.setViewPadding(R.id.widget_prayer_row, dp(context, 8f), 0, dp(context, 8f), 0)
        else if (dense) {
            if (grid) views.setViewPadding(R.id.widget_prayer_row, dp(context, 8f), 0, dp(context, 8f), 0)
            else views.setViewPadding(R.id.widget_prayer_content, 0, 0, 0, 0)
        }
        val nameSize = when {
            inline || grid && dense -> 12f
            grid -> 13f
            dense -> 14f
            else -> 16f
        }
        val timeSize = when {
            inline -> 13f
            dense -> 16f
            else -> 21f
        }
        views.setImageViewBitmap(R.id.widget_prayer_name, textBitmap(context, prayer.name, nameSize, nameWidth,
            maxLines = nameLines, weight = 400))
        views.setImageViewBitmap(R.id.widget_prayer_time, textBitmap(context, prayer.time ?: "—", timeSize,
            timeWidth, end = !grid, fill = false, weight = 700))
        views.setContentDescription(R.id.widget_prayer_row,
            listOfNotNull(prayer.name, prayer.time ?: "—", prayer.eventDate, highlightLabel).joinToString(", "))
        for (viewId in listOf(R.id.widget_prayer_name, R.id.widget_prayer_time)) {
            tint(context, views, viewId, "setColorFilter", theme, preview, 0xFF1E2028.toInt(), 0xFFFCFCFF.toInt())
        }
        if (!grid) tint(context, views, R.id.widget_list_divider, "setBackgroundColor", theme, preview, 0x331E2028, 0x33FFFFFF)
        return views
    }

    internal fun tint(
        context: Context, views: RemoteViews, id: Int, method: String, theme: CountdownTheme,
        preview: Boolean, light: Int, dark: Int,
    ) {
        val night = context.applicationContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val fixed = if (theme == CountdownTheme.DARK || theme == CountdownTheme.SYSTEM && night) dark else light
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val adaptive = theme == CountdownTheme.SYSTEM && !preview
            val dayColor = if (adaptive) light else fixed
            val nightColor = if (adaptive) dark else fixed
            if (method == "setBackgroundTintList") {
                views.setColorStateList(id, method, ColorStateList.valueOf(dayColor), ColorStateList.valueOf(nightColor))
            } else views.setColorInt(id, method, dayColor, nightColor)
        } else if (method != "setBackgroundTintList") {
            views.setInt(id, method, fixed)
        }
    }

    private fun dp(context: Context, value: Float): Int =
        (value * context.resources.displayMetrics.density).roundToInt()

    private fun typeface(context: Context, weight: Int = 600): Typeface? =
        HomeWidgetFonts.typeface(context, "Vaktija Sans", weight, false)

    private fun paint(context: Context, size: Float, weight: Int = 600) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = typeface(context, weight)
        textSize = TypedValueCompat.spToPx(size, context.resources.displayMetrics)
    }

    internal fun measure(context: Context, text: String, size: Float, weight: Int = 600): Float =
        paint(context, size, weight).measureText(text) / context.resources.displayMetrics.density

    internal fun textHeight(context: Context, text: String, size: Float, width: Float, weight: Int = 600, includePad: Boolean = false): Float {
        val metrics = context.resources.displayMetrics
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint(context, size, weight), max(1, (width * metrics.density).toInt()))
            .setIncludePad(includePad).setAlignment(Layout.Alignment.ALIGN_NORMAL).build()
        return ceil(layout.height / metrics.density)
    }

    internal fun textBitmap(
        context: Context,
        text: String,
        size: Float,
        width: Float,
        end: Boolean = false,
        maxLines: Int = 1,
        fill: Boolean = true,
        weight: Int = 600,
    ): Bitmap = HomeWidgetFonts.textBitmap(context, typeface(context, weight), text,
        fontSizeSp = size, maxWidthDp = width.coerceAtLeast(1f), maxLines = maxLines,
        textAlign = if (end) TextAlign.End else TextAlign.Start, fillWidth = fill)

    internal fun image(context: Context, resource: Int, width: Float, height: Float, sourceBounds: Rect? = null): Bitmap {
        val density = context.resources.displayMetrics.density
        val source = BitmapFactory.decodeResource(context.resources, resource)
        val target = Bitmap.createBitmap(max(1, (width * density).roundToInt()), max(1, (height * density).roundToInt()), Bitmap.Config.ARGB_8888)
        target.density = context.resources.displayMetrics.densityDpi
        Canvas(target).drawBitmap(source, sourceBounds,
            Rect(0, 0, target.width, target.height), Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        return target
    }

    internal fun readSettings(data: SharedPreferences): WidgetSettings? {
        return try {
            val raw = data.getString(configurationKey, null) ?: return null
            if (raw.length > 4096) return null
            val json = JSONObject(raw)
            val method = if (json.isNull("method")) "setup" else json.getString("method")
            val language = json.getString("language")
            val city = json.getInt("city")
            val key = "$city.$method.$language"
            require(json.getInt("version") == 1 && json.getString("timezone") == "Europe/Sarajevo")
            require(method in listOf("angle", "iz", "setup") && language in listOf("bs", "en"))
            require(city >= 0 && json.getString("key") == key)
            val name = json.getString("cityName")
            require(name.isNotBlank() && name.length <= 100)
            WidgetSettings(key, name, language == "bs", method != "setup")
        } catch (error: Exception) {
            Log.w(tag, "Invalid widget configuration", error)
            null
        }
    }

    internal fun readDay(data: SharedPreferences, settings: WidgetSettings, day: String): WidgetDay? {
        return try {
            val raw = data.getString("vaktija.widgets.day.${settings.key}.$day", null) ?: return null
            if (raw.length > 32768) return null
            val json = JSONObject(raw)
            require(json.getInt("version") == 2 && json.getString("configuration") == settings.key)
            require(datePattern.matches(day) && json.getString("day") == day)
            val values = json.optJSONArray("calendarRows") ?: return null
            require(values.length() in 6..10)
            val rows = (0 until values.length()).map { index ->
                val row = values.getJSONObject(index)
                val kind = row.getString("kind")
                val name = row.getString("name")
                val time = if (row.isNull("time")) null else row.getString("time")
                val nextDay = row.getBoolean("nextDay")
                require(kind in kinds && name.isNotBlank() && name.length <= 80)
                require(time == null || timePattern.matches(time) || twelveHourPattern.matches(time))
                require(!nextDay)
                WidgetPrayer(kind, name, time, nextDay, row.optString("eventDate", day), row.optString("at", ""))
            }
            val weekday = json.getString("weekday")
            val date = json.getString("date")
            val shortDate = json.getString("shortDate")
            require(weekday.length in 1..30 && date.length in 1..80 && shortDate.length in 1..20)
            val complete = json.optBoolean("calendarComplete", false)
            WidgetDay(day, weekday, date, shortDate, rows, complete, json.optString("previousIsha", ""))
        } catch (error: Exception) {
            Log.w(tag, "Invalid widget date $day", error)
            null
        }
    }

    internal fun dayKey(offset: Int, now: Long = System.currentTimeMillis()): String {
        val calendar = Calendar.getInstance(zone).apply {
            timeInMillis = now
            add(Calendar.DATE, offset)
        }
        return SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { timeZone = zone }.format(calendar.time)
    }

    private fun prune(data: SharedPreferences) {
        val earliest = dayKey(-7)
        val editor = data.edit()
        for (key in data.all.keys) {
            if ((key.startsWith("vaktija.widgets.day.") || key.startsWith("vaktija.widgets.failure.")) &&
                key.takeLast(10) < earliest) editor.remove(key)
        }
        editor.apply()
    }
}
