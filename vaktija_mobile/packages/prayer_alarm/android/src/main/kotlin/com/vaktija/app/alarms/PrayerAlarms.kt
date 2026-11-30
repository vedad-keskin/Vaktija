package com.vaktija.app.alarms

import android.app.Activity
import android.app.ActivityOptions
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject

private const val tag = "PrayerAlarms"
private const val prefsName = "vaktija.prayer_alarms"
private const val prefsKey = "alarms"
private const val ringChannelId = "prayer_alarm_ring"
const val prayerAlarmNotificationId = 71041
private const val snoozeBit = 0x40000000
private const val snoozeMs = 5 * 60 * 1000L
private const val actionRing = "com.vaktija.app.alarms.RING"
private const val actionStop = "com.vaktija.app.alarms.STOP"
private const val actionSnooze = "com.vaktija.app.alarms.SNOOZE"
private const val extraId = "id"
private const val extraTitle = "title"
private const val extraBody = "body"
private const val extraStop = "stop"
private const val extraSnooze = "snooze"
private const val extraChannel = "channel"

data class PrayerAlarm(
    val id: Int,
    val at: Long,
    val title: String,
    val body: String,
    val stop: String,
    val snooze: String,
    val channel: String,
    val snoozed: Boolean,
)

object PrayerAlarms {
    private val lock = Any()

    fun sync(context: Context, incoming: List<PrayerAlarm>) {
        synchronized(lock) {
            val now = System.currentTimeMillis()
            val previous = load(context)
            previous.filter { !it.snoozed }.forEach { cancel(context, it) }
            val next = incoming.filter { it.at > now } +
                previous.filter { it.snoozed && it.at > now }
            save(context, next)
            next.forEach { schedule(context, it) }
        }
    }

    fun restore(context: Context) {
        synchronized(lock) {
            val now = System.currentTimeMillis()
            val next = load(context).filter { it.at > now }
            save(context, next)
            next.forEach { schedule(context, it) }
        }
    }

    fun snooze(context: Context, source: PrayerAlarm) {
        synchronized(lock) {
            val alarm = source.copy(
                id = source.id or snoozeBit,
                at = System.currentTimeMillis() + snoozeMs,
                snoozed = true,
            )
            val next = load(context).filter { it.id != alarm.id && it.id != source.id } + alarm
            save(context, next)
            schedule(context, alarm)
        }
    }

    fun consume(context: Context, id: Int) {
        synchronized(lock) {
            val current = load(context)
            val alarm = current.firstOrNull { it.id == id } ?: return
            cancel(context, alarm)
            save(context, current.filter { it.id != id })
        }
    }

    private fun load(context: Context): List<PrayerAlarm> {
        val raw = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .getString(prefsKey, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            List(array.length()) { index ->
                val item = array.getJSONObject(index)
                PrayerAlarm(
                    id = item.getInt("id"),
                    at = item.getLong("at"),
                    title = item.getString("title"),
                    body = item.getString("body"),
                    stop = item.getString("stop"),
                    snooze = item.getString("snooze"),
                    channel = item.optString("channel", "Prayer alarms"),
                    snoozed = item.optBoolean("snoozed"),
                )
            }
        } catch (error: Exception) {
            Log.w(tag, "Could not read stored prayer alarms", error)
            emptyList()
        }
    }

    private fun save(context: Context, alarms: List<PrayerAlarm>) {
        val array = JSONArray()
        for (alarm in alarms) {
            array.put(
                JSONObject()
                    .put("id", alarm.id)
                    .put("at", alarm.at)
                    .put("title", alarm.title)
                    .put("body", alarm.body)
                    .put("stop", alarm.stop)
                    .put("snooze", alarm.snooze)
                    .put("channel", alarm.channel)
                    .put("snoozed", alarm.snoozed),
            )
        }
        context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .edit()
            .putString(prefsKey, array.toString())
            .apply()
    }

