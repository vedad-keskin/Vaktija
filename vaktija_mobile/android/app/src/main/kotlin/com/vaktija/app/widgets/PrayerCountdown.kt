package com.vaktija.app.widgets

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.util.Log
import android.util.SizeF
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.RemoteViews
import androidx.core.graphics.ColorUtils
import com.vaktija.app.MainActivity
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetScheduler
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

internal enum class CountdownRingColor(val label: Int, val rgb: Int?) {
    SYSTEM(R.string.widget_countdown_ring_system, null),
    BLUE(R.string.widget_countdown_ring_blue, 0xFF377AFF.toInt()),
    GREEN(R.string.widget_countdown_ring_green, 0xFF38B879.toInt()),
    AMBER(R.string.widget_countdown_ring_amber, 0xFFFFB02E.toInt()),
    RED(R.string.widget_countdown_ring_red, 0xFFF45159.toInt());

    fun resolve(context: Context): Int = rgb ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        context.getColor(android.R.color.system_accent1_400)
    } else {
        Color.rgb(55, 122, 255)
    }

    fun highlightTint(context: Context, dark: Boolean): Int {
        if (this == GREEN) return if (dark) 0xFF45B985.toInt() else 0xFF256047.toInt()
        return ColorUtils.blendARGB(resolve(context), if (dark) Color.WHITE else Color.BLACK,
            if (dark) .08f else .35f)
    }
}

internal enum class CountdownTheme { SYSTEM, LIGHT, DARK }
internal enum class RingThickness(val label: Int, val ratio: Float) {
    SLIM(R.string.widget_ring_slim, .14f),
    STANDARD(R.string.widget_ring_standard, .24f),
    BOLD(R.string.widget_ring_bold, .32f),
}

internal data class CountdownAppearance(
    val opacity: Int,
    val color: CountdownRingColor,
    val timeBased: Boolean,
    val showPrayerTime: Boolean,
    val showPrayerIcon: Boolean,
    val theme: CountdownTheme,
    val includeNightTimes: Boolean,
    val showAppLogo: Boolean,
    val highlightNext: Boolean,
    val highlightCurrent: Boolean,
    val highlightNextColor: CountdownRingColor,
    val highlightCurrentColor: CountdownRingColor,
    val ringThickness: RingThickness = RingThickness.STANDARD,
    val sehurReminders: Int = 0,
    val iftarReminders: Int = 0,
    val occasion: String = "ramadan",
    val occasionStart: String? = null,
    val occasionId: String? = null,
    val occasionAutomatic: Boolean = false,
    val occasionReminders: Set<String> = emptySet(),
    val checkmarkColor: CountdownRingColor = color,
    val sunrise: Boolean = true,
    val midnight: Boolean = true,
) : java.io.Serializable

internal object PrayerCountdown {
    private const val defaultOpacity = 162
    const val minute = 60_000L
    private const val wideWidth = 190f
    private const val referenceHeight = 71.73333f
    private const val settingsGap = 18f
    private val prayerTitles = mapOf(
        "fajr" to R.string.widget_countdown_fajr,
        "dhuhr" to R.string.widget_countdown_dhuhr,
        "asr" to R.string.widget_countdown_asr,
        "maghrib" to R.string.widget_countdown_maghrib,
        "isha" to R.string.widget_countdown_isha,
    )
    private val fastingTitles = mapOf("fajr" to R.string.widget_sehur, "maghrib" to R.string.widget_iftar)
    private val utcTimestamp = Regex("""\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(?:\d{3})?Z""")

    private data class Prayer(val kind: String, val at: Long, val time: String, val name: String)

    private data class Palette(
        val panel: Int,
        val title: Int,
        val ink: Int,
        val panelDrawable: Int,
        val gearDrawable: Int,
    )

