package com.vaktija.app.widgets

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.transition.AutoTransition
import android.transition.TransitionManager
import android.transition.TransitionSet
import android.util.SizeF
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.doOnLayout
import com.vaktija.app.R
import com.vaktija.app.components.VaktijaSettingsControls
import com.vaktija.app.components.VaktijaSettingsUi
import es.antonborri.home_widget.HomeWidgetPlugin
import io.flutter.plugins.sharedpreferences.SHARED_PREFERENCES_NAME
import java.text.NumberFormat
import kotlin.math.roundToInt

class CountdownSettingsActivity : Activity() {
    private val previewHandler = Handler(Looper.getMainLooper())
    private var refreshPreview: Runnable? = null
    private var appliedNightMode: Int? = null
    private var draftAppearance: CountdownAppearance? = null

    override fun attachBaseContext(base: Context) {
        val localized = PrayerWidgetRenderer.countdownContext(base, HomeWidgetPlugin.getData(base))
        val night = appNightMode(base)
        appliedNightMode = night
        super.attachBaseContext(if (night == null) localized else {
            val config = Configuration(localized.resources.configuration)
            config.uiMode = (config.uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
            localized.createConfigurationContext(config)
        })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val manager = AppWidgetManager.getInstance(this)
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val provider = manager.getAppWidgetInfo(id)?.provider
        val draftLayout = if (id == AppWidgetManager.INVALID_APPWIDGET_ID)
            PrayerWidgetLayout.entries.firstOrNull { it.name == intent.getStringExtra(PrayerWidgetGallery.extraLayout) }
            else null
        val draft = draftLayout != null
        val draftSize = draftLayout?.let { PrayerWidgetGallery.previewSize(this, it) }
        val layout = when (provider) {
            ComponentName(this, PrayerCountdownWidget::class.java) -> PrayerWidgetLayout.COUNTDOWN
            ComponentName(this, PrayerListWidget::class.java) -> PrayerWidgetLayout.LIST
            ComponentName(this, PrayerGridWidget::class.java) -> PrayerWidgetLayout.GRID
            else -> draftLayout
        }
        if (layout == null) {
            finish()
            return
        }
        val options = manager.getAppWidgetOptions(id)
        val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        @Suppress("DEPRECATION")
        val sizes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES) else null
        val size = intent.extras?.getSizeF(extraSize)
            ?: draftSize?.size
            ?: (if (landscape) sizes?.maxByOrNull { it.width } else sizes?.minByOrNull { it.width })
            ?: SizeF(
                options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 240).toFloat(),
                options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 240).toFloat(),
            )
        if (!size.width.isFinite() || !size.height.isFinite() || size.width <= 0f || size.height <= 0f) {
            finish()
            return
        }
        val countdown = layout == PrayerWidgetLayout.COUNTDOWN
        val hostScale = draftSize?.hostScale
            ?: options.getFloat("hsResizeRatio", intent.getFloatExtra(extraScale, 1f)).coerceIn(.5f, 2f)
        val data = HomeWidgetPlugin.getData(this)
        @Suppress("DEPRECATION")
        var appearance = (if (draft) savedInstanceState?.getSerializable(PrayerWidgetGallery.extraAppearance)
            as? CountdownAppearance else null) ?: PrayerCountdown.appearance(data, id)
        if (draft) draftAppearance = appearance
        var previewOpacity = appearance.opacity
        var refreshRingSamples: (() -> Unit)? = null

        setContentView(R.layout.prayer_countdown_settings)
        val settingsContent = findViewById<ViewGroup>(R.id.widget_countdown_settings_content)
        for (index in 0 until settingsContent.childCount) {
            val card = settingsContent.getChildAt(index)
            if (card is LinearLayout) VaktijaSettingsControls.sectionCard(card)
        }
        VaktijaSettingsUi.pageHeading(
            findViewById(R.id.widget_countdown_toolbar),
            findViewById(R.id.widget_countdown_settings_title),
            findViewById(R.id.widget_countdown_back),
        )
        val subtitles = mapOf(
            R.id.widget_countdown_show_prayer_time to R.id.widget_countdown_display_size_note,
            R.id.widget_countdown_show_prayer_icon to R.id.widget_timetable_pictures_info,
            R.id.widget_timetable_include_night_times to R.id.widget_timetable_night_times_info,
            R.id.widget_precise_updates to R.id.widget_precise_updates_info,
        )
        val expandedOptions = mapOf(
            R.id.widget_timetable_highlight_current to R.id.widget_timetable_highlight_current_colors,
            R.id.widget_timetable_highlight_next to R.id.widget_timetable_highlight_colors,
        )
        for (switchId in subtitles.keys + expandedOptions.keys + R.id.widget_timetable_show_app_logo) {
            VaktijaSettingsUi.switchTile(
                findViewById(switchId),
                subtitles[switchId]?.let { findViewById(it) },
                expandedOptions[switchId]?.let { findViewById(it) },
            )
        }
        for (id in subtitles.values) VaktijaSettingsControls.footer(findViewById(id))
        for (id in listOf(R.id.widget_countdown_theme_system, R.id.widget_countdown_theme_light,
            R.id.widget_countdown_theme_dark, R.id.widget_countdown_ring_solid, R.id.widget_countdown_ring_time_based)) {
            VaktijaSettingsControls.radioTile(findViewById(id))
        }
        VaktijaSettingsControls.goldButton(findViewById(R.id.widget_add_to_home))
        VaktijaSettingsControls.sliderTile(
            findViewById(R.id.widget_countdown_transparency_label),
            findViewById(R.id.widget_countdown_transparency_value),
            findViewById(R.id.widget_countdown_transparency),
        )
        fun fillColors(group: RadioGroup, selected: CountdownRingColor, pick: (CountdownRingColor) -> Unit) {
            val options = CountdownRingColor.entries.map { color ->
                VaktijaSettingsControls.ColorOption(
                    getString(if (color == CountdownRingColor.SYSTEM) R.string.widget_countdown_ring_auto else color.label),
                    color.resolve(this),
                )
            }
            VaktijaSettingsControls.colorPicker(group, options, CountdownRingColor.entries.indexOf(selected)) {
                pick(CountdownRingColor.entries[it])
            }
        }
        findViewById<View>(R.id.widget_countdown_back).setOnClickListener { finish() }
        findViewById<TextView>(R.id.widget_countdown_settings_title).apply {
            if (draft) setText(when (layout) {
                PrayerWidgetLayout.LIST -> R.string.widget_list_name
                PrayerWidgetLayout.GRID -> R.string.widget_grid_name
                PrayerWidgetLayout.COUNTDOWN -> R.string.widget_countdown_name
            })
        }
        if (draft) findViewById<View>(R.id.widget_add_to_home).apply {
            visibility = View.VISIBLE
            setOnClickListener {
                try {
                    if (PrayerWidgetGallery.pin(this@CountdownSettingsActivity, layout, appearance)) finish()
                    else Toast.makeText(this@CountdownSettingsActivity, R.string.widget_add_manual, Toast.LENGTH_LONG).show()
                } catch (_: Exception) {
                    Toast.makeText(this@CountdownSettingsActivity, R.string.widget_add_failed, Toast.LENGTH_LONG).show()
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            findViewById<View>(R.id.widget_updates_card).visibility = View.VISIBLE
            findViewById<Switch>(R.id.widget_precise_updates).setOnClickListener { view ->
                (view as Switch).isChecked = PrayerCountdown.canSchedulePreciseUpdates(this)
                val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.fromParts("package", packageName, null))
                try {
                    startActivity(intent)
                } catch (_: ActivityNotFoundException) {
                    Toast.makeText(this, R.string.widget_updates_unavailable, Toast.LENGTH_SHORT).show()
                }
            }
        }
        val screen = findViewById<View>(R.id.widget_countdown_screen)
        val body = findViewById<View>(R.id.widget_countdown_settings_body)
        ViewCompat.setOnApplyWindowInsetsListener(screen) { view, windowInsets ->
            val insets = windowInsets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            view.setPadding(insets.left, insets.top, insets.right, if (draft) insets.bottom else 0)
            body.setPadding(0, 0, 0, if (draft) 0 else insets.bottom)
            windowInsets
        }
        ViewCompat.requestApplyInsets(screen)

        val stage = findViewById<FrameLayout>(R.id.widget_countdown_preview)
        var previewRenderer = if (countdown) PrayerWidgetRenderer.countdownPreview(this, data) else null
        fun previewViews(updated: CountdownAppearance) = previewRenderer?.views(size, hostScale, updated, null)
            ?: PrayerWidgetRenderer.timetablePreview(this, data, id, size, hostScale, layout == PrayerWidgetLayout.GRID, updated)
        val preview = previewViews(appearance).apply(this, stage)
        val density = resources.displayMetrics.density
        if (!countdown) {
            stage.layoutParams = stage.layoutParams.apply {
                height = (minOf(size.height * hostScale + 32f, 320f) * density).roundToInt()
            }
        }
        val width = (size.width * density).roundToInt().coerceAtLeast(1)
        val height = (size.height * density).roundToInt().coerceAtLeast(1)
        stage.addView(preview, FrameLayout.LayoutParams(width, height, Gravity.CENTER))
        stage.doOnLayout {
            val padding = 16f * density
            val scale = minOf(hostScale, (stage.width - padding) / width, (stage.height - padding) / height)
                .coerceAtLeast(0f)
            preview.scaleX = scale
            preview.scaleY = scale
        }

        val background = preview.findViewById<View>(if (countdown) R.id.widget_countdown_background else R.id.widget_background)
        val slider = findViewById<SeekBar>(R.id.widget_countdown_transparency)
        val value = findViewById<TextView>(R.id.widget_countdown_transparency_value)
        val percent = NumberFormat.getPercentInstance(resources.configuration.locales[0])
        slider.progress = transparency(appearance.opacity)
        value.text = percent.format(slider.progress / 100.0)

        fun saveAppearance(updated: CountdownAppearance) {
            if (updated == appearance) return
            if (draft) {
                appearance = updated
                draftAppearance = updated
                return
            }
            if (manager.getAppWidgetInfo(id)?.provider != provider) return
            val editor = data.edit()
            PrayerCountdown.writeAppearance(editor, id, updated)
            editor.apply()
            appearance = updated
            PrayerWidgetRenderer.update(this, manager, intArrayOf(id), layout, data)
        }

        slider.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            private var dragging = false

            override fun onProgressChanged(seekBar: SeekBar, progress: Int, fromUser: Boolean) {
                previewOpacity = if (progress == transparency(appearance.opacity)) {
                    appearance.opacity
                } else {
                    ((100 - progress) * 255 / 100f).roundToInt()
                }
                background.alpha = previewOpacity / 255f
                value.text = percent.format(progress / 100.0)
                if (fromUser && !dragging) saveAppearance(appearance.copy(opacity = previewOpacity))
            }

            override fun onStartTrackingTouch(seekBar: SeekBar) {
                dragging = true
            }

            override fun onStopTrackingTouch(seekBar: SeekBar) {
                dragging = false
                saveAppearance(appearance.copy(opacity = previewOpacity))
            }
        })

        val ringModes = findViewById<RadioGroup>(R.id.widget_countdown_ring_modes)
        val colorRow = findViewById<RadioGroup>(R.id.widget_countdown_ring_color_row)
        val timeSamples = findViewById<LinearLayout>(R.id.widget_countdown_ring_time_samples)
        fun showRingOptions(timeBased: Boolean) {
            colorRow.visibility = if (timeBased) View.GONE else View.VISIBLE
            timeSamples.visibility = if (timeBased) View.VISIBLE else View.GONE
        }
        ringModes.check(if (appearance.timeBased) R.id.widget_countdown_ring_time_based else R.id.widget_countdown_ring_solid)
        showRingOptions(appearance.timeBased)

        fun redrawPreview(updated: CountdownAppearance) {
            previewViews(updated.copy(opacity = previewOpacity)).reapply(this, preview)
        }

        fun changeAppearance(updated: CountdownAppearance) {
            if (updated == appearance) return
            redrawPreview(updated)
            saveAppearance(updated)
            refreshRingSamples?.invoke()
            if (!countdown) refreshPreview?.let {
                previewHandler.removeCallbacks(it)
                val at = PrayerWidgetRenderer.nextTimetablePreviewUpdate(data, appearance)
                previewHandler.postDelayed(it, (at - System.currentTimeMillis()).coerceAtLeast(100L))
            }
        }

        fun animateOptions() {
            TransitionManager.beginDelayedTransition(
                settingsContent,
                AutoTransition().apply {
                    duration = 180L
                    setOrdering(TransitionSet.ORDERING_TOGETHER)
                    excludeChildren(stage, true)
                },
            )
        }

        val swatchSize = (28f * density).roundToInt()
        val swatchPadding = (9f * density).roundToInt()
        fun TextView.showRing(label: String, color: CountdownRingColor, progress: Float,
                             thickness: RingThickness = appearance.ringThickness) {
            val bitmap = PrayerCountdown.progressRing(progress, color.resolve(this@CountdownSettingsActivity), swatchSize, thickness)
            val ring = BitmapDrawable(resources, bitmap).apply {
                setBounds(0, 0, swatchSize, swatchSize)
            }
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            textSize = 11f
            text = label
            setTextColor(getColorStateList(R.color.countdown_option_text))
            compoundDrawablePadding = (5f * density).roundToInt()
            setCompoundDrawables(null, ring, null, null)
            setPadding(0, swatchPadding, 0, swatchPadding)
        }

        val themesById = mapOf(
            R.id.widget_countdown_theme_system to CountdownTheme.SYSTEM,
            R.id.widget_countdown_theme_light to CountdownTheme.LIGHT,
            R.id.widget_countdown_theme_dark to CountdownTheme.DARK,
        )
        findViewById<RadioGroup>(R.id.widget_countdown_theme_options).apply {
            check(themesById.entries.first { it.value == appearance.theme }.key)
            setOnCheckedChangeListener { _, checkedId ->
                themesById[checkedId]?.let { changeAppearance(appearance.copy(theme = it)) }
            }
        }

        if (!countdown) {
            findViewById<View>(R.id.widget_countdown_ring_card).visibility = View.GONE
            findViewById<View>(R.id.widget_ring_thickness_card).visibility = View.GONE
            findViewById<View>(R.id.widget_countdown_show_prayer_time).visibility = View.GONE
            findViewById<Switch>(R.id.widget_countdown_show_prayer_icon).apply {
                isChecked = appearance.showPrayerIcon
                setText(R.string.widget_timetable_show_pictures)
                setOnCheckedChangeListener { _, checked -> changeAppearance(appearance.copy(showPrayerIcon = checked)) }
            }
            findViewById<Switch>(R.id.widget_timetable_include_night_times).apply {
                visibility = View.VISIBLE
                isChecked = appearance.includeNightTimes
                setOnCheckedChangeListener { _, checked -> changeAppearance(appearance.copy(includeNightTimes = checked)) }
            }
            findViewById<Switch>(R.id.widget_timetable_show_app_logo).apply {
                visibility = View.VISIBLE
                isChecked = appearance.showAppLogo
                setOnCheckedChangeListener { _, checked -> changeAppearance(appearance.copy(showAppLogo = checked)) }
            }
            val currentColors = findViewById<RadioGroup>(R.id.widget_timetable_highlight_current_colors)
            val nextColors = findViewById<RadioGroup>(R.id.widget_timetable_highlight_colors)
            findViewById<Switch>(R.id.widget_timetable_highlight_current).apply {
                visibility = View.VISIBLE
                VaktijaSettingsUi.expandableSwitch(
                    settingsContent, this, currentColors, appearance.highlightCurrent,
                ) { checked ->
                    changeAppearance(appearance.copy(highlightCurrent = checked))
                }
            }
            findViewById<Switch>(R.id.widget_timetable_highlight_next).apply {
                visibility = View.VISIBLE
                VaktijaSettingsUi.expandableSwitch(
                    settingsContent, this, nextColors, appearance.highlightNext,
                ) { checked ->
                    changeAppearance(appearance.copy(highlightNext = checked))
                }
            }
            fillColors(currentColors, appearance.highlightCurrentColor) { changeAppearance(appearance.copy(highlightCurrentColor = it)) }
            fillColors(nextColors, appearance.highlightNextColor) { changeAppearance(appearance.copy(highlightNextColor = it)) }
            findViewById<View>(R.id.widget_timetable_night_times_info).visibility = View.VISIBLE
            findViewById<View>(R.id.widget_timetable_pictures_info).visibility = View.VISIBLE
            refreshPreview = object : Runnable {
                override fun run() {
                    redrawPreview(appearance)
                    val at = PrayerWidgetRenderer.nextTimetablePreviewUpdate(data, appearance)
                    previewHandler.postDelayed(this, (at - System.currentTimeMillis()).coerceAtLeast(100L))
                }
            }
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
            return
        }

        ringModes.setOnCheckedChangeListener { _, checkedId ->
            val timeBased = checkedId == R.id.widget_countdown_ring_time_based
            changeAppearance(appearance.copy(timeBased = timeBased))
            animateOptions()
            showRingOptions(timeBased)
        }
        fillColors(colorRow, appearance.color) { changeAppearance(appearance.copy(color = it)) }
        for (minutes in listOf(20, 10, 3)) {
            val sample = TextView(this).apply {
                val color = PrayerCountdown.timeColor(minutes * PrayerCountdown.minute)
                val label = getString(R.string.widget_countdown_minutes, minutes)
                // Draw each example as a snapshot of a 30-minute countdown.
                showRing(label, color, 1f - minutes / 30f)
                contentDescription = getString(R.string.widget_countdown_ring_sample, label, getString(color.label))
            }
            timeSamples.addView(sample, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f))
        }
        val thicknessRow = findViewById<RadioGroup>(R.id.widget_ring_thickness)
        for (choice in RingThickness.entries) {
            val option = RadioButton(this).apply {
                this.id = View.generateViewId()
                isSaveEnabled = false
                buttonDrawable = null
                setBackgroundResource(R.drawable.countdown_ring_swatch_selection)
                isChecked = appearance.ringThickness == choice
                setOnClickListener { changeAppearance(appearance.copy(ringThickness = choice)) }
            }
            thicknessRow.addView(option, RadioGroup.LayoutParams(0, -1, 1f))
        }
        refreshRingSamples = {
            for ((index, minutes) in listOf(20, 10, 3).withIndex()) {
                val sample = timeSamples.getChildAt(index) as TextView
                sample.showRing(sample.text.toString(), PrayerCountdown.timeColor(minutes * PrayerCountdown.minute), 1f - minutes / 30f)
            }
            val color = if (appearance.timeBased) {
                PrayerCountdown.timeColor((previewRenderer?.nextPrayer ?: (System.currentTimeMillis() + 20 * PrayerCountdown.minute)) - System.currentTimeMillis())
            } else appearance.color
            for ((index, choice) in RingThickness.entries.withIndex()) {
                (thicknessRow.getChildAt(index) as TextView).showRing(getString(choice.label), color, .75f, choice)
            }
        }
        refreshRingSamples.invoke()

        if (!PrayerCountdown.isWide(size, hostScale)) {
            findViewById<View>(R.id.widget_countdown_display_size_note).visibility = View.VISIBLE
        }
        findViewById<TextView>(R.id.widget_timetable_pictures_info).apply {
            setText(R.string.widget_countdown_picture_size_note)
            visibility = View.VISIBLE
        }
        findViewById<Switch>(R.id.widget_countdown_show_prayer_time).apply {
            isChecked = appearance.showPrayerTime
            setOnCheckedChangeListener { _, checked -> changeAppearance(appearance.copy(showPrayerTime = checked)) }
        }
        findViewById<Switch>(R.id.widget_countdown_show_prayer_icon).apply {
            isChecked = appearance.showPrayerIcon
            setOnCheckedChangeListener { _, checked -> changeAppearance(appearance.copy(showPrayerIcon = checked)) }
        }

        refreshPreview = object : Runnable {
            override fun run() {
                previewRenderer = PrayerWidgetRenderer.countdownPreview(this@CountdownSettingsActivity, data)
                redrawPreview(appearance)
                refreshRingSamples?.invoke()
                previewRenderer?.nextMinute?.let {
                    previewHandler.postDelayed(this, (it - System.currentTimeMillis()).coerceAtLeast(100L))
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (appNightMode(this) != appliedNightMode) {
            recreate()
            return
        }
        if (refreshPreview == null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            findViewById<Switch>(R.id.widget_precise_updates).isChecked = PrayerCountdown.canSchedulePreciseUpdates(this)
        }
        PrayerWidgetRenderer.refreshInstalled(applicationContext)
        refreshPreview?.run()
    }

    override fun onPause() {
        refreshPreview?.let(previewHandler::removeCallbacks)
        super.onPause()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        draftAppearance?.let { outState.putSerializable(PrayerWidgetGallery.extraAppearance, it) }
        super.onSaveInstanceState(outState)
    }

    private fun transparency(opacity: Int) = ((255 - opacity) * 100 / 255f).roundToInt()

    // Read the same legacy SharedPreferences value that Vaktija uses for its theme.
    private fun appNightMode(context: Context): Int? = when (
        context.getSharedPreferences(SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE).getString("flutter.theme", null)
    ) {
        "light" -> Configuration.UI_MODE_NIGHT_NO
        "dark" -> Configuration.UI_MODE_NIGHT_YES
        else -> null
    }

    internal companion object {
        private const val extraSize = "countdown_size"
        private const val extraScale = "countdown_scale"
        fun intent(context: Context, id: Int, size: SizeF, hostScale: Float): PendingIntent {
            val intent = Intent(context, CountdownSettingsActivity::class.java)
                // Each launcher size needs its own PendingIntent so the preview can use the tapped layout.
                .setData(Uri.parse("vaktija://countdown-settings/${size.width}/${size.height}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                .putExtra(extraScale, hostScale)
                .putExtras(Bundle().apply { putSizeF(extraSize, size) })
            return PendingIntent.getActivity(context, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}
