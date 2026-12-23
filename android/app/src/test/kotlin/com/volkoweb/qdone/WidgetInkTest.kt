package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*

class WidgetInkTest {
    @Test fun freshSettingsWinEvenWhenATaskRefreshCompletesLate() {
        val snapshot = """{"transparency":0.1,"showOverdue":true}"""
        assertEquals(WidgetDisplayPrefs(1.0, false), WidgetDisplayPrefs.read(
            """{"widgetTransparency":1,"widgetShowsOverdue":false}""", snapshot))
        assertEquals(WidgetDisplayPrefs(0.1, true), WidgetDisplayPrefs.read("{", snapshot))
        assertEquals(WidgetDisplayPrefs(0.62, true), WidgetDisplayPrefs.read("{}", null))
        assertEquals(WidgetDisplayPrefs(0.1, false), WidgetDisplayPrefs.read(
            """{"widgetShowsOverdue":false}""", snapshot))
    }
    @Test fun paletteOverrideHonorsTheSettingsEvenBeforeSnapshotRefresh() {
        assertEquals("light", WidgetDisplayPrefs.read(
            """{"themeMode":"indigo","widgetColorStyle":"light"}""", """{"theme":"dark"}""").theme)
        for (setting in listOf("follow", "unrecognised")) {
            assertEquals("system", WidgetDisplayPrefs.read(
                """{"themeMode":"system","widgetColorStyle":"$setting"}""", null).theme)
        }
        assertNull(WidgetDisplayPrefs.read(null, """{"theme":"turquoise"}""").theme)
    }

    @Test fun emptySpaceFollowsTheSliderButInkKeepsADifferentCurve() {
        val alphas = (0..100).map { WidgetInk.from(it / 100.0) }
        assertEquals(WidgetInk(255,255), alphas.first())
        assertEquals(WidgetInk(97,182), alphas[62])
        assertEquals(WidgetInk(0,178), alphas.last())
        for ((a,b) in alphas.zipWithNext()) {
            assertTrue(b.frameAlpha < a.frameAlpha)
            assertTrue(b.backingAlpha <= a.backingAlpha)
            assertTrue(b.backingAlpha >= b.frameAlpha)
        }
    }
    @Test fun inkContrastOnBlackAndWhiteWallpaperAtEachSliderStop() {
        fun rgb(hex: String) = hex.chunked(2).map { it.toInt(16) / 255.0 }
        fun lum(c: List<Double>) = c.map { if(it <= .04045) it / 12.92 else ((it+.055)/1.055).pow(2.4) }
            .zip(listOf(.2126,.7152,.0722)).sumOf { (x,y) -> x*y }
        for (scheme in listOf(
                "FCFCFB E7E7E5 FCFCFB 1B1B1D 515151 242426 873C19 17664B",
                "10182B 10182B 1D2A46 F3F6FC ADB8D0 80D9F6 F2A05B 5DD6AC",
                "2A2047 4C2AA5 754FDC F7F3FC C3B9D8 C8B3FF F3A66B 67D7B2",
                "102A33 075467 147E8E F0F9FA B0CBD0 7CE6E0 F1A261 61D5A9")) {
            val palette = scheme.split(" ")
            for (i in 0..100) for (wallpaper in listOf(0.0,1.0)) for (frame in palette.slice(1..2)) {
                val ink = WidgetInk.from(i / 100.0)
                fun composite(under: Double, over: Double, alpha: Int) =
                    ((under * (255-alpha) + over * alpha).roundToInt()) / 255.0
                val fill = rgb(palette[0])
                val back = lum(rgb(frame).mapIndexed { j, v ->
                    composite(composite(wallpaper, v, ink.frameAlpha), fill[j], ink.backingAlpha)
                })
                for (foreground in palette.drop(3)) {
                    fun packed(hex: String) = (0xff000000L or hex.toLong(16)).toInt()
                    val corrected = ink.readable(packed(foreground), packed(palette[3]), packed(palette[0]), packed(palette[1]), packed(palette[2]))
                    if (i == 0) assertEquals(packed(foreground), corrected)
                    val fg = lum(rgb("%06x".format(corrected and 0xffffff)))
                    assertTrue("$scheme @ $i $foreground", (max(fg,back)+.05)/(min(fg,back)+.05) >= 4.5)
                }
            }
        }
    }
}
