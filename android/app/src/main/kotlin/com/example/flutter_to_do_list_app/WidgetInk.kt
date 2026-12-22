package com.volkoweb.qdone

import org.json.JSONObject
import kotlin.math.roundToInt

/** The sole full-width surface follows the slider linearly. Contrast backing
 * is sized to the ink, never the outer surface or a blank task row. */
internal data class WidgetInk(val frameAlpha: Int, val backingAlpha: Int) {
    companion object {
        fun from(transparency: Double): WidgetInk {
            val t = (if (transparency.isFinite()) transparency else 0.62).coerceIn(0.0, 1.0)
            val density = 1.0 - t
            return WidgetInk((255 * density).roundToInt(),
                (178 + 77 * density * density * density).roundToInt())
        }
    }
}

/** An older asynchronous list refresh cannot roll back newer preferences.
 * The snapshot carries fallback settings for migrations and cold starts. */
internal data class WidgetDisplayPrefs(val transparency: Double, val showOverdue: Boolean) {
    companion object {
        fun read(saved: String?, snapshot: String?): WidgetDisplayPrefs {
            val settings = saved?.let { runCatching { JSONObject(it) }.getOrNull() }
            val dto = snapshot?.let { runCatching { JSONObject(it) }.getOrNull() }
            fun number(json: JSONObject?, key: String) =
                (json?.opt(key) as? Number)?.toDouble()?.takeIf { it.isFinite() }
            val t = number(settings, "widgetTransparency") ?: number(dto, "transparency") ?: 0.62
            val show = settings?.opt("widgetShowsOverdue") as? Boolean
                ?: dto?.opt("showOverdue") as? Boolean ?: true
            return WidgetDisplayPrefs(t.coerceIn(0.0, 1.0), show)
        }
    }
}