    private val lightPalette = Palette(
        0xFFF7F7FC.toInt(), 0xFF4B4E59.toInt(), 0xFF1E2028.toInt(),
        R.drawable.widget_countdown_panel_light, R.drawable.widget_countdown_gear_background_light,
    )
    private val darkPalette = Palette(
        Color.BLACK, 0xA6FCFCFF.toInt(), 0xFFFCFCFF.toInt(),
        R.drawable.widget_countdown_panel, R.drawable.widget_countdown_gear_background,
    )

    class Render(
        val nextPrayer: Long?,
        val nextMinute: Long?,
        val views: (SizeF, Float, CountdownAppearance, Int?) -> RemoteViews,
    )

    private fun opacityKey(id: Int) = "vaktija.widgets.countdown.opacity.$id"
    private fun colorKey(id: Int) = "vaktija.widgets.countdown.color.$id"
    private fun checkmarkColorKey(id: Int) = "vaktija.widgets.checklist.checkmarkColor.$id"
    // Carry existing Segmented selections over to Time-based.
    private fun timeBasedKey(id: Int) = "vaktija.widgets.countdown.segmented.$id"
    private fun prayerTimeKey(id: Int) = "vaktija.widgets.countdown.showPrayerTime.$id"
    private fun prayerIconKey(id: Int) = "vaktija.widgets.countdown.showPrayerIcon.$id"
    private fun themeKey(id: Int) = "vaktija.widgets.countdown.theme.$id"
    private fun nightTimesKey(id: Int) = "vaktija.widgets.timetable.includeNightTimes.$id"
    private fun appLogoKey(id: Int) = "vaktija.widgets.timetable.showAppLogo.$id"
    private fun highlightKey(id: Int) = "vaktija.widgets.timetable.highlightNext.$id"
    private fun highlightCurrentKey(id: Int) = "vaktija.widgets.timetable.highlightCurrent.$id"
    private fun highlightColorKey(id: Int) = "vaktija.widgets.timetable.highlightColor.$id"
    private fun highlightCurrentColorKey(id: Int) = "vaktija.widgets.timetable.highlightCurrentColor.$id"
    private fun thicknessKey(id: Int) = "vaktija.widgets.countdown.thickness.$id"
    private fun sunriseKey(id: Int) = "vaktija.widgets.countdown.sunrise.$id"
    private fun midnightKey(id: Int) = "vaktija.widgets.countdown.midnight.$id"

    fun isWide(size: SizeF, hostScale: Float) = size.width * hostScale >= wideWidth

    fun appearance(data: SharedPreferences, id: Int): CountdownAppearance {
        val color = data.getString(colorKey(id), null)
        val checkmarkColor = data.getString(checkmarkColorKey(id), color)
        val theme = data.getString(themeKey(id), null)
        val highlightNextColor = data.getString(highlightColorKey(id), null)
        val highlightCurrentColor = data.getString(highlightCurrentColorKey(id), null)
        return CountdownAppearance(
            opacity = data.getInt(opacityKey(id), defaultOpacity).coerceIn(0, 255),
            color = CountdownRingColor.entries.firstOrNull { it.name == color } ?: CountdownRingColor.SYSTEM,
            checkmarkColor = CountdownRingColor.entries.firstOrNull { it.name == checkmarkColor } ?: CountdownRingColor.SYSTEM,
            timeBased = data.getBoolean(timeBasedKey(id), false),
            showPrayerTime = data.getBoolean(prayerTimeKey(id), false),
            showPrayerIcon = data.getBoolean(prayerIconKey(id), true),
            theme = CountdownTheme.entries.firstOrNull { it.name == theme } ?: CountdownTheme.SYSTEM,
            includeNightTimes = data.getBoolean(nightTimesKey(id), true),
            showAppLogo = data.getBoolean(appLogoKey(id), true),
            highlightNext = data.getBoolean(highlightKey(id), false),
            highlightCurrent = data.getBoolean(highlightCurrentKey(id), false),
            highlightNextColor = CountdownRingColor.entries.firstOrNull { it.name == highlightNextColor } ?: CountdownRingColor.GREEN,
            highlightCurrentColor = CountdownRingColor.entries.firstOrNull { it.name == highlightCurrentColor } ?: CountdownRingColor.BLUE,
            ringThickness = RingThickness.entries.firstOrNull { it.name == data.getString(thicknessKey(id), null) } ?: RingThickness.STANDARD,
            sunrise = data.getString(sunriseKey(id), null) != "OFF",
            midnight = data.getString(midnightKey(id), null) != "OFF",
            sehurReminders = data.getInt("vaktija.widgets.fasting.sehur.$id", 0) and 7,
            iftarReminders = data.getInt("vaktija.widgets.fasting.iftar.$id", 0) and 7,
            occasion = data.getString("vaktija.widgets.occasion.choice.$id", "ramadan") ?: "ramadan",
            occasionStart = data.getString("vaktija.widgets.occasion.start.$id", null),
            occasionId = data.getString("vaktija.widgets.occasion.id.$id", null),
            occasionAutomatic = data.getBoolean("vaktija.widgets.occasion.automatic.$id", false),
            occasionReminders = data.getStringSet("vaktija.widgets.occasion.reminders.$id", emptySet())!!.filter {
                val target = it.removePrefix("calendar.").substringBeforeLast('.')
                val reminder = it.substringAfterLast('.')
                it.startsWith("calendar.") && target in OccasionCountdown.choices &&
                    (reminder in listOf("dayBefore", "onDate") || reminder == "atMaghrib" && target.startsWith("qadr."))
            }.map { it.replaceFirst(".atMaghrib", ".onDate") }.toSet(),
        )
    }

