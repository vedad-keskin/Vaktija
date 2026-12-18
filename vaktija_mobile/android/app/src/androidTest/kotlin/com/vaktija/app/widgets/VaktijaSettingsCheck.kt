package com.vaktija.app.widgets

import android.content.Context
import android.content.res.Configuration
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView
import com.vaktija.app.R
import com.vaktija.app.components.VaktijaSettingsUi
import com.vaktija.app.components.VaktijaSettingsControls
import kotlin.math.abs
import kotlin.math.roundToInt

internal object VaktijaSettingsCheck {
    fun checkMarkerInteraction(instrumentation: android.app.Instrumentation) {
        val context = instrumentation.targetContext
        val preferences = context.getSharedPreferences(io.flutter.plugins.sharedpreferences.SHARED_PREFERENCES_NAME, Context.MODE_PRIVATE)
        val data = es.antonborri.home_widget.HomeWidgetPlugin.getData(context)
        val oldTheme = preferences.getString("flutter.theme", null)
        val oldConfiguration = data.getString("vaktija.widgets.configuration", null)
        data.edit().putString("vaktija.widgets.configuration", org.json.JSONObject().put("version", 1)
            .put("key", "77.iz.bs").put("city", 77).put("cityName", "Sarajevo").put("language", "bs")
            .put("method", "iz").put("timezone", "Europe/Sarajevo").toString()).commit()
        try {
            for (theme in listOf("light", "dark")) {
                preferences.edit().putString("flutter.theme", theme).commit()
                val activity = instrumentation.startActivitySync(android.content.Intent(context, CountdownSettingsActivity::class.java)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                    .putExtra(PrayerWidgetGallery.extraLayout, "COUNTDOWN")) as CountdownSettingsActivity
                try {
                    instrumentation.waitForIdleSync()
                    fun capture(state: String) {
                        instrumentation.waitForIdleSync()
                        instrumentation.runOnMainSync {
                            val section = activity.findViewById<View>(R.id.widget_countdown_markers_card)
                            for (id in listOf(R.id.widget_countdown_sunrise_enabled, R.id.widget_countdown_midnight_enabled)) {
                                activity.findViewById<View>(id).jumpDrawablesToCurrentState()
                            }
                            val padding = (16 * activity.resources.displayMetrics.density).roundToInt()
                            val bitmap = android.graphics.Bitmap.createBitmap(section.width + 2 * padding,
                                section.height + 2 * padding, android.graphics.Bitmap.Config.ARGB_8888)
                            val canvas = android.graphics.Canvas(bitmap)
                            val background = activity.obtainStyledAttributes(intArrayOf(android.R.attr.colorBackground))
                            canvas.drawColor(background.getColor(0, 0))
                            background.recycle()
                            canvas.translate(padding.toFloat(), padding.toFloat())
                            section.draw(canvas)
                            java.io.File(context.getExternalFilesDir(null), "countdown-controls-$theme-${activity.resources.configuration.fontScale}-$state.png").outputStream().use {
                                bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
                            }
                            bitmap.recycle()
                        }
                    }
                    fun state(): CountdownAppearance {
                        val bundle = android.os.Bundle()
                        instrumentation.callActivityOnSaveInstanceState(activity, bundle)
                        @Suppress("DEPRECATION")
                        return bundle.getSerializable(PrayerWidgetGallery.extraAppearance) as CountdownAppearance
                    }
                    capture("on")
                    instrumentation.runOnMainSync {
                        val sunrise = activity.findViewById<Switch>(R.id.widget_countdown_sunrise_enabled)
                        val midnight = activity.findViewById<Switch>(R.id.widget_countdown_midnight_enabled)
                        val section = activity.findViewById<ViewGroup>(R.id.widget_countdown_markers_card)
                        check((section.getChildAt(1) as ViewGroup).childCount == 2) { "Only two switches should be shown" }
                        check(sunrise.isChecked && midnight.isChecked)
                        check(state().sunrise && state().midnight)
                        sunrise.performClick()
                        check(!state().sunrise && state().midnight)
                        check(sunrise.text == activity.getString(R.string.widget_countdown_sunrise))
                        sunrise.performClick()
                        check(state().sunrise && state().midnight)
                        midnight.performClick()
                        check(state().sunrise && !state().midnight)
                        check(midnight.text == activity.getString(R.string.widget_countdown_midnight))
                        sunrise.performClick()
                        check(!state().sunrise && !state().midnight)
                    }
                    capture("off")
                } finally {
                    instrumentation.runOnMainSync { activity.finish() }
                }
            }
        } finally {
            preferences.edit().putString("flutter.theme", oldTheme).commit()
            data.edit().putString("vaktija.widgets.configuration", oldConfiguration).commit()
        }
    }

