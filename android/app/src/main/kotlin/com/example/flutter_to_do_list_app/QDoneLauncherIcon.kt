package com.volkoweb.qdone

import android.app.ActivityManager.TaskDescription
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import android.content.pm.PackageManager
import android.os.Build
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.util.Log
import java.util.concurrent.Executors
import java.io.File
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Persist desired identity separately; Android package aliases still determine which one can launch. */
internal class QDoneLauncherIcon(private val context: Context) {
    private val manager get() = context.packageManager

    private fun component(key: String) = ComponentName(
        context.packageName,
        "com.volkoweb.qdone.Launcher${aliases.getValue(key)}"
    )

    private val savedKey = File(context.filesDir, "qdone-launcher-v2.key")
    private fun saved(): String? = runCatching {
        savedKey.readText().takeIf { it in aliases }
    }.getOrNull()

    private fun writeKey(key: String) {
        val temp = File.createTempFile("launcher-", ".tmp", context.filesDir)
        try {
            temp.outputStream().use { out -> out.write(key.toByteArray(Charsets.UTF_8)); out.fd.sync() }
            Os.rename(temp.absolutePath, savedKey.absolutePath)
        } finally {
            temp.delete()
        }
    }

    private fun enabled(key: String) = when (manager.getComponentEnabledSetting(component(key))) {
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> key == ORIGINAL
        else -> false
    }

    internal fun selected(): String {
        val wanted = saved()
        return wanted?.takeIf(::enabled) ?: aliases.keys.firstOrNull(::enabled) ?: ORIGINAL
    }

    // Migrate an existing Preview choice from the actual enabled alias, never
    // use the activity that opened this task as the choice. Repair interrupted
    // pre-33 sequential switches without publishing the previous key.
    fun restore(onReady: (String) -> Unit) {
        worker.execute {
            runCatching { select(saved() ?: selected()) }
                .onSuccess { key -> main.post { onReady(key) } }
                .onFailure { Log.w("QDoneIdentity", "Could not reconcile launcher aliases", it) }
        }
    }

    private fun select(key: String): String {
        require(key in aliases) { "Unknown QDone launcher icon." }
        val previous = saved()
        // Record intent first: if an OEM interrupts the sequential switch,
        // next foreground entry finishes the requested switch, not the old one.
        if (previous != key) writeKey(key)
        try {
            setComponents(key)
        } catch (e: Exception) {
            if (previous != null && previous != key) {
                runCatching { writeKey(previous); setComponents(previous) }
            }
            throw e
        }
        return key
    }

    private fun setComponents(key: String) {
        val ordered = listOf(key) + aliases.keys.filterNot { it == key }
        val flags = PackageManager.DONT_KILL_APP
        val desired = ordered.map {
            component(it) to if (it == key) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }.filter { (c, state) ->
            val actual = manager.getComponentEnabledSetting(c)
            val effective = if (actual != PackageManager.COMPONENT_ENABLED_STATE_DEFAULT) actual
                else if (c == component(ORIGINAL)) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            effective != state
        }
        if (desired.isNotEmpty() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            manager.setComponentEnabledSettings(desired.map { (component, state) ->
                PackageManager.ComponentEnabledSetting(component, state, flags)
            })
        } else {
            // Ensure a launchable icon even if an old OEM launcher interrupts the switch.
            for ((component, state) in desired) {
                manager.setComponentEnabledSetting(component, state, flags)
            }
        }
        check(enabled(key)) { "Android did not enable the selected alias." }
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

    companion object {
        private const val ORIGINAL = "original"
        // Serialize restore and switches across Activity instances. Neither
        // fsync nor PackageManager batch work belongs on Flutter's UI thread.
        private val worker = Executors.newSingleThreadExecutor()
        private val main = Handler(Looper.getMainLooper())

        /** Resolve at click time. A widget PendingIntent itself must not target
         * a seasonal alias that a later icon selection may disable. */
        fun widgetLaunchIntent(context: Context, uri: Uri): Intent {
            val controller = QDoneLauncherIcon(context)
            return Intent(HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION, uri).apply {
                component = controller.component(controller.selected())
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
        }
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
                            worker.execute {
                                runCatching { controller.select(key) }
                                    .onSuccess { actual -> main.post {
                                        onSelected(actual)
                                        result.success(actual)
                                    } }
                                    .onFailure { error -> main.post {
                                        result.error("launcher_icon_change_failed", error.localizedMessage, null)
                                    } }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
            return controller
        }
    }
}
