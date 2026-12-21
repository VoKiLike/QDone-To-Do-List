package com.volkoweb.qdone

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal object QDoneNotificationSettings {
    fun bind(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "qdone/notification_settings").setMethodCallHandler { call, result ->
            if (call.method != "open") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val candidates = mutableListOf<Intent>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val id = call.argument<String>("channelId")
                if (manager.areNotificationsEnabled() && id != null &&
                    manager.getNotificationChannel(id)?.importance == NotificationManager.IMPORTANCE_NONE) {
                    candidates += Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_CHANNEL_ID, id)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                }
                candidates += Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            }
            candidates += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null))
            result.success(candidates.any { intent ->
                runCatching { activity.startActivity(intent) }.isSuccess
            })
        }
    }
}
