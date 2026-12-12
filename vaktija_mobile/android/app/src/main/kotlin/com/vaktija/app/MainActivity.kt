package com.vaktija.app

import android.app.NotificationManager
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import com.vaktija.app.widgets.PrayerWidgetGallery
import com.vaktija.app.widgets.CountdownRingColor
import com.vaktija.app.widgets.CountdownSettingsActivity
import com.vaktija.app.widgets.PrayerWidgetLayout
import androidx.core.app.NotificationManagerCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var launchExited = Build.VERSION.SDK_INT < Build.VERSION_CODES.S
    private var launchReply: MethodChannel.Result? = null
    private var fullscreen = false
    private var qiblaDevice: QiblaDevice? = null
    private var playUpdates: PlayUpdates? = null
    private var appChannel: MethodChannel? = null
    private var widgetsChannel: MethodChannel? = null
    private var widgetSettingsReply: MethodChannel.Result? = null

    private companion object {
        const val WIDGET_SETTINGS_REQUEST = 7310
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { view ->
                view.remove()
                launchExited = true
                launchReply?.success(null)
                launchReply = null
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        qiblaDevice = QiblaDevice(this, flutterEngine.dartExecutor.binaryMessenger)
        playUpdates = PlayUpdates(this, flutterEngine.dartExecutor.binaryMessenger)
        widgetsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vaktija/widgets").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "customize") customizeWidget(call.arguments as? String, result)
                else PrayerWidgetGallery.handle(this@MainActivity, call, result)
            }
        }
        appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vaktija/app")
        appChannel?.setMethodCallHandler { call, result ->
            try {
                if (call.method == "getVersion") {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    result.success(info.versionName)
                } else if (call.method == "openNotificationSettings") {
                    val channelId = call.argument<String>("channelId")?.takeIf {
                        NotificationManagerCompat.from(this).areNotificationsEnabled()
                    }
                    val settings = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(
                            if (channelId == null) Settings.ACTION_APP_NOTIFICATION_SETTINGS
                            else Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS,
                        ).putExtra(Settings.EXTRA_APP_PACKAGE, packageName).apply {
                            if (channelId != null) putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                        }
                    } else {
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        )
                    }
                    startActivity(settings)
                    result.success(null)
                } else if (call.method == "getTimetableHighlightColors") {
                    result.success(CountdownRingColor.entries.associate { it.name to it.resolve(this) })
                } else if (call.method == "getReminderSound") {
                    result.success(reminderSound())
                } else {
                    result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("notification_settings", error.message, null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vaktija/launch")
            .setMethodCallHandler { call, result ->
                when {
                    call.method != "waitForExit" -> result.notImplemented()
                    launchExited -> result.success(null)
                    else -> launchReply = result
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vaktija/fullscreen")
            .setMethodCallHandler { call, result ->
                if (call.method == "setEnabled") {
                    fullscreen = call.arguments == true
                    updateSystemBars()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        widgetSettingsReply?.error("widget_settings_closed", "Widget settings connection closed", null)
        widgetSettingsReply = null
        appChannel?.setMethodCallHandler(null)
        appChannel = null
        widgetsChannel?.setMethodCallHandler(null)
        widgetsChannel = null
        qiblaDevice?.close()
        qiblaDevice = null
        playUpdates?.close()
        playUpdates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun reminderSound(): Map<String, Any> {
        val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java)?.getNotificationChannel("prayer_reminders")
        } else null
        val enabled = NotificationManagerCompat.from(this).areNotificationsEnabled() &&
            (channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE)
        val audible = channel == null || channel.importance >= NotificationManager.IMPORTANCE_DEFAULT
        val sound = if (audible) {
            if (channel == null) RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) else channel.sound
        } else null
        val name = sound?.let { RingtoneManager.getRingtone(this, it)?.getTitle(this) } ?: "Silent"
        return mapOf(
            "name" to name,
            "enabled" to enabled,
            "vibrates" to (audible && (channel?.shouldVibrate() ?: true)),
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == QiblaDevice.LOCATION_PERMISSION_REQUEST) qiblaDevice?.permissionResult()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        playUpdates?.activityResult(requestCode, resultCode)
        if (requestCode == WIDGET_SETTINGS_REQUEST) {
            val reply = widgetSettingsReply
            widgetSettingsReply = null
            reply?.success(true)
        }
        if (requestCode == QiblaDevice.LOCATION_SETTINGS_REQUEST) qiblaDevice?.settingsResult(resultCode)
    }

    override fun onPostResume() {
        super.onPostResume()
        if (fullscreen) updateSystemBars()
    }

    @Suppress("DEPRECATION")
    private fun customizeWidget(name: String?, result: MethodChannel.Result) {
        if (widgetSettingsReply != null) {
            result.error("widget_settings_busy", "Widget settings are already open", null)
            return
        }
        try {
            val layout = PrayerWidgetLayout.entries.firstOrNull { it.name == name }
                ?: throw IllegalArgumentException("Unknown widget layout")
            if (!PrayerWidgetGallery.canPin(this)) {
                result.success(false)
                return
            }
            widgetSettingsReply = result
            startActivityForResult(Intent(this, CountdownSettingsActivity::class.java)
                .putExtra(PrayerWidgetGallery.extraLayout, layout.name), WIDGET_SETTINGS_REQUEST)
        } catch (error: Exception) {
            widgetSettingsReply = null
            result.error("widget_settings", error.message, null)
        }
    }

    private fun updateSystemBars() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.statusBars() or WindowInsetsCompat.Type.navigationBars()
        if (fullscreen) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            controller.show(bars)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
        }
    }
}
