package com.ondapixel.pixelreader

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallException
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallErrorCode
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class PlayInAppUpdateHelper(
    private val activity: Activity,
    private val mainHandler: Handler,
) {
    companion object {
        const val REQ_PLAY_IN_APP_UPDATE = 4205
    }

    private val appUpdateManager: AppUpdateManager by lazy {
        AppUpdateManagerFactory.create(activity)
    }

    private var eventSink: EventChannel.EventSink? = null
    private var pendingDownloadedEvent = false
    private var pendingFlowResult: MethodChannel.Result? = null
    private var listenerRegistered = false

    private val installStateListener = InstallStateUpdatedListener { state ->
        if (state.installStatus() == InstallStatus.DOWNLOADED) {
            notifyDownloaded()
        }
    }

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null && pendingDownloadedEvent) {
            pendingDownloadedEvent = false
            mainHandler.post {
                eventSink?.success("downloaded")
            }
        }
    }

    private fun notifyDownloaded() {
        mainHandler.post {
            val sink = eventSink
            if (sink != null) {
                sink.success("downloaded")
            } else {
                pendingDownloadedEvent = true
            }
        }
    }

    private fun ensureListenerRegistered() {
        if (listenerRegistered) return
        try {
            appUpdateManager.registerListener(installStateListener)
            listenerRegistered = true
        } catch (_: Throwable) {
        }
    }

    fun checkForUpdate(result: MethodChannel.Result) {
        if (!BuildConfig.ENABLE_PLAY_IN_APP_UPDATE) {
            result.success(mapOf("status" to "disabled"))
            return
        }

        try {
            appUpdateManager.appUpdateInfo
                .addOnSuccessListener { info ->
                    val flexibleAllowed = info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)
                    val immediateAllowed = info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)
                    val status = when {
                        info.installStatus() == InstallStatus.DOWNLOADED -> "downloaded"
                        info.updateAvailability() ==
                            UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS -> "in_progress"
                        info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE &&
                            (flexibleAllowed || immediateAllowed) -> "update_available"
                        else -> "up_to_date"
                    }
                    result.success(
                        mapOf(
                            "status" to status,
                            "availableVersionCode" to info.availableVersionCode(),
                            "flexibleAllowed" to flexibleAllowed,
                            "immediateAllowed" to immediateAllowed,
                        ),
                    )
                }
                .addOnFailureListener { error ->
                    val status = if (error is InstallException) {
                        when (error.errorCode) {
                            InstallErrorCode.ERROR_APP_NOT_OWNED,
                            InstallErrorCode.ERROR_PLAY_STORE_NOT_FOUND,
                            InstallErrorCode.ERROR_INSTALL_NOT_ALLOWED,
                            -> "not_owned"
                            else -> "error"
                        }
                    } else {
                        "error"
                    }
                    result.success(
                        mapOf(
                            "status" to status,
                            "message" to (error.message ?: ""),
                        ),
                    )
                }
        } catch (error: Throwable) {
            result.success(
                mapOf(
                    "status" to "error",
                    "message" to (error.message ?: ""),
                ),
            )
        }
    }

    fun startUpdate(immediate: Boolean, result: MethodChannel.Result) {
        if (!BuildConfig.ENABLE_PLAY_IN_APP_UPDATE) {
            result.success("disabled")
            return
        }

        try {
            appUpdateManager.appUpdateInfo
                .addOnSuccessListener { info ->
                    if (info.installStatus() == InstallStatus.DOWNLOADED) {
                        result.success("downloaded")
                        return@addOnSuccessListener
                    }

                    val flexibleAllowed = info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)
                    val immediateAllowed = info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)
                    val inProgress =
                        info.updateAvailability() ==
                            UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS

                    val updateType = when {
                        inProgress -> AppUpdateType.IMMEDIATE
                        immediate && immediateAllowed -> AppUpdateType.IMMEDIATE
                        !flexibleAllowed && immediateAllowed -> AppUpdateType.IMMEDIATE
                        flexibleAllowed -> AppUpdateType.FLEXIBLE
                        else -> {
                            result.success("up_to_date")
                            return@addOnSuccessListener
                        }
                    }

                    if (updateType == AppUpdateType.FLEXIBLE) {
                        ensureListenerRegistered()
                    }

                    pendingFlowResult?.success("canceled")
                    pendingFlowResult = result

                    val started = try {
                        appUpdateManager.startUpdateFlowForResult(
                            info,
                            activity,
                            AppUpdateOptions.defaultOptions(updateType),
                            REQ_PLAY_IN_APP_UPDATE,
                        )
                    } catch (_: Throwable) {
                        false
                    }

                    if (!started) {
                        pendingFlowResult = null
                        result.success("failed")
                    }
                }
                .addOnFailureListener {
                    result.success("failed")
                }
        } catch (_: Throwable) {
            result.success("failed")
        }
    }

    fun handleActivityResult(resultCode: Int) {
        val pending = pendingFlowResult ?: return
        pendingFlowResult = null
        val outcome = when (resultCode) {
            Activity.RESULT_OK -> "accepted"
            Activity.RESULT_CANCELED -> "canceled"
            else -> "failed"
        }
        pending.success(outcome)
    }

    fun completeUpdate(result: MethodChannel.Result) {
        if (!BuildConfig.ENABLE_PLAY_IN_APP_UPDATE) {
            result.success(false)
            return
        }
        try {
            appUpdateManager.completeUpdate()
                .addOnSuccessListener { result.success(true) }
                .addOnFailureListener { result.success(false) }
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    fun openPlayStore(result: MethodChannel.Result) {
        val pkg = activity.packageName
        val marketIntent = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activity.startActivity(marketIntent)
            result.success(true)
            return
        } catch (_: Throwable) {
        }

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://play.google.com/store/apps/details?id=$pkg"),
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activity.startActivity(webIntent)
            result.success(true)
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    fun dispose() {
        if (listenerRegistered) {
            try {
                appUpdateManager.unregisterListener(installStateListener)
            } catch (_: Throwable) {
            }
            listenerRegistered = false
        }
        eventSink = null
        pendingFlowResult = null
    }
}
