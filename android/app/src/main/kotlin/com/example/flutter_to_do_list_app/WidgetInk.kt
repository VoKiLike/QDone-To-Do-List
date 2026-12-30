package com.volkoweb.qdone

import org.json.JSONObject
import kotlin.math.roundToInt
import kotlin.math.pow
import kotlin.math.max
import kotlin.math.min

/** The sole full-width surface follows the slider linearly. Contrast backing
 * is sized to the ink, never the outer surface or a blank task row. */
internal data class WidgetInk(val frameAlpha: Int, val backingAlpha: Int) {
    /** Keep each status/label hue if possible. Move only as far toward the theme's
     * anchor ink as needed to read against either extreme wallpaper, not a global
     * switch to monochrome at one slider position. All calculations run on refresh. */
    fun readable(preferred: Int, anchor: Int, fill: Int, frameLow: Int = fill, frameHigh: Int = fill): Int {
        // Every palette's gradient is monotonic per RGB component. The two
        // endpoints over the extreme wallpapers bound all possible backings.
        fun surface(wall: Int, frame: Int) = luminance(mix(
            mix(wall, frame, frameAlpha / 255.0), fill, backingAlpha / 255.0))
        val dark = min(surface(0xff000000.toInt(), frameLow), surface(0xff000000.toInt(), frameHigh))
        val light = max(surface(0xffffffff.toInt(), frameLow), surface(0xffffffff.toInt(), frameHigh))
        for (i in 0..16) {
            val ink = mix(preferred, anchor, i / 16.0)
            val y = luminance(ink)
            val ratio = if (y in dark..light) 1.0 else
                min((max(dark, y) + 0.05) / (min(dark, y) + 0.05),
                    (max(light, y) + 0.05) / (min(light, y) + 0.05))
            if (ratio >= 4.55) return ink // headroom for 8-bit compositing
        }
        return anchor
    }

    companion object {
        private fun component(c: Int, shift: Int) = (c ushr shift) and 255
        private fun mix(a: Int, b: Int, t: Double): Int {
            fun one(s: Int) = ((1 - t) * component(a, s) + t * component(b, s)).roundToInt()
            return (255 shl 24) or (one(16) shl 16) or (one(8) shl 8) or one(0)
        }
        private val linear = DoubleArray(256) {
            val s = it / 255.0
            if (s <= 0.04045) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
        }
        private fun luminance(c: Int) = .2126 * linear[component(c, 16)] +
            .7152 * linear[component(c, 8)] + .0722 * linear[component(c, 0)]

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
internal data class WidgetDisplayPrefs(val transparency: Double, val showOverdue: Boolean, val theme: String? = null) {
    fun resolvedTheme(fallback: String, systemLight: Boolean): String =
        when (val selected = theme ?: fallback) {
            "system" -> if (systemLight) "light" else "dark"
            "light", "indigo", "turquoise", "dark" -> selected
            else -> "dark"
        }

    companion object {
        fun read(saved: String?, snapshot: String?): WidgetDisplayPrefs =
            fromDocument(saved, WidgetDaySnapshot.document(snapshot))

        fun fromDocument(saved: String?, dto: JSONObject?): WidgetDisplayPrefs {
            val settings = saved?.let { runCatching { JSONObject(it) }.getOrNull() }
            fun number(json: JSONObject?, key: String) =
                (json?.opt(key) as? Number)?.toDouble()?.takeIf { it.isFinite() }
            val t = number(settings, "widgetTransparency") ?: number(dto, "transparency") ?: 0.62
            val show = settings?.opt("widgetShowsOverdue") as? Boolean
                ?: dto?.opt("showOverdue") as? Boolean ?: true
            val named = setOf("light", "dark", "indigo", "turquoise")
            val explicit = settings?.optString("widgetColorStyle")?.takeIf { it in named }
            val app = settings?.optString("themeMode")?.takeIf { it == "system" || it in named }
            return WidgetDisplayPrefs(t.coerceIn(0.0, 1.0), show, explicit ?: app)
        }
    }
}