    fun writeAppearance(editor: SharedPreferences.Editor, id: Int, appearance: CountdownAppearance) {
        editor.putInt(opacityKey(id), appearance.opacity)
            .putString(colorKey(id), appearance.color.name)
            .putString(checkmarkColorKey(id), appearance.checkmarkColor.name)
            .putBoolean(timeBasedKey(id), appearance.timeBased)
            .putBoolean(prayerTimeKey(id), appearance.showPrayerTime)
            .putBoolean(prayerIconKey(id), appearance.showPrayerIcon)
            .putString(themeKey(id), appearance.theme.name)
            .putBoolean(nightTimesKey(id), appearance.includeNightTimes)
            .putBoolean(appLogoKey(id), appearance.showAppLogo)
            .putBoolean(highlightKey(id), appearance.highlightNext)
            .putBoolean(highlightCurrentKey(id), appearance.highlightCurrent)
            .putString(highlightColorKey(id), appearance.highlightNextColor.name)
            .putString(highlightCurrentColorKey(id), appearance.highlightCurrentColor.name)
            .putString(thicknessKey(id), appearance.ringThickness.name)
            .putString(sunriseKey(id), if (appearance.sunrise) "TIME" else "OFF")
            .putString(midnightKey(id), if (appearance.midnight) "TIME" else "OFF")
            .putInt("vaktija.widgets.fasting.sehur.$id", appearance.sehurReminders)
            .putInt("vaktija.widgets.fasting.iftar.$id", appearance.iftarReminders)
            .putString("vaktija.widgets.occasion.choice.$id", appearance.occasion)
            .putString("vaktija.widgets.occasion.start.$id", appearance.occasionStart)
            .putString("vaktija.widgets.occasion.id.$id", appearance.occasionId)
            .putBoolean("vaktija.widgets.occasion.automatic.$id", appearance.occasionAutomatic)
            .putStringSet("vaktija.widgets.occasion.reminders.$id", appearance.occasionReminders.toSet())
            .remove("vaktija.widgets.occasion.tomorrow.$id")
    }

