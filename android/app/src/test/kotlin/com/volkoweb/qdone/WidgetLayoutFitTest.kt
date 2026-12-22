package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class WidgetLayoutFitTest {
    @Test fun smallPlanShowsOneFullInteractiveRowBeforeScrolling() {
        assertEquals(WidgetLayoutFit(1, true), WidgetLayoutFit.rows(110, 74, false))
    }
    @Test fun tallerWidgetFitsTheSameDensityWithoutFooter() {
        assertEquals(WidgetLayoutFit(4, true), WidgetLayoutFit.rows(244, 74, false))
        assertEquals(WidgetLayoutFit(3, false), WidgetLayoutFit.rows(195, 3, false))
    }
    @Test fun scrollEnablesOnlyOnOverflowForEmptyShortResizedAndFocusWidgets() {
        for (height in 115..400) for (count in 0..100) {
            val fit = WidgetLayoutFit.rows(height, count, false)
            assertEquals(count > ((height - 48) / 48), fit.scroll)
            assertEquals(minOf(count, (height - 48) / 48), fit.visible)
            val focus = WidgetLayoutFit.rows(height, count, true)
            assertFalse(focus.scroll)
            assertEquals(minOf(count, 1), focus.visible)
        }
    }
    @Test fun sharedLegendNeverCostsAVisibleSlot() {
        val tight = WidgetLayoutFit.rows(244, 10, false)
        assertFalse(tight.fitsLegend(244))
        assertTrue(tight.fitsLegend(256))
    }
    @Test fun modernSmallUsesInlineBut74RowsAndOlderAndroidUseService() {
        for (api in 24..36) for (count in 1..100)
            assertEquals(api >= 31 && count <= 16, WidgetListPolicy.inline(api, count))
    }
    @Test fun adapterKeysSurviveInsertionsAndDistinguishOccurrences() {
        val keys = (0 until 74).map { WidgetListPolicy.stableId("task$it", "2026-12-23T09:00") }
        assertEquals(74, keys.distinct().size)
        assertEquals(keys.last(), WidgetListPolicy.stableId("task73", "2026-12-23T09:00"))
        assertNotEquals(keys.last(), WidgetListPolicy.stableId("task73", "2026-12-24T09:00"))
    }
    @Test fun mutableTemplateOnlyRoutesTheTwoRecognisedActionsForTheExactCurrentRow() {
        fun ok(action: String, key: String = "a/b", due: String? = "slot", state: String = "0", can: Boolean = true) =
            WidgetListPolicy.matches(action, key, due, state, "a/b", "slot", false, can)
        assertTrue(ok("open")); assertTrue(ok("toggle")); assertTrue(ok("open", can = false))
        assertFalse(ok("arbitrary")); assertFalse(ok("toggle", key = "another"))
        assertFalse(ok("toggle", due = null)); assertFalse(ok("toggle", state = "1"))
        assertFalse(ok("toggle", can = false)); assertFalse(ok("open", due = "moved"))
    }
}
