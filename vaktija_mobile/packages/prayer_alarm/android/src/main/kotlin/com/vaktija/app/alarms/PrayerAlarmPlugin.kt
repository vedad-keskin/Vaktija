package com.vaktija.app.alarms

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class PrayerAlarmPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "vaktija/alarms")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "sync") {
            result.notImplemented()
            return
        }
        val raw = call.argument<List<*>>("alarms") ?: emptyList<Any>()
        val alarms = raw.mapNotNull { item ->
            val map = item as? Map<*, *> ?: return@mapNotNull null
            PrayerAlarm(
                id = (map["id"] as Number).toInt(),
                at = (map["at"] as Number).toLong(),
                title = map["title"] as String,
                body = map["body"] as String,
                stop = map["stop"] as String,
                snooze = map["snooze"] as String,
                channel = map["channel"] as? String ?: "Prayer alarms",
                snoozed = false,
            )
        }
        PrayerAlarms.sync(context, alarms)
        result.success(null)
    }
}
