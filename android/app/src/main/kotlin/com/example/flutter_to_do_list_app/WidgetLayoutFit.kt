package com.volkoweb.qdone

/** Sizing uses host-reported dp, not device pixels or fixed columns. */
internal data class WidgetLayoutFit(val visible: Int, val overflow: Int) {
    companion object {
        fun rows(heightDp: Int, total: Int, focus: Boolean): WidgetLayoutFit {
            if (total <= 0) return WidgetLayoutFit(0, 0)
            val usable = heightDp - 58 // Padding + headline; every row is 51 dp.
            val capacity = (usable / 51).coerceIn(1, 10)
            val mayShowFooter = total > capacity && usable >= 51 + 22
            val visible = if (focus) 1 else if (mayShowFooter)
                ((usable - 22) / 51).coerceIn(1, capacity) else capacity
            val shown = minOf(total, visible)
            val overflow = if (total > shown && usable >= 51 * shown + 22) total - shown else 0
            return WidgetLayoutFit(shown, overflow)
        }
    }
}
