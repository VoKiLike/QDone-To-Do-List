package com.volkoweb.qdone

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

import java.io.File

internal object QDoneNotificationSettings {
    fun bind(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "qdone/notification_settings").setMethodCallHandler { call, result ->
            // A prompt decision belongs to this install, not a restored phone,
            // account or task backup. One zero-byte marker; no personal data.
            if (call.method == "promptInfo" || call.method == "markPromptAttempt") {
                runCatching {
                    val marker = File(activity.noBackupFilesDir, "qdone-notifications-prompt-v1")
                    if (call.method == "markPromptAttempt") {
                        marker.createNewFile() || marker.isFile
                    } else {
                        val runtime = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
                        val permission = Manifest.permission.POST_NOTIFICATIONS
                        mapOf(
                            "runtime" to runtime,
                            "attempted" to marker.isFile,
                            "granted" to (runtime && activity.checkSelfPermission(permission) ==
                                PackageManager.PERMISSION_GRANTED),
                            "rationale" to (runtime && activity.shouldShowRequestPermissionRationale(permission))
                        )
                    }
                }.onSuccess { result.success(it) }
                    .onFailure { result.error("unavailable", "Notification state unavailable", null) }
                return@setMethodCallHandler
            }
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
