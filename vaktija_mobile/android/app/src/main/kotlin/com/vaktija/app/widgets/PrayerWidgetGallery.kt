package com.vaktija.app.widgets

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.FrameLayout
import android.widget.RemoteViews
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.UUID
import kotlin.math.roundToInt

internal object PrayerWidgetGallery {
    const val extraLayout = "widget_layout"
    const val extraAppearance = "widget_appearance"

    fun provider(context: Context, layout: PrayerWidgetLayout) = ComponentName(context, when (layout) {
        PrayerWidgetLayout.LIST -> PrayerListWidget::class.java
        PrayerWidgetLayout.GRID -> PrayerGridWidget::class.java
        PrayerWidgetLayout.COUNTDOWN -> PrayerCountdownWidget::class.java
        PrayerWidgetLayout.FASTING -> FastingCountdownWidget::class.java
        PrayerWidgetLayout.OCCASION -> OccasionCountdownWidget::class.java
        PrayerWidgetLayout.CHECKLIST -> PrayerChecklistWidget::class.java
    })

    data class PreviewSize(val size: SizeF, val hostScale: Float)

    @Suppress("DEPRECATION")
    fun previewSize(context: Context, layout: PrayerWidgetLayout): PreviewSize {
        val manager = AppWidgetManager.getInstance(context)
        // Prefer the most recently added copy: older copies may have been resized.
        for (id in manager.getAppWidgetIds(provider(context, layout)).reversed()) {
            val options = manager.getAppWidgetOptions(id)
            val landscape = context.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
            val sizes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES) else null
            val size = (if (landscape) sizes?.maxByOrNull { it.width } else sizes?.minByOrNull { it.width })
                ?: SizeF(
                    options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).toFloat(),
                    options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).toFloat(),
                )
            val scale = options.getFloat("hsResizeRatio", 1f)
            if (size.width.isFinite() && size.height.isFinite() && size.width > 0 && size.height > 0 && scale.isFinite())
                return PreviewSize(size, scale.coerceIn(.5f, 2f))
        }
        // ponytail: launchers expose exact bounds only after placement; use the declared cell proportions until then.
        return PreviewSize(when (layout) {
            PrayerWidgetLayout.LIST -> SizeF(300f, 340f)
            PrayerWidgetLayout.GRID -> SizeF(400f, 220f)
            PrayerWidgetLayout.CHECKLIST -> SizeF(360f, 190f)
            PrayerWidgetLayout.COUNTDOWN, PrayerWidgetLayout.FASTING, PrayerWidgetLayout.OCCASION -> SizeF(300f, 96f)
        }, 1f)
    }

    fun preview(context: Context, layout: PrayerWidgetLayout, appearance: CountdownAppearance, pin: Boolean = false): RemoteViews {
        val data = HomeWidgetPlugin.getData(context)
        val (size, scale) = previewSize(context, layout)
        val views = if (layout == PrayerWidgetLayout.CHECKLIST) {
            PrayerChecklist.prepare(context, data).views(size, scale, appearance, null)
        } else if (layout == PrayerWidgetLayout.OCCASION) {
            OccasionCountdown.preview(context, data, appearance).views(size, scale, appearance, null)
        } else if (layout.countdown) {
            PrayerWidgetRenderer.countdownPreview(context, data, layout == PrayerWidgetLayout.FASTING, appearance).views(size, scale, appearance, null)
        } else {
            PrayerWidgetRenderer.timetablePreview(context, data, -1, size, scale,
                layout == PrayerWidgetLayout.GRID, appearance)
        }
        // The launcher chooses the pin host bounds; scale the complete design as one image.
        return if (pin && layout.countdown) {
            RemoteViews(context.packageName, R.layout.prayer_countdown_preview).apply {
                setImageViewBitmap(R.id.widget_countdown_preview_image, bitmap(context, views, size))
                setContentDescription(R.id.widget_countdown_preview_image, context.getString(
                    when (layout) {
                        PrayerWidgetLayout.OCCASION -> R.string.widget_occasion_name
                        PrayerWidgetLayout.FASTING -> R.string.widget_fasting_name
                        else -> R.string.widget_countdown_name
                    }))
            }
        } else views
    }

    private fun bitmap(context: Context, views: RemoteViews, size: SizeF): Bitmap {
        val density = context.resources.displayMetrics.density
        val width = (size.width * density).roundToInt().coerceAtLeast(1)
        val height = (size.height * density).roundToInt().coerceAtLeast(1)
        val view = views.apply(context, FrameLayout(context))
        view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, width, height)
        return Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
            view.draw(Canvas(it))
        }
    }

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "previews" -> {
                    val data = HomeWidgetPlugin.getData(activity)
                    val context = PrayerWidgetRenderer.countdownContext(activity, data)
                    val appearance = PrayerCountdown.appearance(data, -1)
                    result.success(PrayerWidgetLayout.entries.associate { layout ->
                        val size = previewSize(context, layout).size
                        val bitmap = bitmap(context, preview(context, layout, appearance), size)
                        val bytes = ByteArrayOutputStream().use {
                            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                            it.toByteArray()
                        }
                        bitmap.recycle()
                        layout.name to bytes
                    })
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("widget_gallery", error.message, null)
        }
    }

    fun canPin(context: Context) = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        AppWidgetManager.getInstance(context).isRequestPinAppWidgetSupported

    fun pin(context: Context, layout: PrayerWidgetLayout, appearance: CountdownAppearance): Boolean {
        if (!canPin(context)) return false
        // Each request carries its own snapshot; cancelling never changes existing widgets.
        val callback = Intent(context, PrayerWidgetPinReceiver::class.java)
            .setAction("${context.packageName}.PIN_WIDGET.${UUID.randomUUID()}")
            .putExtra(extraLayout, layout.name)
            .putExtra(extraAppearance, if (layout == PrayerWidgetLayout.OCCASION)
                OccasionCountdown.resolve(HomeWidgetPlugin.getData(context), appearance) else appearance)
        val flags = PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_CANCEL_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val pending = PendingIntent.getBroadcast(context, 0, callback, flags)
        val extras = Bundle().apply {
            putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW, preview(context, layout, appearance, pin = true))
        }
        return AppWidgetManager.getInstance(context).requestPinAppWidget(provider(context, layout), extras, pending)
    }
}

class PrayerWidgetPinReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val layout = PrayerWidgetLayout.entries.firstOrNull {
            it.name == intent.getStringExtra(PrayerWidgetGallery.extraLayout)
        } ?: return
        val appearance = intent.getSerializableExtra(PrayerWidgetGallery.extraAppearance) as? CountdownAppearance ?: return
        val manager = AppWidgetManager.getInstance(context)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID ||
            manager.getAppWidgetInfo(id)?.provider != PrayerWidgetGallery.provider(context, layout)) return
        val data = HomeWidgetPlugin.getData(context)
        val editor = data.edit()
        PrayerCountdown.writeAppearance(editor, id, appearance)
        editor.apply()
        PrayerWidgetRenderer.update(context, manager, intArrayOf(id), layout, data)
    }
}
