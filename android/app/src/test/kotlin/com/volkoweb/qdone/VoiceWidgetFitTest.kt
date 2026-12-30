package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class VoiceWidgetFitTest {
    @Test fun smallWidgetIsOneIconAndLargerWidgetsRevealLabels() {
        assertEquals(VoiceWidgetFit.ICON, VoiceWidgetFit.forSize(48, 48, 1f))
        assertEquals(VoiceWidgetFit.ICON, VoiceWidgetFit.forSize(100, 72, 1f))
        assertEquals(VoiceWidgetFit.LABEL, VoiceWidgetFit.forSize(128, 62, 1f))
        assertEquals(VoiceWidgetFit.WIDE, VoiceWidgetFit.forSize(220, 64, 1f))
        assertEquals(VoiceWidgetFit.LABEL, VoiceWidgetFit.forSize(300, 48, 1f))
    }

    @Test fun fontScalingPreservesTheCompactActionWithoutClippingLabels() {
        assertEquals(VoiceWidgetFit.ICON, VoiceWidgetFit.forSize(140, 62, 1.6f))
        assertEquals(VoiceWidgetFit.LABEL, VoiceWidgetFit.forSize(220, 64, 1.6f))
        assertEquals(VoiceWidgetFit.WIDE, VoiceWidgetFit.forSize(300, 100, 1.6f))
    }

    @Test fun smallPlanAndFocusKeepTheTitleMicAndSettingsActions() {
        for (width in 160..600) for (scale in listOf(1f, 1.3f, 1.6f, 2f)) {
            for (wantMore in listOf(false, true)) {
                val h = WidgetHeaderFit.agenda(width, scale, wantMore)
                val occupied = 96 + (if (h.launch) 48 else 0) + (if (h.more) 48 else 0)
                assertTrue("title/open hit target: width=$width scale=$scale fit=$h",
                    width - occupied >= 48)
                if (h.more) assertTrue(wantMore)
            }
        }
        assertEquals(WidgetHeaderFit(false, false, false), WidgetHeaderFit.agenda(160, 1f, false))
        assertTrue(WidgetHeaderFit.agenda(315, 1f, true).more)
        assertTrue(WidgetHeaderFit.agenda(360, 1f, true).identity)
    }

    @Test fun themeResolutionKeepsTheSameStoredPreferenceForBothWidgets() {
        val explicit = WidgetDisplayPrefs(0.65, true, "indigo")
        assertEquals("indigo", explicit.resolvedTheme("dark", true))
        val system = WidgetDisplayPrefs(0.65, true, "system")
        assertEquals("light", system.resolvedTheme("indigo", true))
        assertEquals("dark", system.resolvedTheme("indigo", false))
        assertEquals("turquoise", WidgetDisplayPrefs(0.65, true).resolvedTheme("turquoise", false))
        assertEquals("dark", WidgetDisplayPrefs(0.65, true).resolvedTheme("unsupported", true))
    }
}
