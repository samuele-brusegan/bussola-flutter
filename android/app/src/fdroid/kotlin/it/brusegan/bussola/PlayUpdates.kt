package it.brusegan.bussola

import android.app.Activity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel


object PlayUpdates {
    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        result.success(null)
    }
}
