package com.dawr.dawr

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureQueueAlertsChannel(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATIONS_METHOD_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "registerChannel" -> {
                    ensureQueueAlertsChannel(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        const val QUEUE_ALERTS_CHANNEL_ID = "dawr_queue_alerts"
        private const val NOTIFICATIONS_METHOD_CHANNEL = "dawr/notifications"

        fun ensureQueueAlertsChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
            val isArabic = Locale.getDefault().language == "ar"
            val name = if (isArabic) "تنبيهات الدور" else "Queue alerts"
            val description = if (isArabic) {
                "تنبيهات اقتراب الدور واستدعاء التذاكر وتغييرات حالة الدور."
            } else {
                "Turn alerts, call notifications, and queue status updates."
            }
            val channel = NotificationChannel(
                QUEUE_ALERTS_CHANNEL_ID,
                name,
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                this.description = description
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }
    }
}