    private fun schedule(context: Context, alarm: PrayerAlarm) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            !manager.canScheduleExactAlarms()
        ) {
            return
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val show = if (launch != null) {
            pendingActivity(context, alarm.id xor 0x10000000, launch)
        } else {
            pendingActivity(context, alarm.id xor 0x10000000, screenIntent(context, alarm))
        }
        try {
            manager.setAlarmClock(
                AlarmManager.AlarmClockInfo(alarm.at, show),
                pendingBroadcast(context, alarm),
            )
        } catch (error: SecurityException) {
            Log.w(tag, "Exact alarm was not allowed", error)
        }
    }

    private fun cancel(context: Context, alarm: PrayerAlarm) {
        val manager = context.getSystemService(AlarmManager::class.java)
        val broadcast = pendingBroadcast(context, alarm)
        val activity = pendingActivity(context, alarm.id, screenIntent(context, alarm))
        manager?.cancel(broadcast)
        manager?.cancel(activity)
        broadcast.cancel()
        activity.cancel()
    }
}

class PrayerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != actionRing) {
            PrayerAlarms.restore(context)
            return
        }
        val ring = Intent(context, PrayerAlarmService::class.java).apply {
            action = actionRing
            putExtras(intent)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(ring)
            } else {
                context.startService(ring)
            }
        } catch (error: Exception) {
            Log.w(tag, "Could not start the alarm ringer", error)
        }
        try {
            openScreen(context, extrasOf(intent))
        } catch (error: Exception) {
            Log.w(tag, "Alarm screen was not shown", error)
        }
    }
}

class PrayerAlarmService : Service() {
    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var ringingId: Int? = null
    private var foreground = false
    private val handler = Handler(Looper.getMainLooper())
    private val replay = object : Runnable {
        override fun run() {
            val playing = ringtone
            if (ringingId == null || playing == null) return
            if (!playing.isPlaying) playing.play()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            actionStop -> {
                silence()
                stopSelf()
            }
            actionSnooze -> {
                snooze(intent)
                silence()
                stopSelf()
            }
            else -> ring(intent)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        silence()
        super.onDestroy()
    }

    private fun ring(intent: Intent?) {
        val id = intent?.getIntExtra(extraId, Int.MIN_VALUE) ?: Int.MIN_VALUE
        if (intent == null || id == Int.MIN_VALUE) {
            stopSelf()
            return
        }
        val notification = notification(intent, id)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                prayerAlarmNotificationId,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(prayerAlarmNotificationId, notification)
        }
        foreground = true
        if (ringingId == id) return
        PrayerAlarms.consume(this, id)
        startSound()
        ringingId = id
    }

    private fun snooze(intent: Intent) {
        val id = intent.getIntExtra(extraId, Int.MIN_VALUE)
        if (id == Int.MIN_VALUE) return
        PrayerAlarms.snooze(
            this,
            PrayerAlarm(
                id = id,
                at = 0,
                title = intent.getStringExtra(extraTitle) ?: "Alarm",
                body = intent.getStringExtra(extraBody) ?: "",
                stop = intent.getStringExtra(extraStop) ?: "Stop",
                snooze = intent.getStringExtra(extraSnooze) ?: "Snooze",
                channel = intent.getStringExtra(extraChannel) ?: "Prayer alarms",
                snoozed = false,
            ),
        )
    }

