package it.brusegan.bussola

import android.app.Activity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.UpdateAvailability

object PlayUpdates {
    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        @Suppress("DEPRECATION")
        if (activity.packageManager.getInstallerPackageName(activity.packageName) != "com.android.vending") {
            result.success(null)
            return
        }
        val manager = AppUpdateManagerFactory.create(activity)
        manager.appUpdateInfo.addOnFailureListener {
            result.error("play", it.message, null)
        }.addOnSuccessListener { info ->
            val available = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE ||
                info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS
            val code = if (available) info.availableVersionCode() else 0
            if (call.method == "playCheck") {
                result.success(code)
            } else if (available && call.argument<Int>("code") == code && info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)) {
                try {
                    result.success(manager.startUpdateFlowForResult(info, activity, AppUpdateOptions.newBuilder(AppUpdateType.IMMEDIATE).build(), 5042))
                } catch (_: Exception) {
                    result.success(false)
                }
            } else result.success(false)
        }
    }
}
