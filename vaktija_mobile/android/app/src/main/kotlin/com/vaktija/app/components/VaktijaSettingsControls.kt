package com.vaktija.app.components

import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.SpannableString
import android.text.Spanned
import android.text.style.AbsoluteSizeSpan
import android.text.style.MetricAffectingSpan
import android.text.TextPaint
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import com.vaktija.app.R
import kotlin.math.roundToInt

/** Shared native controls using the same typography and dimensions as the app. */
internal object VaktijaSettingsControls {
    private fun View.dp(value: Float) = (value * resources.displayMetrics.density).roundToInt()

    private fun text(view: TextView, size: Float, weight: Int = 400) {
        view.textSize = size
        view.typeface = Typeface.createFromAsset(view.context.assets, "flutter_assets/assets/fonts/vaktija-sans-$weight.ttf")
        view.includeFontPadding = false
    }

    fun footer(view: TextView) {
        text(view, 11f)
        view.setTextColor(view.context.getColor(R.color.vaktija_settings_muted))
        val metrics = view.paint.fontMetricsInt
        view.setLineSpacing(view.textSize * 1.5f - (metrics.bottom - metrics.top), 1f)
    }

    fun radioTile(view: RadioButton, subtitle: String? = null) {
        text(view, 17f, 600)
        view.minHeight = view.dp(56f)
        view.minimumHeight = view.dp(56f)
        view.setPadding(view.dp(12f), view.dp(6f), view.dp(8f), view.dp(6f))
        if (subtitle != null) {
            val title = view.text.toString()
            view.text = SpannableString("$title\n$subtitle").apply {
                setSpan(AbsoluteSizeSpan(13, true), title.length + 1, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                val font = Typeface.createFromAsset(view.context.assets, "flutter_assets/assets/fonts/vaktija-sans-400.ttf")
                setSpan(object : MetricAffectingSpan() {
                    override fun updateMeasureState(paint: TextPaint) { paint.typeface = font }
                    override fun updateDrawState(paint: TextPaint) { paint.typeface = font }
                }, title.length + 1, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
    }

    /** Keep the heading and card together when a layout-specific section is hidden. */
    fun sectionCard(card: LinearLayout) {
        val heading = card.getChildAt(0) as TextView
        val parent = card.parent as LinearLayout
        val position = parent.indexOfChild(card)
        val section = LinearLayout(card.context).apply {
            id = card.id
            visibility = card.visibility
            orientation = LinearLayout.VERTICAL
        }
        card.id = View.NO_ID
        card.visibility = View.VISIBLE
        parent.removeView(card)
        card.removeView(heading)
        // A switch row is 12dp taller than a radio row. Align their first labels.
        val topPadding = card.paddingBottom - if (card.getChildAt(0) is Switch) card.dp(6f) else 0
        card.setPadding(card.paddingLeft, topPadding, card.paddingRight, card.paddingBottom)
        text(heading, 11f, 700)
        section.addView(heading, LinearLayout.LayoutParams(-1, -2))
        section.addView(card, LinearLayout.LayoutParams(-1, -2).apply { topMargin = card.dp(8f) })
        parent.addView(section, position, LinearLayout.LayoutParams(-1, -2).apply { topMargin = card.dp(24f) })
    }

    fun sliderTile(label: TextView, value: TextView, slider: SeekBar) {
        text(label, 17f, 600)
        text(value, 13f)
        (label.parent as LinearLayout).apply {
            setPadding(label.dp(12f), 0, label.dp(8f), 0)
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = label.dp(56f)
            layoutParams = (layoutParams as LinearLayout.LayoutParams).apply { topMargin = 0 }
        }
        slider.minimumHeight = slider.dp(48f)
        slider.setPadding(slider.dp(12f), 0, slider.dp(8f), 0)
        label.labelFor = slider.id
    }

    fun goldButton(view: Button) {
        text(view, 13f, 700)
        view.isAllCaps = false
        view.letterSpacing = 1f / 13f
        view.minHeight = view.dp(48f)
        view.setPadding(view.dp(18f), view.dp(8f), view.dp(18f), view.dp(8f))
    }

    data class ColorOption(val label: String, val color: Int)

    fun colorPicker(group: RadioGroup, options: List<ColorOption>, selectedIndex: Int, onPick: (Int) -> Unit) {
        require(options.size == 5 && selectedIndex in options.indices)
        group.removeAllViews()
        group.isBaselineAligned = false
        group.setPadding(group.dp(12f), 0, group.dp(8f), 0)
        for ((index, option) in options.withIndex()) {
            group.addView(RadioButton(group.context).apply {
                id = View.generateViewId()
                isSaveEnabled = false
                buttonDrawable = null
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                text(this, 11f)
                text = option.label
                contentDescription = option.label
                minHeight = dp(48f)
                setTextColor(context.getColorStateList(R.color.countdown_option_text))
                compoundDrawablePadding = dp(5f)
                val ring = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(0)
                    setStroke(dp(28f * .24f), option.color)
                    setBounds(0, 0, dp(28f), dp(28f))
                }
                setCompoundDrawables(null, ring, null, null)
                setPadding(dp(2f), dp(9f), dp(2f), dp(9f))
                setBackgroundResource(R.drawable.countdown_ring_swatch_selection)
                isChecked = index == selectedIndex
                setOnClickListener { onPick(index) }
            }, RadioGroup.LayoutParams(0, -2, 1f))
        }
    }
}