    private fun startSound() {
        ringtone?.stop()
        handler.removeCallbacks(replay)
        val uri = RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val playing = RingtoneManager.getRingtone(applicationContext, uri)
        if (playing != null) {
            playing.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) playing.isLooping = true
            playing.play()
            ringtone = playing
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) handler.postDelayed(replay, 1000)
        }
        val buzzing = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Vibrator::class.java)
        }
        vibrator = buzzing
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            buzzing?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 500, 500), 0))
        } else {
            @Suppress("DEPRECATION")
            buzzing?.vibrate(longArrayOf(0, 500, 500), 0)
        }
        wakeLock?.let { if (it.isHeld) it.release() }
        val lock = getSystemService(PowerManager::class.java).newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "vaktija:prayer-alarm",
        )
        lock.setReferenceCounted(false)
        // ponytail: 10 minute ceiling. A stuck ringer must not hold the CPU open-ended.
        lock.acquire(10 * 60 * 1000L)
        wakeLock = lock
    }

    private fun silence() {
        handler.removeCallbacks(replay)
        ringtone?.stop()
        ringtone = null
        vibrator?.cancel()
        vibrator = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        ringingId = null
        alarmDismiss?.invoke()
        alarmDismiss = null
        if (foreground) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            foreground = false
        }
    }

    private fun notification(intent: Intent, id: Int): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                ringChannelId,
                intent.getStringExtra(extraChannel) ?: "Prayer alarms",
                NotificationManager.IMPORTANCE_HIGH,
            )
            channel.setSound(
                null,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build(),
            )
            channel.enableVibration(false)
            channel.setBypassDnd(false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val stop = intent.getStringExtra(extraStop) ?: "Stop"
        val snooze = intent.getStringExtra(extraSnooze) ?: "Snooze"
        val icon = notificationIcon(this)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, ringChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(icon)
            .setContentTitle(intent.getStringExtra(extraTitle))
            .setContentText(intent.getStringExtra(extraBody))
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setColor(0xff256047.toInt())
            .setContentIntent(pendingActivity(this, 3, screenIntent(this, extrasOf(intent))))
            .addAction(action(icon, snooze, serviceIntent(this, actionSnooze, intent), 1))
            .addAction(action(icon, stop, serviceIntent(this, actionStop, intent), 2))
            .build()
    }

    private fun action(icon: Int, label: String, intent: Intent, request: Int): Notification.Action {
        val pending = PendingIntent.getService(
            this,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(Icon.createWithResource(this, icon), label, pending)
            .build()
    }

    private fun serviceIntent(context: Context, action: String, source: Intent) =
        Intent(context, PrayerAlarmService::class.java).apply {
            this.action = action
            putExtras(source)
        }

    companion object {
        var alarmDismiss: (() -> Unit)? = null
    }
}

class PrayerAlarmActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showOverLockScreen()
        startRing(intent)
        show(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        startRing(intent)
        show(intent)
    }

    private fun startRing(source: Intent) {
        val ring = Intent(this, PrayerAlarmService::class.java).apply {
            action = actionRing
            putExtras(source)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(ring)
            else startService(ring)
        } catch (error: Exception) {
            Log.w(tag, "Could not start the alarm ringer", error)
        }
    }

    override fun onStart() {
        super.onStart()
        PrayerAlarmService.alarmDismiss = { finish() }
    }

    override fun onDestroy() {
        if (PrayerAlarmService.alarmDismiss != null) PrayerAlarmService.alarmDismiss = null
        super.onDestroy()
    }

    private fun showOverLockScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun show(source: Intent) {
        val title = source.getStringExtra(extraTitle) ?: "Alarm"
        val body = source.getStringExtra(extraBody) ?: ""
        val stopLabel = source.getStringExtra(extraStop) ?: "Stop"
        val snoozeLabel = source.getStringExtra(extraSnooze) ?: "Snooze"
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(Color.BLACK)
            setPadding(dp(32), dp(48), dp(32), dp(32))
        }
        root.addView(TextView(this).apply {
            text = title
            setTextColor(Color.WHITE)
            textSize = 28f
            setTypeface(typeface, Typeface.BOLD)
            gravity = Gravity.CENTER
        })
        root.addView(TextView(this).apply {
            text = body
            setTextColor(Color.WHITE)
            textSize = 18f
            gravity = Gravity.CENTER
            val params = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            )
            params.topMargin = dp(12)
            layoutParams = params
        })
        root.addView(button(stopLabel, filled = true).apply {
            setOnClickListener {
                startService(Intent(this@PrayerAlarmActivity, PrayerAlarmService::class.java).apply {
                    action = actionStop
                    putExtras(source)
                })
                finish()
            }
        })
        root.addView(button(snoozeLabel, filled = false).apply {
            setOnClickListener {
                startService(Intent(this@PrayerAlarmActivity, PrayerAlarmService::class.java).apply {
                    action = actionSnooze
                    putExtras(source)
                })
                finish()
            }
        })
        setContentView(root)
    }

    private fun button(label: String, filled: Boolean) = Button(this).apply {
        text = label
        textSize = 20f
        isAllCaps = false
        minimumHeight = dp(64)
        setTextColor(if (filled) Color.BLACK else Color.WHITE)
        setBackgroundColor(if (filled) Color.WHITE else Color.TRANSPARENT)
        val params = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        )
        params.topMargin = dp(if (filled) 36 else 12)
        layoutParams = params
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
}