    fun run(target: Context) {
        for (night in listOf(Configuration.UI_MODE_NIGHT_NO, Configuration.UI_MODE_NIGHT_YES)) {
            val configuration = Configuration(target.resources.configuration).apply {
                uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
                fontScale = 2f
            }
            val context = ContextThemeWrapper(target.createConfigurationContext(configuration), R.style.CountdownSettingsTheme)
            val root = LayoutInflater.from(context).inflate(R.layout.prayer_countdown_settings, null) as ViewGroup
            val title = root.findViewById<TextView>(R.id.widget_countdown_settings_title)
            VaktijaSettingsUi.pageHeading(
                root.findViewById(R.id.widget_countdown_toolbar),
                title,
                root.findViewById(R.id.widget_countdown_back),
            )
            val titlePixels = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 36f, context.resources.displayMetrics)
            check(abs(title.textSize - titlePixels) < .01f)
            val card = root.findViewById<LinearLayout>(R.id.widget_countdown_display_card)
            check(card.background != null && card.paddingLeft == (16 * context.resources.displayMetrics.density).roundToInt())
            val heading = card.getChildAt(0)
            VaktijaSettingsControls.sectionCard(card)
            val section = root.findViewById<LinearLayout>(R.id.widget_countdown_display_card)
            check(section.getChildAt(0) === heading && section.getChildAt(1) === card)
            check(heading.parent !== card && section.background == null)
            check(card.paddingTop == card.paddingBottom - (6 * context.resources.displayMetrics.density).roundToInt())
            val control = root.findViewById<Switch>(R.id.widget_timetable_highlight_current)
            val options = root.findViewById<View>(R.id.widget_timetable_highlight_current_colors)
            VaktijaSettingsUi.switchTile(control, options = options)
            check(!control.includeFontPadding)
            check(control.parent === options.parent)
            check(control.trackDrawable != null && control.thumbDrawable != null)
            var selected = false
            VaktijaSettingsUi.expandableSwitch(
                root.findViewById(R.id.widget_countdown_settings_content),
                control, options, false,
            ) { selected = it }
            check(options.visibility == View.GONE)
            control.performClick()
            check(selected && options.visibility == View.VISIBLE)
            control.performClick()
            check(!selected && options.visibility == View.GONE)
            val pictures = root.findViewById<Switch>(R.id.widget_countdown_show_prayer_icon)
            val subtitle = root.findViewById<TextView>(R.id.widget_timetable_pictures_info)
            VaktijaSettingsUi.switchTile(pictures, subtitle)
            check(pictures.parent === subtitle.parent)
            check((subtitle.parent as LinearLayout).childCount == 2)
            VaktijaSettingsControls.footer(subtitle)
            val label = root.findViewById<TextView>(R.id.widget_countdown_transparency_label)
            val value = root.findViewById<TextView>(R.id.widget_countdown_transparency_value)
            val slider = root.findViewById<android.widget.SeekBar>(R.id.widget_countdown_transparency)
            VaktijaSettingsControls.sliderTile(label, value, slider)
            check(label.labelFor == slider.id)
            check((label.parent as View).minimumHeight == (56 * context.resources.displayMetrics.density).roundToInt())
            val radio = root.findViewById<android.widget.RadioButton>(R.id.widget_countdown_theme_system)
            VaktijaSettingsControls.radioTile(radio, "Follows your device theme")
            check(radio.text.contains("Follows your device theme"))
            check(radio.minHeight == (label.parent as View).minimumHeight)
            VaktijaSettingsControls.goldButton(root.findViewById(R.id.widget_add_to_home))
            var picked = -1
            VaktijaSettingsControls.colorPicker(options as android.widget.RadioGroup,
                List(5) { VaktijaSettingsControls.ColorOption("Color $it", android.graphics.Color.BLUE) }, 1,
            ) { picked = it }
            check(options.childCount == 5)
            check((options.getChildAt(1) as android.widget.RadioButton).isChecked)
            options.getChildAt(3).performClick()
            check(picked == 3 && (options.getChildAt(3) as android.widget.RadioButton).isChecked)
            val pickerWidth = (300 * context.resources.displayMetrics.density).roundToInt()
            options.measure(View.MeasureSpec.makeMeasureSpec(pickerWidth, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            options.layout(0, 0, pickerWidth, options.measuredHeight)
            val cellWidth = (pickerWidth - options.paddingLeft - options.paddingRight) / 5f
            for (index in 0..4) check(abs(options.getChildAt(index).width - cellWidth) <= 1)
            check(options.getChildAt(0).left == options.paddingLeft)
            check(options.getChildAt(4).right == pickerWidth - options.paddingRight)
            check(options.paddingTop == options.paddingBottom)
            check(options.height == (0 until options.childCount).maxOf { options.getChildAt(it).bottom } + options.paddingBottom) {
                "Swatch rows must not reserve extra baseline space below their options"
            }
            for (cardId in listOf(R.id.widget_checkmark_color_card, R.id.widget_countdown_ring_card, R.id.widget_ring_thickness_card)) {
                val swatchCard = root.findViewById<LinearLayout>(cardId)
                VaktijaSettingsControls.sectionCard(swatchCard)
                check(swatchCard.paddingTop == swatchCard.paddingBottom)
            }
            for (rowId in listOf(R.id.widget_checkmark_colors, R.id.widget_countdown_ring_color_row, R.id.widget_ring_thickness)) {
                val row = root.findViewById<View>(rowId)
                val margins = row.layoutParams as LinearLayout.LayoutParams
                check(margins.topMargin == margins.bottomMargin)
            }
            control.visibility = View.VISIBLE
            control.measure(View.MeasureSpec.makeMeasureSpec((320 * context.resources.displayMetrics.density).roundToInt(), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            control.layout(0, 0, control.measuredWidth, control.measuredHeight)
            val bitmap = android.graphics.Bitmap.createBitmap(control.width, control.height, android.graphics.Bitmap.Config.ARGB_8888)
            control.draw(android.graphics.Canvas(bitmap))
            check(abs(control.trackDrawable.bounds.width() / context.resources.displayMetrics.density - 52f) < 1f) { "Switch track must stay 52dp wide" }
            bitmap.recycle()
        }
    }
}
