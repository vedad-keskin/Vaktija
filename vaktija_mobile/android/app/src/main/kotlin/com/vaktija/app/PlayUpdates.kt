package com.vaktija.app

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class PlayUpdates(private val activity: Activity, messenger: BinaryMessenger) {
    private val manager = AppUpdateManagerFactory.create(activity)
    private val channel = MethodChannel(messenger, "vaktija/updates")
    private var update: AppUpdateInfo? = null
    private val listener = InstallStateUpdatedListener { state ->
        if (state.installStatus() == InstallStatus.DOWNLOADED) {
            channel.invokeMethod("downloaded", null)
        }
    }

    init {
        manager.registerListener(listener)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "check" -> manager.appUpdateInfo
                        .addOnSuccessListener { info ->
                            update = info
                            result.success(when (info.installStatus()) {
                                InstallStatus.DOWNLOADED -> "downloaded"
                                InstallStatus.PENDING, InstallStatus.DOWNLOADING,
                                InstallStatus.INSTALLING -> "downloading"
                                else -> if (
                                    info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE &&
                                    info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)
                                ) "available" else "unavailable"
                            })
                        }
                        .addOnFailureListener { result.error("play_update", it.message, null) }
                    "start" -> {
                        val info = checkNotNull(update) { "Check for an update first" }
                        check(manager.startUpdateFlowForResult(
                            info, activity,
                            AppUpdateOptions.newBuilder(AppUpdateType.FLEXIBLE).build(),
                            7311,
                        )) { "Google Play could not start the update" }
                        result.success(null)
                    }
                    "complete" -> manager.completeUpdate()
                        .addOnSuccessListener { result.success(null) }
                        .addOnFailureListener { result.error("play_update", it.message, null) }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("play_update", error.message, null)
            }
        }
    }

    fun close() {
        manager.unregisterListener(listener)
        channel.setMethodCallHandler(null)
    }
}