    fun removeAppearance(editor: SharedPreferences.Editor, id: Int) {
        editor.remove(opacityKey(id))
            .remove(colorKey(id))
            .remove(checkmarkColorKey(id))
            .remove(timeBasedKey(id))
            .remove(prayerTimeKey(id))
            .remove(prayerIconKey(id))
            .remove(themeKey(id))
            .remove(nightTimesKey(id))
            .remove(appLogoKey(id))
            .remove(highlightKey(id))
            .remove(highlightCurrentKey(id))
            .remove(highlightColorKey(id))
            .remove(highlightCurrentColorKey(id))
            .remove(thicknessKey(id))
            .remove(sunriseKey(id))
            .remove(midnightKey(id))
            .remove("vaktija.widgets.fasting.sehur.$id")
            .remove("vaktija.widgets.fasting.iftar.$id")
            .remove("vaktija.widgets.occasion.choice.$id")
            .remove("vaktija.widgets.occasion.start.$id")
            .remove("vaktija.widgets.occasion.id.$id")
            .remove("vaktija.widgets.occasion.automatic.$id")
            .remove("vaktija.widgets.occasion.reminders.$id")
            .remove("vaktija.widgets.occasion.tomorrow.$id")
    }

    private fun RemoteViews.setPalette(context: Context, theme: CountdownTheme, preview: Boolean) {
        val fixed = when (theme) {
            CountdownTheme.LIGHT -> lightPalette
            CountdownTheme.DARK -> darkPalette
            CountdownTheme.SYSTEM -> {
                val night = context.applicationContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
                if (night == Configuration.UI_MODE_NIGHT_YES) darkPalette else lightPalette
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Launcher widgets resolve System colors in the host. The preview may be inside a Vaktija theme override.
            val adaptive = theme == CountdownTheme.SYSTEM && !preview
            val day = if (adaptive) lightPalette else fixed
            val night = if (adaptive) darkPalette else fixed
            setColorStateList(R.id.widget_countdown_background, "setBackgroundTintList",
                ColorStateList.valueOf(day.panel), ColorStateList.valueOf(night.panel))
            setColorStateList(R.id.widget_countdown_gear, "setBackgroundTintList",
                ColorStateList.valueOf(day.ink), ColorStateList.valueOf(night.ink))
            setColorInt(R.id.widget_countdown_gear, "setColorFilter", day.ink, night.ink)
            setColorInt(R.id.widget_countdown_title, "setTextColor", day.title, night.title)
            setColorInt(R.id.widget_countdown_timer, "setTextColor", day.ink, night.ink)
        } else {
            setInt(R.id.widget_countdown_background, "setBackgroundResource", fixed.panelDrawable)
            setInt(R.id.widget_countdown_gear, "setBackgroundResource", fixed.gearDrawable)
            setInt(R.id.widget_countdown_gear, "setColorFilter", fixed.ink)
            setTextColor(R.id.widget_countdown_title, fixed.title)
            setTextColor(R.id.widget_countdown_timer, fixed.ink)
        }
    }

    fun localizedContext(context: Context, settings: WidgetSettings?): Context {
        if (settings == null) return context
        val localized = Configuration(context.resources.configuration)
        localized.setLocale(Locale.forLanguageTag(if (settings.bosnian) "bs" else "en"))
        return context.createConfigurationContext(localized)
    }

    fun prepare(
        context: Context, settings: WidgetSettings?, now: Long,
        yesterday: List<WidgetPrayer>?, today: List<WidgetPrayer>?, tomorrow: List<WidgetPrayer>?,
        previousIsha: String?, prayerIcon: (String) -> Int, fasting: Boolean = false,
        occasion: OccasionCountdown.Display? = null, occasionMode: Boolean = false,
        sunrise: Boolean = false, midnight: Boolean = false,
    ): Render {
        val parser = timestampParser()
        val titles = if (fasting) fastingTitles else prayerTitles + buildMap {
            if (sunrise) put("sunrise", R.string.widget_countdown_sunrise)
            if (midnight) put("midnight", R.string.widget_countdown_midnight)
        }
        val currentDay = prayers(today, parser, titles.keys)
        val next = currentDay?.firstOrNull { it.at > now }
            ?: currentDay?.let { prayers(tomorrow, parser, titles.keys)?.firstOrNull { it.at > now } }
        val starts = currentDay?.lastOrNull { it.at <= now }?.at
            ?: prayers(yesterday, parser, titles.keys)?.lastOrNull { it.at <= now }?.at
            ?: if (fasting) null else parseTime(previousIsha, parser)?.takeIf { it <= now }
        val localized = localizedContext(context, settings)
        val resources = localized.resources
        val remaining = next?.let { it.at - now } ?: 0L
        val progress = if (next != null && starts != null && starts < next.at) {
            ((now - starts).toFloat() / (next.at - starts)).coerceIn(0f, 1f)
        } else 0f
        val accent = CountdownRingColor.SYSTEM.resolve(context)
        val rings = mutableMapOf<Pair<Int, RingThickness>, Bitmap>()
        val timerText = if (occasionMode) occasion?.text else next?.let { remainingText(resources, remaining) }
        val iconResource = if (occasionMode) occasion?.icon else next?.let { prayerIcon(it.kind) }
        val icon = iconResource?.let {
            val source = BitmapFactory.decodeResource(context.resources, it)
            // All five prayer PNGs share these transparent margins.
            Bitmap.createBitmap(source, 15, 8, 126, 144)
        }
        val soon = if (remaining in 1..(5 * minute)) resources.getString(R.string.widget_countdown_soon) else null
        val prayerTitle = if (occasionMode) occasion?.title.orEmpty() else next?.let { if (it.kind == "dhuhr") it.name else resources.getString(titles.getValue(it.kind)) }.orEmpty()
        val metrics = resources.displayMetrics
        val countdownPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            val family = Typeface.create("sec", Typeface.NORMAL)
            typeface = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) Typeface.create(family, 500, false) else family
        }
        val labelPaint = Paint(countdownPaint)
        countdownPaint.fontFeatureSettings = "tnum"

