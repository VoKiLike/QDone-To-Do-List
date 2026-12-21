package com.volkoweb.qdone

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Changes only launcher aliases. The real activity/deep-link target remains enabled. */
internal class QDoneLauncherIcon(private val context: Context) {
    private val manager get() = context.packageManager

    private fun component(key: String) = ComponentName(
        context.packageName,
        "com.volkoweb.qdone.Launcher${aliases.getValue(key)}"
    )

    private fun selected(): String {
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

    companion object {
        private const val ORIGINAL = "original"
        private val aliases = linkedMapOf(
            "inverse" to "Inverse",
            "winter" to "Winter",
            "accent" to "Accent",
            "cube_black" to "CubeBlack",
            "cube_white" to "CubeWhite",
            ORIGINAL to "Original"
        )

        fun install(context: Context, messenger: BinaryMessenger) {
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
                                .onSuccess { result.success(it) }
                                .onFailure { result.error("launcher_icon_change_failed", it.localizedMessage, null) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }
}