private fun extrasOf(intent: Intent) = PrayerAlarm(
    id = intent.getIntExtra(extraId, Int.MIN_VALUE),
    at = 0,
    title = intent.getStringExtra(extraTitle) ?: "Alarm",
    body = intent.getStringExtra(extraBody) ?: "",
    stop = intent.getStringExtra(extraStop) ?: "Stop",
    snooze = intent.getStringExtra(extraSnooze) ?: "Snooze",
    channel = intent.getStringExtra(extraChannel) ?: "Prayer alarms",
    snoozed = false,
)

private fun screenIntent(context: Context, alarm: PrayerAlarm) =
    Intent(context, PrayerAlarmActivity::class.java).apply {
        action = actionRing
        putExtra(extraId, alarm.id)
        putExtra(extraTitle, alarm.title)
        putExtra(extraBody, alarm.body)
        putExtra(extraStop, alarm.stop)
        putExtra(extraSnooze, alarm.snooze)
        putExtra(extraChannel, alarm.channel)
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    }

private fun pendingBroadcast(context: Context, alarm: PrayerAlarm): PendingIntent {
    val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
        action = actionRing
        putExtra(extraId, alarm.id)
        putExtra(extraTitle, alarm.title)
        putExtra(extraBody, alarm.body)
        putExtra(extraStop, alarm.stop)
        putExtra(extraSnooze, alarm.snooze)
        putExtra(extraChannel, alarm.channel)
    }
    return PendingIntent.getBroadcast(
        context,
        alarm.id,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

@Suppress("DEPRECATION")
private fun pendingActivity(context: Context, request: Int, intent: Intent): PendingIntent {
    val options = ActivityOptions.makeBasic()
    if (Build.VERSION.SDK_INT >= 36) {
        options.setPendingIntentCreatorBackgroundActivityStartMode(
            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_ALWAYS,
        )
    } else if (Build.VERSION.SDK_INT >= 34) {
        options.setPendingIntentBackgroundActivityStartMode(
            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
        )
    }
    return PendingIntent.getActivity(
        context,
        request,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        options.toBundle(),
    )
}

@Suppress("DEPRECATION")
private fun openScreen(context: Context, alarm: PrayerAlarm) {
    val pending = pendingActivity(context, alarm.id xor 0x20000000, screenIntent(context, alarm))
    if (Build.VERSION.SDK_INT < 34) {
        pending.send()
        return
    }
    val options = ActivityOptions.makeBasic()
    options.setPendingIntentBackgroundActivityStartMode(
        if (Build.VERSION.SDK_INT >= 36) {
            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_ALWAYS
        } else {
            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
        },
    )
    pending.send(context, 0, null, null, null, null, options.toBundle())
}

private fun notificationIcon(context: Context): Int {
    val id = context.resources.getIdentifier(
        "ic_prayer_notification",
        "drawable",
        context.packageName,
    )
    return if (id != 0) id else android.R.drawable.ic_lock_idle_alarm
}
