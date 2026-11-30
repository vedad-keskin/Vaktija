package com.vaktija.app.alarms

import android.app.Activity
import android.app.AlarmManager
import android.app.Instrumentation
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.os.Bundle
import android.os.PowerManager

// Enable notification and exact-alarm access, then run:
// adb shell am instrument -w app.vaktija.test/com.vaktija.app.alarms.PrayerAlarmCheck
class PrayerAlarmCheck : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val context = targetContext
        val alarms = context.getSystemService(AlarmManager::class.java)
        val notifications = context.getSystemService(NotificationManager::class.java)
        val fireAt = (System.currentTimeMillis() + 20_000) / 1000 * 1000
        val alarm = PrayerAlarm(
            id = 4242,
            at = fireAt,
            title = "Vaktija alarm device check",
            body = "Sarajevo · 05:00",
            stop = "Stop",
            snooze = "Snooze",
            channel = "Prayer alarms",
            snoozed = false,
        )
        var result = Activity.RESULT_CANCELED
        val report = Bundle()
        try {
            check(alarms.canScheduleExactAlarms()) { "Allow exact alarms first" }
            check(notifications.areNotificationsEnabled()) { "Allow notifications first" }
            PrayerAlarms.sync(context, listOf(alarm))
            check(alarms.nextAlarmClock?.triggerTime == fireAt) {
                "Not registered as an alarm clock"
            }
            PrayerAlarms.sync(context, emptyList())
            check(alarms.nextAlarmClock?.triggerTime != fireAt) { "Cancellation failed" }
            PrayerAlarms.sync(context, listOf(alarm))
            PrayerAlarmReceiver().onReceive(context, Intent(Intent.ACTION_BOOT_COMPLETED))
            check(alarms.nextAlarmClock?.triggerTime == fireAt) {
                "Boot recovery did not restore the alarm"
            }
            uiAutomation.executeShellCommand("input keyevent 223").close()
            Thread.sleep(1000)
            check(!context.getSystemService(PowerManager::class.java).isInteractive) {
                "Screen must be off"
            }
            var posted: Notification? = null
            var postedAt: Long? = null
            while (System.currentTimeMillis() < fireAt + 12_000) {
                val active = notifications.activeNotifications.firstOrNull {
                    it.id == prayerAlarmNotificationId
                }
                if (active != null) {
                    posted = active.notification
                    postedAt = active.postTime
                    break
                }
                Thread.sleep(100)
            }
            val arrived = posted ?: error("Alarm did not arrive with the screen off")
            val arrivedAt = postedAt ?: error("Alarm did not arrive with the screen off")
            check(arrivedAt - fireAt in 0..8000) { "Delivery delay: ${arrivedAt - fireAt} ms" }
            check(arrived.category == Notification.CATEGORY_ALARM)
            check(arrived.actions?.size == 2) { "Alarm notification has no Stop/Snooze actions" }
            result = Activity.RESULT_OK
            report.putString(
                "stream",
                "\nAlarm clock registration, cancellation, boot recovery, screen-off delivery and Stop/Snooze actions passed. Delivery delay: ${arrivedAt - fireAt} ms.\n",
            )
        } catch (error: Throwable) {
            report.putString("stream", error.stackTraceToString())
        } finally {
            PrayerAlarms.sync(context, emptyList())
            context.stopService(Intent(context, PrayerAlarmService::class.java))
            notifications.cancel(prayerAlarmNotificationId)
            uiAutomation.executeShellCommand("input keyevent 224").close()
        }
        finish(result, report)
    }
}
