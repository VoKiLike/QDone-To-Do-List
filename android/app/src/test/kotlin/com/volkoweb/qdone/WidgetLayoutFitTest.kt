package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class WidgetLayoutFitTest {
    @Test fun smallWidgetFitsOneFullTouchTargetWithoutFooter() {
        assertEquals(WidgetLayoutFit(0, 1, 0, 10), WidgetLayoutFit.rows(110, 10, false))
    }

    @Test fun agendaUsesHeightWithoutSacrificingLastRowToFooter() {
        assertEquals(WidgetLayoutFit(0, 3, 0, 4), WidgetLayoutFit.rows(195, 10, false))
        assertEquals(WidgetLayoutFit(0, 2, 0, 1), WidgetLayoutFit.rows(195, 2, false))
        assertEquals(WidgetLayoutFit(0, 4, 0, 3), WidgetLayoutFit.rows(244, 10, false))
    }

    @Test fun pagingAfterResizeOrTaskRemovalCannotShowAnEmptyPage() {
        assertEquals(WidgetLayoutFit(8, 2, 2, 3), WidgetLayoutFit.rows(245, 10, false, 9))
        assertEquals(WidgetLayoutFit(0, 1, 0, 1), WidgetLayoutFit.rows(245, 1, false, 2))
    }

    @Test fun everyAgendaRowIsReachableExactlyOnceAcrossAllWidgetHeights() {
        for (height in 115..400) for (count in 1..10) {
            val first = WidgetLayoutFit.rows(height, count, false)
            val actual = (0 until first.pages).flatMap { page ->
                val fit = WidgetLayoutFit.rows(height, count, false, page)
                (fit.start until fit.start + fit.visible).toList()
            }
            assertEquals((0 until count).toList(), actual)
        }
    }

    @Test fun optionalColumnNamesNeverDisplaceAnotherTask() {
        val tight = WidgetLayoutFit.rows(244, 10, false)
        assertEquals(4, tight.visible)
        assertFalse(tight.fitsLegend(244))
        assertTrue(tight.fitsLegend(256))
    }

    @Test fun focusAndEmptyRenderNoExtraRows() {
        assertEquals(WidgetLayoutFit(0, 1, 0, 1), WidgetLayoutFit.rows(380, 10, true))
        assertEquals(WidgetLayoutFit(0, 0, 0, 0), WidgetLayoutFit.rows(115, 0, true))
    }
}
