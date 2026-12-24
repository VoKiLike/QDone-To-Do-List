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
    fun bind(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "qdone/about").setMethodCallHandler { call, result ->
            when (call.method) {
                "openStudioWebsite" -> {
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://qbixteam.ru/"))
                        .addCategory(Intent.CATEGORY_BROWSABLE)
                    val opened = try {
                        activity.startActivity(intent)
                        true
                    } catch (_: ActivityNotFoundException) {
                        false
                    } catch (_: SecurityException) {
                        false
                    }
                    result.success(opened)
                }
                "keeperSources" -> result.success(KeeperReleaseSources.all())
                "openKeeperSource" -> {
                    val source = call.arguments as? String
                    val address = source?.let { KeeperReleaseSources.all()[it] }
                    if (address == null) {
                        result.success(false)
                    } else {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(address))
                            .addCategory(Intent.CATEGORY_BROWSABLE)
                        val opened = try {
                            activity.startActivity(intent)
                            true
                        } catch (_: ActivityNotFoundException) {
                            false
                        } catch (_: SecurityException) {
                            false
                        }
                        result.success(opened)
                    }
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
