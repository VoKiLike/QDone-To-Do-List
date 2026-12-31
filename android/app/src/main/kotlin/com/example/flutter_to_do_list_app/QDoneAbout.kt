package com.volkoweb.qdone

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** No arbitrary URI, embedded WebView, INTERNET permission or tracking. */
internal object QDoneAbout {
    private const val APP_RELEASES =
        "https://github.com/VoKiLike/QDone-To-Do-List/releases/latest"

    // Only the fixed address selected by this native handler can be opened.
    // The browser/Android resolver owns any network activity and installation.
    private fun openExternal(activity: Activity, address: String): Boolean {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(address))
            .addCategory(Intent.CATEGORY_BROWSABLE)
        return try {
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    fun bind(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "qdone/about").setMethodCallHandler { call, result ->
            when (call.method) {
                "openStudioWebsite" -> result.success(
                    call.arguments == null && openExternal(activity, "https://qbixteam.ru/")
                )
                "openAppUpdates" -> result.success(
                    call.arguments == null && openExternal(activity, APP_RELEASES)
                )
                "keeperSources" -> result.success(KeeperReleaseSources.all())
                "openKeeperSource" -> {
                    val source = call.arguments as? String
                    val address = source?.let { KeeperReleaseSources.all()[it] }
                    result.success(address != null && openExternal(activity, address))
                }
                "version" -> {
                    @Suppress("DEPRECATION")
                    val version = runCatching {
                        val info = activity.packageManager.getPackageInfo(activity.packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            info.longVersionCode
                        } else info.versionCode.toLong()
                        info.versionName?.let { "$it ($code)" }
                    }.getOrNull()
                    result.success(version)
                }
                else -> result.notImplemented()
            }
        }
    }
}
