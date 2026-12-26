package it.brusegan.bussola

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelId = "journey_focus"
    private val journeyId = 475102
    private val manager get() = getSystemService(NotificationManager::class.java)
    private var bridge: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val supported = Build.VERSION.SDK_INT >= 31 &&
            listOf("Xiaomi", "Redmi", "POCO").any { it.equals(Build.MANUFACTURER, true) || it.equals(Build.BRAND, true) }
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "it.brusegan.bussola/island").apply {
            setMethodCallHandler { call, result ->
                try {
                    val notificationId = call.argument<Int>("id") ?: journeyId
                    when (call.method) {
                        "playCheck", "playInstall" -> PlayUpdates.handle(this@MainActivity, call, result)
                        "consumeJourney" -> {
                            if (intent.action == "it.brusegan.bussola.JOURNEY") {
                                val data = listOf("tripId","stopId","line","mode").associateWith { intent.getStringExtra(it) }
                                intent.action = null
                                result.success(data)
                            } else result.success(null)
                        }
                        "status" -> result.success(mapOf(
                            "supported" to supported,
                            "allowed" to manager.areNotificationsEnabled(),
                            "live" to (Build.VERSION.SDK_INT >= 36 && manager.canPostPromotedNotifications()),
                            "channel" to (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(channelId)?.importance != NotificationManager.IMPORTANCE_NONE)
                        ))
                        "previewHome" -> result.success(moveTaskToBack(true))
                        "settings" -> {
                            startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName))
                            result.success(null)
                        }
                        "tripSupported" -> result.success(supported && Build.VERSION.SDK_INT >= 36)
                        "supported" -> result.success(supported)
                        "cancel" -> {
                            manager.cancel(notificationId)
                            result.success(null)
                        }
                        "show" -> {
                            if (supported && manager.areNotificationsEnabled()) {
                                showJourney(notificationId, call.argument<String>("title")!!, call.argument<String>("body")!!,
                                    call.argument<String>("payload")!!, call.argument<Int>("timeout")!!,
                                    call.argument<String>("criticalText"), call)
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: RuntimeException) {
                    result.error("journey_notification", e.javaClass.simpleName, null)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == "it.brusegan.bussola.JOURNEY") {
            setIntent(intent)
            bridge?.invokeMethod("open", null)
        }
    }

    @android.annotation.TargetApi(31)
    private fun showJourney(notificationId: Int, title: String, body: String, payload: String, timeout: Int, criticalText: String?, call: io.flutter.plugin.common.MethodCall) {
        val name = if (resources.configuration.locales[0].language == "it") "Viaggio in corso" else "Active journey"
        manager.createNotificationChannel(NotificationChannel(channelId, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
            setSound(null, null)
            enableVibration(false)
        })
        val intent = Intent(this, MainActivity::class.java).apply {
            action = "it.brusegan.bussola.JOURNEY"
            for (key in listOf("tripId", "stopId", "line", "mode")) {
                putExtra(key, call.argument<String>(key))
            }
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val open = PendingIntent.getActivity(this, notificationId, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val icon = Icon.createWithResource(this, when(call.argument<String>("mode")) {
            "navigation" -> R.drawable.ic_ferry
            "walking" -> R.drawable.ic_journey
            else -> R.drawable.ic_bus
        })
        val badge = call.argument<String>("line")?.takeIf { it.isNotBlank() }?.let { label ->
            val bitmap = android.graphics.Bitmap.createBitmap(144,144,android.graphics.Bitmap.Config.ARGB_8888)
            val canvas = android.graphics.Canvas(bitmap)
            val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
            paint.color = call.argument<Number>("bg")?.toInt() ?: 0xff0759b8.toInt()
            canvas.drawRoundRect(0f,0f,144f,144f,34f,34f,paint)
            paint.color = call.argument<Number>("fg")?.toInt() ?: android.graphics.Color.WHITE
            paint.textAlign = android.graphics.Paint.Align.CENTER
            paint.typeface = android.graphics.Typeface.DEFAULT_BOLD
            paint.textSize = 84f
            paint.textSize *= minOf(1f, 124f/paint.measureText(label))
            canvas.drawText(label,72f,72f-(paint.ascent()+paint.descent())/2,paint)
            Icon.createWithBitmap(bitmap)
        }

        val extras = Bundle().apply {
            // HyperOS replaces the custom line badge with plain text for promoted Live Updates.
            if (Build.VERSION.SDK_INT >= 36 && badge == null) putBoolean("android.requestPromotedOngoing", true)
            putString("miui.focus.param", payload)
            putBundle("miui.focus.pics", Bundle().apply {
                putParcelable("miui.focus.pic_transit", icon)
                putParcelable("miui.focus.pic_line", badge ?: icon)
            })
        }
        val notification = Notification.Builder(this, channelId)
            .setContentTitle(title).setContentText(body)
            .setSmallIcon(icon).apply { if (badge != null) setLargeIcon(badge) }.setContentIntent(open)
            .setCategory(Notification.CATEGORY_NAVIGATION)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOnlyAlertOnce(true).setOngoing(true)
            .setTimeoutAfter(timeout.toLong()).addExtras(extras)
            .apply {
                if (Build.VERSION.SDK_INT >= 36) setShortCriticalText(criticalText)
            }.build()
        manager.notify(notificationId, notification)
    }
}
