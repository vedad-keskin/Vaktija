package com.vaktija.app.widgets

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.vaktija.app.MainActivity
import com.vaktija.app.R
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.Calendar
import java.util.TimeZone

class PrayerTimetableNotification : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // The dismissal callback reposts from cached data; no permanent service is needed.
        update(context)
    }

    companion object {
        private const val channelId = "prayer_timetable"
        private const val notificationId = 21001
        private const val refreshAction = "app.vaktija.TIMETABLE_NOTIFICATION"
        private const val dismissedAction = "app.vaktija.TIMETABLE_DISMISSED"
        private const val enabledKey = "vaktija.notification.enabled"
        private const val dayKey = "vaktija.notification.day"

        internal fun enabled(context: Context) =
            HomeWidgetPlugin.getData(context).getBoolean(enabledKey, false)

        internal fun update(context: Context) {
            try {
                render(context)
            } catch (error: Exception) {
                Log.e("PrayerNotification", "Could not update timetable notification", error)
            }
        }

        private fun render(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (!enabled(context)) {
                manager.cancel(notificationId)
                schedule(context, null)
                return
            }
            val data = HomeWidgetPlugin.getData(context)
            val settings = PrayerWidgetRenderer.readSettings(data)
            val localized = PrayerCountdown.localizedContext(context, settings)
            val resources = localized.resources
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                manager.createNotificationChannel(NotificationChannel(
                    channelId, resources.getString(R.string.notification_timetable_channel),
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                })
            }
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled() ||
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                manager.getNotificationChannel(channelId)?.importance == NotificationManager.IMPORTANCE_NONE) {
                manager.cancel(notificationId)
                schedule(context, null)
                return
            }

            val now = System.currentTimeMillis()
            val todayKey = PrayerWidgetRenderer.dayKey(0, now)
            val today = settings?.takeIf { it.ready }?.let {
                PrayerWidgetRenderer.readDay(data, it, todayKey)
            }
            val tomorrow = settings?.takeIf { it.ready }?.let {
                PrayerWidgetRenderer.readDay(data, it, PrayerWidgetRenderer.dayKey(1, now))
            }
            val parser = PrayerCountdown.timestampParser()
            val nextPrayer = today?.takeIf { it.complete }?.let {
                PrayerWidgetRenderer.nextHighlightedPrayer(it.rows + tomorrow?.rows.orEmpty(), now)
            }
            val next = nextPrayer?.let { prayer ->
                PrayerCountdown.parseTime(prayer.timestamp, parser)?.let { prayer to it }
            }
            val title = next?.first?.name ?: resources.getString(R.string.notification_timetable_unavailable)
            val tomorrowLabel = if (next != null && next.first in tomorrow?.rows.orEmpty())
                resources.getString(R.string.notification_timetable_tomorrow) else ""
            val nextLabel = listOf(resources.getString(R.string.notification_timetable_next),
                next?.first?.time.orEmpty(), tomorrowLabel).filter { it.isNotEmpty() }.joinToString(" · ")

            fun summary(layout: Int) = RemoteViews(context.packageName, layout).apply {
                setTextViewText(R.id.notification_next_label, nextLabel)
                setTextViewText(R.id.notification_next_name, title)
                setContentDescription(R.id.notification_next_name, "$nextLabel, $title")
                setTextViewText(R.id.notification_remaining, resources.getString(R.string.notification_timetable_remaining))
                setViewVisibility(R.id.notification_countdown, if (next == null) View.GONE else View.VISIBLE)
                if (next != null) {
                    setChronometer(R.id.notification_timer, SystemClock.elapsedRealtime() + next.second - now, null, true)
                    setChronometerCountDown(R.id.notification_timer, true)
                }
            }

            val expanded = summary(R.layout.prayer_notification_expanded)
            expanded.setTextViewText(R.id.notification_date,
                today?.let { "${it.weekday} · ${it.shortDate}" }
                    ?: resources.getString(R.string.notification_timetable_open))
            expanded.removeAllViews(R.id.notification_grid)
            val rows = today?.rows.orEmpty().filter { it.kind !in listOf("midnight", "lastthird") }
            val dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
            val accent = if (dark) Color.rgb(166, 211, 188) else Color.rgb(37, 96, 71)
            for (pair in rows.chunked(2)) {
                val row = RemoteViews(context.packageName, R.layout.prayer_notification_pair)
                for ((index, prayer) in pair.withIndex()) {
                    val nameId = if (index == 0) R.id.notification_left_name else R.id.notification_right_name
                    val timeId = if (index == 0) R.id.notification_left_time else R.id.notification_right_time
                    row.setTextViewText(nameId, prayer.name)
                    row.setTextViewText(timeId, prayer.time ?: "—")
                    if (prayer == next?.first) {
                        row.setTextColor(nameId, accent)
                        row.setTextColor(timeId, accent)
                    }
                    row.setContentDescription(nameId, listOfNotNull(prayer.name, prayer.time,
                        if (prayer == next?.first) resources.getString(R.string.notification_timetable_next) else null,
                    ).joinToString(", "))
                }
                expanded.addView(R.id.notification_grid, row)
            }
            val tap = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java,
                Uri.parse("vaktija://widgets/prayers"))
            val dismissed = PendingIntent.getBroadcast(context, 0,
                Intent(context, PrayerTimetableNotification::class.java).setAction(dismissedAction),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val notification = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.drawable.ic_prayer_notification)
                .setContentTitle(title)
                .setContentText(nextLabel)
                .setSubText(settings?.city)
                .setShowWhen(false)
                .setContentIntent(tap)
                .setDeleteIntent(dismissed)
                .setOngoing(true)
                .setAutoCancel(false)
                .setSilent(true)
                .setOnlyAlertOnce(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            if (resources.configuration.fontScale > 1.3f) {
                // System text layout keeps the next time readable at accessibility font sizes.
                notification.setContentTitle(listOfNotNull(title, next?.first?.time).joinToString(" · "))
                    .setStyle(NotificationCompat.BigTextStyle().bigText(rows.joinToString("\n") {
                        "${it.name}  ${it.time ?: "—"}"
                    }.ifEmpty { resources.getString(R.string.notification_timetable_open) }))
                    .setShowWhen(next != null)
                    .setWhen(next?.second ?: now)
                    .setUsesChronometer(next != null)
                    .setChronometerCountDown(true)
            } else {
                notification.setStyle(NotificationCompat.DecoratedCustomViewStyle())
                    .setCustomContentView(summary(R.layout.prayer_notification_summary))
                    .setCustomBigContentView(expanded)
            }
            manager.notify(notificationId, notification.build())

            val midnight = Calendar.getInstance(TimeZone.getTimeZone("Europe/Sarajevo")).apply {
                timeInMillis = now
                add(Calendar.DATE, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            schedule(context, minOf(next?.second ?: midnight, midnight))
            if (data.getString(dayKey, null) != todayKey) {
                data.edit().putString(dayKey, todayKey).apply()
                requestPrayerWidgetRefresh(context)
            }
        }

        private fun schedule(context: Context, at: Long?) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            val intent = Intent(context, PrayerTimetableNotification::class.java).setAction(refreshAction)
            val flags = if (at == null) PendingIntent.FLAG_NO_CREATE else PendingIntent.FLAG_UPDATE_CURRENT
            val pending = PendingIntent.getBroadcast(context, 0, intent,
                flags or PendingIntent.FLAG_IMMUTABLE) ?: return
            if (at == null) {
                alarms.cancel(pending)
                return
            }
            if (PrayerCountdown.canSchedulePreciseUpdates(context)) {
                try {
                    alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
                    return
                } catch (error: SecurityException) {
                    Log.w("PrayerNotification", "Exact alarm access changed", error)
                }
            }
            // ponytail: without exact-alarm access Android may delay transitions; opening the app catches up.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }
}