        fun views(size: SizeF, hostScale: Float, appearance: CountdownAppearance, id: Int?) = RemoteViews(
            context.packageName, R.layout.prayer_widget_countdown,
        ).apply {
            val wide = isWide(size, hostScale)
            val live = if (occasionMode) occasion != null else next != null
            val centerText = wide && live
            val showIcon = centerText && appearance.showPrayerIcon
            val shownTime = next?.time?.takeIf { wide && appearance.showPrayerTime }
            val title = shownTime?.let { resources.getString(R.string.widget_countdown_title_with_time, prayerTitle, it) }
                ?: prayerTitle
            val textGravity = Gravity.TOP or (if (centerText) Gravity.CENTER_HORIZONTAL else Gravity.START)
            // Measured reference is 156.8 x 71.733 dp. Samsung Home scales third-party widgets.
            val panelHeight = minOf(size.height, referenceHeight / hostScale)
            val unit = panelHeight / referenceHeight
            val inset = (size.height - panelHeight) / 2f
            // ponytail: pre-Android 12 image slots stay fixed; use size-specific layouts for full legacy resize fidelity.
            val imageWidth = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 60.8f * unit else 60.8f
            val settingsWidth = if (occasionMode) {
                48f / hostScale
            } else if (!live && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                48f / hostScale
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                maxOf(imageWidth, 48f / hostScale) + settingsGap / hostScale
            } else imageWidth + settingsGap
            val imageInset = ((imageWidth - 60.8f * unit) / 2f * metrics.density).roundToInt().coerceAtLeast(0)
            val iconHeight = 52.8f * unit
            val iconWidth = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                icon?.let { iconHeight * it.width / it.height + 8f * unit } ?: 0f
            } else 54.2f
            val gapPx = (8f * unit * metrics.density).roundToInt()
            val insetPx = (inset * metrics.density).roundToInt()
            setViewPadding(R.id.widget_countdown_root, 0, insetPx, 0, insetPx)
            setPalette(context, appearance.theme, preview = id == null)
            setFloat(R.id.widget_countdown_background, "setAlpha", appearance.opacity / 255f)
            val startPadding = if (!live) 0f else (if (centerText) 8.53333f else 21.33333f) * unit
            val endPadding = if (live) 8.53333f * unit else 0f
            setViewPadding(R.id.widget_countdown_panel, (startPadding * metrics.density).roundToInt(), 0,
                (endPadding * metrics.density).roundToInt(), 0)
            setViewPadding(R.id.widget_countdown_progress, imageInset + gapPx, imageInset, imageInset, imageInset)
            setViewPadding(R.id.widget_countdown_icon, 0, 0, gapPx, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val gearSize = (if (occasionMode) 30f else 26f) / hostScale
                val gearInset = (if (occasionMode) 4f else 5f) / hostScale
                val gearInsetPx = (gearInset * metrics.density).roundToInt()
                val gearTop = if (occasionMode) ((panelHeight - gearSize) / 2f).coerceAtLeast(0f)
                    else ((panelHeight - iconHeight) / 2f - gearInset).coerceAtLeast(0f)
                setViewPadding(R.id.widget_countdown_gear, gearInsetPx, gearInsetPx, gearInsetPx, gearInsetPx)
                setViewLayoutWidth(R.id.widget_countdown_gear, gearSize, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutHeight(R.id.widget_countdown_gear, gearSize, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutMargin(R.id.widget_countdown_gear, RemoteViews.MARGIN_TOP, gearTop, TypedValue.COMPLEX_UNIT_DIP)
                if (occasionMode) setViewLayoutMargin(R.id.widget_countdown_gear, RemoteViews.MARGIN_LEFT,
                    (settingsWidth - gearSize) / 2f, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutWidth(R.id.widget_countdown_settings, settingsWidth, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutWidth(R.id.widget_countdown_progress, imageWidth, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutWidth(R.id.widget_countdown_icon, iconWidth, TypedValue.COMPLEX_UNIT_DIP)
                setViewLayoutHeight(R.id.widget_countdown_icon, iconHeight, TypedValue.COMPLEX_UNIT_DIP)
            }
            val textWidth = size.width - startPadding - endPadding -
                settingsWidth - (if (showIcon) iconWidth else 0f)
            val textWidthPx = ((textWidth - 1f) * metrics.density).coerceAtLeast(1f)
            val unitPx = unit * metrics.density

            fun fitText(paint: Paint, text: String, sizeSp: Float, lineHeightDp: Float) {
                paint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sizeSp * unit, metrics)
                val font = paint.fontMetrics
                paint.textSize *= minOf(1f, textWidthPx / paint.measureText(text),
                    lineHeightDp * unitPx / (font.descent - font.ascent))
            }

            fun setLine(id: Int, text: String, paint: Paint, baselineDp: Float) {
                setInt(id, "setGravity", textGravity)
                setTextViewText(id, text)
                setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_PX, paint.textSize)
                val top = ((baselineDp * unitPx).roundToInt() + paint.fontMetricsInt.ascent).coerceAtLeast(0)
                setViewPadding(id, 0, top, 0, 0)
            }

            val compactness = if (timerText != null) {
                fitText(countdownPaint, timerText, 23.5f, 32.5f)
                // The reference's 23.5sp and 16.5sp timers have different line spacing.
                ((23.5f - countdownPaint.textSize / unitPx) / 7f).coerceIn(0f, 1f)
            } else 0f
            if (id != null) {
                setOnClickPendingIntent(R.id.widget_countdown_root, HomeWidgetLaunchIntent.getActivity(
                    context, MainActivity::class.java, Uri.parse("vaktija://widgets/prayers"),
                ))
                setOnClickPendingIntent(R.id.widget_countdown_settings,
                    CountdownSettingsActivity.intent(context, id, size, hostScale))
                setContentDescription(R.id.widget_countdown_settings,
                    resources.getString(R.string.widget_countdown_settings))
            }
            val liveVisibility = if (live) View.VISIBLE else View.GONE
            setViewVisibility(R.id.widget_countdown_icon, if (showIcon) View.VISIBLE else View.GONE)
            setViewVisibility(R.id.widget_countdown_title, liveVisibility)
            setViewVisibility(R.id.widget_countdown_timer, liveVisibility)
            setViewVisibility(R.id.widget_countdown_progress, if (occasionMode) View.GONE else liveVisibility)
            val state = if (live) null else if (settings?.ready == true) WidgetState.UNAVAILABLE else WidgetState.SETUP
            setContentDescription(R.id.widget_countdown_root, state?.let { resources.getString(it.title) })
            setWidgetState(localized, state, textWidth, panelHeight, appearance.theme, preview = id == null, allowStack = false)
            if (live && timerText != null) {
                val dateTitle = occasion?.date?.takeIf { occasionMode && wide && appearance.showPrayerTime }
                    ?.let { resources.getString(R.string.widget_countdown_title_with_time, title, it) }
                labelPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f * unit, metrics)
                val visibleTitle = dateTitle?.takeIf { labelPaint.measureText(it) <= textWidthPx } ?: title
                fitText(labelPaint, visibleTitle, 12f, 16.3f)
                setLine(R.id.widget_countdown_title, visibleTitle, labelPaint, 24.8f + 5.6f * compactness)
                if (showIcon) setImageViewBitmap(R.id.widget_countdown_icon, icon)
                setLine(R.id.widget_countdown_timer, timerText, countdownPaint, 51.7f - 2.7f * compactness)
                if (!occasionMode) {
                    val color = if (appearance.timeBased) timeColor(remaining) else appearance.color
                    val rgb = color.rgb ?: accent
                    setImageViewBitmap(R.id.widget_countdown_progress, rings.getOrPut(rgb to appearance.ringThickness) {
                        progressRing(progress, rgb, thickness = appearance.ringThickness)
                    })
                }
                val announcement = if (occasionMode) listOfNotNull(prayerTitle,
                    occasion?.date?.takeIf { appearance.showPrayerTime }, timerText).joinToString(", ")
                    else listOfNotNull(prayerTitle, shownTime, soon).joinToString(", ")
                setContentDescription(R.id.widget_countdown_title, announcement)
            }
        }

        val nextMinute = next?.let { it.at - ((remaining - 1) / minute) * minute }
        return Render(if (occasionMode) occasion?.nextUpdate else next?.at,
            if (occasionMode) null else nextMinute, ::views)
    }

