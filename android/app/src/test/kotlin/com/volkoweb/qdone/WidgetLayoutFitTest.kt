package com.volkoweb.qdone

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetLayoutFitTest {
    @Test fun smallWidgetFitsOneFullTouchTargetWithoutFooter() {
        assertEquals(WidgetLayoutFit(1, 0), WidgetLayoutFit.rows(110, 10, false))
    }

    @Test fun agendaUsesHeightAndReservesSpaceForFooter() {
        assertEquals(WidgetLayoutFit(2, 8), WidgetLayoutFit.rows(195, 10, false))
        assertEquals(WidgetLayoutFit(2, 0), WidgetLayoutFit.rows(195, 2, false))
        assertEquals(WidgetLayoutFit(3, 7), WidgetLayoutFit.rows(235, 10, false))
    }

    @Test fun focusAndEmptyRenderNoExtraRows() {
        assertEquals(WidgetLayoutFit(1, 9), WidgetLayoutFit.rows(380, 10, true))
        assertEquals(WidgetLayoutFit(0, 0), WidgetLayoutFit.rows(115, 0, true))
    }
}
