package com.volkoweb.qdone

/** All row actions remain 48dp. Page controls live in the header, never steal a row. */
internal data class WidgetLayoutFit(val start: Int, val visible: Int, val page: Int, val pages: Int) {
    companion object {
        fun rows(heightDp: Int, total: Int, focus: Boolean, requestedPage: Int = 0): WidgetLayoutFit {
            if (total <= 0) return WidgetLayoutFit(0, 0, 0, 0)
            if (focus) return WidgetLayoutFit(0, 1, 0, 1)
            val capacity = ((heightDp - 52) / 48).coerceIn(1, 10)
            val pages = (total + capacity - 1) / capacity
            val page = requestedPage.coerceIn(0, pages - 1)
            val start = page * capacity
            return WidgetLayoutFit(start, minOf(capacity, total - start), page, pages)
        }
    }
}