    fun update(
        context: Context, manager: AppWidgetManager, ids: IntArray, data: SharedPreferences, render: Render,
        provider: Class<*> = PrayerCountdownWidget::class.java,
        schedule: Boolean = true,
        renderFor: ((Int) -> Render)? = null,
    ) {
        val renders = ids.associateWith { renderFor?.invoke(it) ?: render }
        for (id in ids) {
            try {
                val render = renders.getValue(id)
                val options = manager.getAppWidgetOptions(id)
                val hostScale = options.getFloat("hsResizeRatio", 1f).coerceIn(0.5f, 2f)
                val appearance = appearance(data, id)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    @Suppress("DEPRECATION")
                    val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                    if (!sizes.isNullOrEmpty()) {
                        manager.updateAppWidget(id, RemoteViews(sizes.distinct().associateWith {
                            render.views(it, hostScale, appearance, id)
                        }))
                        continue
                    }
                }
                val landscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
                val widthKey = if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH
                val heightKey = if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
                val size = SizeF(options.getInt(widthKey, 144).toFloat(), options.getInt(heightKey, 56).toFloat())
                manager.updateAppWidget(id, render.views(size, hostScale, appearance, id))
            } catch (error: Exception) {
                Log.e("PrayerCountdown", "Could not render widget $id", error)
            }
        }

