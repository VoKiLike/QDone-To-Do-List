package com.volkoweb.qdone

import android.app.ActivityManager.TaskDescription
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.graphics.Bitmap
import android.graphics.Canvas
import android.system.Os
import android.util.Log
import io.flutter.FlutterInjector
import java.io.File
import java.util.concurrent.Executors
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Launcher aliases are authoritative; never disable the real activity or the deep-link target. */
internal class QDoneLauncherIcon(private val context: Context) {
    private val manager get() = context.packageManager

    private fun component(key: String) = ComponentName(
        context.packageName,
        "com.volkoweb.qdone.Launcher${aliases.getValue(key)}"
    )

    internal fun selected(): String {
        // Prefer a selected alternate if a legacy launcher switch was interrupted before
        // the app had time to disable the default component.
        return aliases.keys.firstOrNull {
            manager.getComponentEnabledSetting(component(it)) ==
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        } ?: ORIGINAL
    }

    private fun select(key: String): String {
        require(key in aliases) { "Unknown QDone launcher icon." }
        val ordered = listOf(key) + aliases.keys.filterNot { it == key }
        val flags = PackageManager.DONT_KILL_APP
        val desired = ordered.map {
            component(it) to if (it == key) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }.filter { (component, state) ->
            manager.getComponentEnabledSetting(component) != state
        }
        if (desired.isEmpty()) return key
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            manager.setComponentEnabledSettings(desired.map { (component, state) ->
                PackageManager.ComponentEnabledSetting(component, state, flags)
            })
        } else {
            // Ensure a launchable icon even if an old OEM launcher interrupts the switch.
            for ((component, state) in desired) {
                manager.setComponentEnabledSetting(component, state, flags)
            }
        }
        return selected()
    }

    // Keep at most one small bitmap per Activity/controller on older Android. Never recycle it:
    // Android may still retain the previous TaskDescription after a switch.
    private var legacyRecentsIcon: Pair<Int, Bitmap>? = null

    @Suppress("DEPRECATION")
    fun recentsDescription(key: String, platform: TaskDescription?): TaskDescription? {
        val res = icons.getValue(key)
        val title = platform?.label?.takeIf { it.isNotBlank() }
            ?: context.applicationInfo.loadLabel(manager).toString()
        val primary = platform?.primaryColor ?: 0
        return when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                TaskDescription.Builder().setLabel(title).setIcon(res).apply {
                    if (primary != 0) setPrimaryColor(primary)
                    if (platform != null) {
                        if (platform.backgroundColor != 0) setBackgroundColor(platform.backgroundColor)
                        setStatusBarColor(platform.statusBarColor)
                        setNavigationBarColor(platform.navigationBarColor)
                    }
                }.build()
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P -> TaskDescription(title, res, primary)
            else -> {
                val pixels = legacyRecentsIcon?.takeIf { it.first == res }?.second ?: run {
                    val drawable = context.getDrawable(res) ?: return null
                    val size = 96
                    val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                    drawable.setBounds(0, 0, size, size)
                    drawable.draw(Canvas(bitmap))
                    legacyRecentsIcon = res to bitmap
                    bitmap
                }
                TaskDescription(title, pixels, primary)
            }
        }
    }

    /** A single app-private PNG path survives ordinary restarts. Already scheduled requests
     * store its PATH, not pixels, so future alerts can reflect later icon switches.
     * Replace by rename so a background alarm never decodes a partly written image.
     */
    fun publishLargeIcon(key: String) {
        val app = context
        writer.execute {
            runCatching {
                val output = File(app.filesDir, NOTIFICATION_FILE)
                val preferences = app.getSharedPreferences("qdone_identity_v1", Context.MODE_PRIVATE)
                if (preferences.getString("rendered_key_v1", null) != key || !output.isFile) {
                    val tmp = File.createTempFile("qdone-identity-", ".tmp", app.filesDir)
                    try {
                        val asset = FlutterInjector.instance().flutterLoader()
                            .getLookupKeyForAsset("assets/images/launcher/$key.png")
                        app.assets.open(asset).use { input -> tmp.outputStream().use { input.copyTo(it) } }
                        Os.rename(tmp.absolutePath, output.absolutePath)
                        preferences.edit().putString("rendered_key_v1", key).apply()
                    } finally {
                        tmp.delete()
                    }
                }
            }.onFailure { Log.w("QDoneIdentity", "Could not update notification artwork", it) }
        }
    }

    companion object {
        private const val ORIGINAL = "original"
        private const val NOTIFICATION_FILE = "qdone-notification-icon.png"
        private val writer = Executors.newSingleThreadExecutor()
        private val icons = mapOf(
            ORIGINAL to R.mipmap.ic_launcher,
            "inverse" to R.mipmap.ic_launcher_inverse, "winter" to R.mipmap.ic_launcher_winter,
            "accent" to R.mipmap.ic_launcher_accent, "cube_black" to R.mipmap.ic_launcher_cube_black,
            "cube_white" to R.mipmap.ic_launcher_cube_white
        )
        private val aliases = linkedMapOf(
            "inverse" to "Inverse",
            "winter" to "Winter",
            "accent" to "Accent",
            "cube_black" to "CubeBlack",
            "cube_white" to "CubeWhite",
            ORIGINAL to "Original"
        )

        fun widgetArtwork(context: Context): Int? {
            val key = runCatching { QDoneLauncherIcon(context).selected() }.getOrNull()
            // The original theme retains the wallpaper-friendly transparent Q mark.
            return when (key) {
                "inverse" -> R.drawable.qdone_widget_mark_inverse
                "winter" -> R.drawable.qdone_widget_mark_winter
                "accent" -> R.drawable.qdone_widget_mark_accent
                "cube_black" -> R.drawable.qdone_widget_mark_cube_black
                "cube_white" -> R.drawable.qdone_widget_mark_cube_white
                else -> null
            }
        }

        fun install(context: Context, messenger: BinaryMessenger, onSelected: (String) -> Unit): QDoneLauncherIcon {
            val controller = QDoneLauncherIcon(context.applicationContext)
            MethodChannel(messenger, "qdone/launcher_icon").setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> runCatching { controller.selected() }
                        .onSuccess { result.success(it) }
                        .onFailure { result.error("launcher_icon_unavailable", it.localizedMessage, null) }
                    "set" -> {
                        val key = (call.arguments as? String)
                            ?: ((call.arguments as? Map<*, *>)?.get("icon") as? String)
                        if (key == null || key !in aliases) {
                            result.error("launcher_icon_unknown", "Unknown QDone launcher icon.", null)
                        } else {
                            runCatching { controller.select(key) }
                                .onSuccess { actual ->
                                    onSelected(actual)
                                    result.success(actual)
                                }
                                .onFailure { result.error("launcher_icon_change_failed", it.localizedMessage, null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
            return controller
        }
    }
}
