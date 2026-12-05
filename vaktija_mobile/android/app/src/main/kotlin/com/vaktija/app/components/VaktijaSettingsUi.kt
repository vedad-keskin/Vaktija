package com.vaktija.app.components

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.Drawable
import android.graphics.ColorFilter
import android.graphics.PixelFormat
import android.graphics.drawable.StateListDrawable
import android.os.Build
import android.transition.AutoTransition
import android.transition.TransitionManager
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView
import androidx.core.view.ViewCompat
import com.vaktija.app.R
import kotlin.math.roundToInt

/** Native counterparts of the Flutter page heading and settings switch tile. */
internal object VaktijaSettingsUi {
    private fun Context.dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    fun pageHeading(toolbar: LinearLayout, title: TextView, back: View) {
        val context = toolbar.context
        toolbar.removeAllViews()
        toolbar.orientation = LinearLayout.VERTICAL
        toolbar.setPadding(0, 0, 0, 0)
        val row = FrameLayout(context).apply { minimumHeight = context.dp(48) }
        title.apply {
            typeface = Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/cormorant-garamond-600.ttf")
            textSize = 36f
            gravity = Gravity.CENTER
            setTextColor(context.getColor(R.color.vaktija_settings_heading))
            setPadding(context.dp(48), 0, context.dp(48), 0)
            includeFontPadding = false
            ViewCompat.setAccessibilityHeading(this, true)
        }
        row.addView(title, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
        row.addView(back, FrameLayout.LayoutParams(context.dp(48), context.dp(48), Gravity.CENTER_VERTICAL or Gravity.START))
        toolbar.addView(row, LinearLayout.LayoutParams(-1, -2))
        toolbar.addView(HeadingOrnament(context), LinearLayout.LayoutParams(context.dp(140), context.dp(8)).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            topMargin = context.dp(12)
            bottomMargin = context.dp(12)
        })
    }

    fun switchTile(control: Switch, subtitle: TextView? = null, options: View? = null) {
        val context = control.context
        control.apply {
            textSize = 17f
            includeFontPadding = false
            typeface = Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/vaktija-sans-600.ttf")
            minHeight = context.dp(68)
            setPadding(context.dp(12), context.dp(6), context.dp(8), context.dp(6))
            switchPadding = context.dp(12)
            switchMinWidth = context.dp(52)
            splitTrack = false
            thumbTintList = null
            trackTintList = null
            fun shape(color: Int, width: Int, height: Int, border: Int? = null) = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = context.dp(height).toFloat() / 2
                setSize(context.dp(width), context.dp(height))
                setColor(color)
                border?.let { setStroke(context.dp(2), it) }
            }
            // Android slides this 26dp footprint by 26dp. Inset each endpoint by 3dp
            // to match the app's 20dp thumb travel inside a 52dp track.
            fun thumb(color: Int, diameter: Int, offset: Int) = object : Drawable() {
                private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
                override fun getIntrinsicWidth() = context.dp(26)
                override fun getIntrinsicHeight() = context.dp(32)
                override fun draw(canvas: Canvas) {
                    canvas.drawCircle(bounds.exactCenterX() + context.dp(offset), bounds.exactCenterY(), context.dp(diameter) / 2f, paint)
                }
                override fun setAlpha(alpha: Int) { paint.alpha = alpha }
                override fun setColorFilter(filter: ColorFilter?) { paint.colorFilter = filter }
                @Deprecated("Deprecated in Android")
                override fun getOpacity() = PixelFormat.TRANSLUCENT
            }
            val accent = context.obtainStyledAttributes(intArrayOf(android.R.attr.colorAccent)).let {
                try { it.getColor(0, 0) } finally { it.recycle() }
            }
            trackDrawable = StateListDrawable().apply {
                addState(intArrayOf(android.R.attr.state_checked), shape(accent, 52, 32))
                addState(intArrayOf(), shape(context.getColor(R.color.vaktija_switch_off), 52, 32, context.getColor(R.color.vaktija_switch_outline)))
            }
            thumbDrawable = StateListDrawable().apply {
                addState(intArrayOf(android.R.attr.state_checked), thumb(context.getColor(R.color.vaktija_switch_on_thumb), 24, -3))
                addState(intArrayOf(), thumb(context.getColor(R.color.vaktija_switch_outline), 16, 3))
            }
        }
        if (subtitle == null && options == null) return
        val parent = control.parent as LinearLayout
        val position = parent.indexOfChild(control)
        parent.removeView(control)
        val tile = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }
        tile.addView(control, LinearLayout.LayoutParams(-1, -2))
        for (child in listOfNotNull(subtitle, options)) {
            (child.parent as ViewGroup).removeView(child)
            tile.addView(child, LinearLayout.LayoutParams(-1, -2))
        }
        subtitle?.apply {
            textSize = 13f
            setPadding(context.dp(12), 0, context.dp(8), context.dp(6))
        }
        options?.setPadding(context.dp(12), 0, context.dp(8), context.dp(6))
        parent.addView(tile, position, LinearLayout.LayoutParams(-1, -2))
    }

    fun expandableSwitch(root: ViewGroup, control: Switch, options: View, value: Boolean, onChanged: (Boolean) -> Unit) {
        control.isChecked = value
        options.visibility = if (value) View.VISIBLE else View.GONE
        control.setOnCheckedChangeListener { _, checked ->
            onChanged(checked)
            if (Build.VERSION.SDK_INT < 26 || ValueAnimator.areAnimatorsEnabled()) {
                TransitionManager.beginDelayedTransition(root, AutoTransition().apply { duration = 180L })
            }
            options.visibility = if (checked) View.VISIBLE else View.GONE
        }
    }

    private class HeadingOrnament(context: Context) : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        override fun onDraw(canvas: Canvas) {
            val gold = context.getColor(R.color.widget_gold_button)
            val middle = height / 2f
            paint.shader = LinearGradient(0f, middle, width.toFloat(), middle,
                intArrayOf(gold and 0x00ffffff, gold, gold and 0x00ffffff), null, Shader.TileMode.CLAMP)
            paint.strokeWidth = resources.displayMetrics.density
            canvas.drawLine(0f, middle, width.toFloat(), middle, paint)
            paint.shader = null
            canvas.save()
            canvas.rotate(45f, width / 2f, middle)
            val half = context.dp(6) / 2f
            val x = width / 2f
            paint.style = Paint.Style.FILL
            val background = context.obtainStyledAttributes(intArrayOf(android.R.attr.colorBackground))
            paint.color = background.getColor(0, 0)
            background.recycle()
            canvas.drawRect(x - half, middle - half, x + half, middle + half, paint)
            paint.style = Paint.Style.STROKE
            paint.color = gold
            canvas.drawRect(x - half, middle - half, x + half, middle + half, paint)
            paint.style = Paint.Style.FILL
            canvas.restore()
        }
    }
}