        if (!schedule) return
        // Prayer transitions may wake the device. Minute updates share one non-waking alarm.
        HomeWidgetScheduler.schedule(context, provider.name, renders.values.mapNotNull { it.nextPrayer }.distinct())
        // If rendering crossed the prayer boundary, refresh as soon as the alarm can run.
        val visualUpdate = renders.values.mapNotNull { rendering -> rendering.nextMinute?.takeIf {
            it != rendering.nextPrayer || it <= System.currentTimeMillis()
        } }.minOrNull()
        scheduleVisualUpdate(context, visualUpdate, provider)
    }

    fun cancelVisualUpdate(context: Context, provider: Class<*> = PrayerCountdownWidget::class.java) = scheduleVisualUpdate(context, null, provider)

    fun canSchedulePreciseUpdates(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            context.getSystemService(AlarmManager::class.java)?.canScheduleExactAlarms() == true

    private fun scheduleVisualUpdate(context: Context, at: Long?, provider: Class<*>) {
        val component = ComponentName(context, provider)
        val intent = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setComponent(component)
        val flags = if (at == null) PendingIntent.FLAG_NO_CREATE else PendingIntent.FLAG_UPDATE_CURRENT
        if (at != null) {
            val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(component)
            if (ids.isEmpty()) return
            intent.putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        val update = PendingIntent.getBroadcast(context, 0, intent, flags or PendingIntent.FLAG_IMMUTABLE) ?: return
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        if (at == null) {
            alarms.cancel(update)
            return
        }
        if (canSchedulePreciseUpdates(context)) {
            try {
                alarms.setExact(AlarmManager.RTC, at, update)
                return
            } catch (error: SecurityException) {
                Log.w("PrayerCountdown", "Exact alarm access changed before scheduling", error)
            }
        }
        alarms.set(AlarmManager.RTC, at, update)
    }

    private fun prayers(rows: List<WidgetPrayer>?, parser: SimpleDateFormat, kinds: Set<String>): List<Prayer>? {
        val events = rows.orEmpty().mapNotNull { row ->
            if (row.kind !in kinds || row.time == null) return@mapNotNull null
            val at = parseTime(row.timestamp, parser) ?: return@mapNotNull null
            Prayer(row.kind, at, row.time, row.name)
        }
        // A civil day can contain zero or two midpoints as the night crosses 00:00.
        if (!events.map { it.kind }.toSet().containsAll(kinds - "midnight")) return null
        return events.distinctBy { it.kind to it.at }.sortedBy { it.at }
    }

    fun timestampParser() = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT).apply {
        isLenient = false
        timeZone = TimeZone.getTimeZone("UTC")
    }

    fun parseTime(timestamp: String?, parser: SimpleDateFormat): Long? {
        if (timestamp == null || !utcTimestamp.matches(timestamp)) return null
        return parser.parse(timestamp.take(23) + "Z", ParsePosition(0))?.time
    }

    private fun remainingText(resources: Resources, remaining: Long): String {
        val minutes = (remaining + minute - 1) / minute
        val hours = minutes / 60
        if (hours == 0L) return resources.getString(R.string.widget_countdown_minutes, minutes)
        return resources.getString(R.string.widget_countdown_hours_compact, hours, minutes % 60)
    }

    fun timeColor(remaining: Long): CountdownRingColor = when {
        remaining <= 5 * minute -> CountdownRingColor.RED
        remaining <= 15 * minute -> CountdownRingColor.AMBER
        else -> CountdownRingColor.BLUE
    }

    fun progressRing(progress: Float, color: Int, diameter: Int = 200, thickness: RingThickness = RingThickness.STANDARD): Bitmap {
        val bitmap = Bitmap.createBitmap(diameter, diameter, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = diameter * thickness.ratio
            strokeCap = Paint.Cap.BUTT
            this.color = color
            alpha = 64
        }
        val center = diameter / 2f
        val inset = paint.strokeWidth / 2f
        canvas.drawCircle(center, center, center - inset, paint)
        if (progress > 0f) {
            paint.alpha = 255
            canvas.drawArc(inset, inset, diameter - inset, diameter - inset, -90f, 360f * progress, false, paint)
        }
        return bitmap
    }
}
