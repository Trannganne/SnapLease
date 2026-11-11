package vn.rentcam.rentcam

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Foreground presentation only; Firebase owns background display and all tap delivery. */
class SnapLeaseNotificationChannel(
    private val activity: FlutterActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "vn.rentcam.rentcam/notifications")
    private val channelId = activity.getString(R.string.snaplease_notification_channel_id)

    init {
        createChannel()
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "initialize" -> {
                        createChannel()
                        result.success(null)
                    }
                    "show" -> {
                        val notificationId = call.argument<String>("notificationId")
                        val messageId = call.argument<String>("messageId")
                        if (notificationId.isNullOrBlank() || messageId.isNullOrBlank()) {
                            result.error("INVALID_NOTIFICATION", "Missing notification identity", null)
                        } else {
                            result.success(show(notificationId, messageId,
                                call.argument<String>("title"), call.argument<String>("body")))
                        }
                    }
                    "cancelAll" -> {
                        NotificationManagerCompat.from(activity).cancelAll()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("NOTIFICATION_UNAVAILABLE", "Notification presentation unavailable", null)
            }
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channelId,
                    activity.getString(R.string.snaplease_notification_channel_name),
                    NotificationManager.IMPORTANCE_HIGH),
            )
        }
    }

    private fun show(id: String, messageId: String, title: String?, body: String?): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED) return false
        val manager = NotificationManagerCompat.from(activity)
        if (!manager.areNotificationsEnabled()) return false
        // Same tag/id as NotificationDeliveryWorker: a redelivery replaces the card.
        if (activity.getSystemService(NotificationManager::class.java)
                .activeNotifications.any { it.tag == id }) return true
        val intent = Intent(activity, MainActivity::class.java).apply {
            action = "${activity.packageName}.PUSH.$id"
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            // FlutterFire already persists this RemoteMessage before invoking onMessage.
            // Reuse its getInitialMessage/onMessageOpenedApp path, including cold starts.
            putExtra("google.message_id", messageId)
        }
        val tap = PendingIntent.getActivity(activity, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val logoAsset = FlutterInjector.instance().flutterLoader()
            .getLookupKeyForAsset("assets/images/logo.png")
        val logo = activity.assets.open(logoAsset).use { BitmapFactory.decodeStream(it) }
        val notification = NotificationCompat.Builder(activity, channelId)
            .setSmallIcon(R.drawable.ic_stat_snaplease)
            .setColor(activity.getColor(R.color.snaplease_notification_accent))
            .setLargeIcon(logo)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .build()
        manager.notify(id, 0, notification)
        return true
    }

    fun close() {
        channel.setMethodCallHandler(null)
    }
}
