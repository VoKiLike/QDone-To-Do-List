package com.volkoweb.qdone

/** All row actions remain 48dp. Page controls live in the header, never steal a row. */
internal data class WidgetLayoutFit(val start: Int, val visible: Int, val page: Int, val pages: Int) {
    /** Optional column names must never cost a task slot. */
    fun fitsLegend(heightDp: Int): Boolean = heightDp - HEADER_DP - visible * ROW_DP >= LEGEND_DP

    companion object {
        private const val HEADER_DP = 48
        private const val ROW_DP = 48
        private const val LEGEND_DP = 16
        fun rows(heightDp: Int, total: Int, focus: Boolean, requestedPage: Int = 0): WidgetLayoutFit {
            if (total <= 0) return WidgetLayoutFit(0, 0, 0, 0)
            if (focus) return WidgetLayoutFit(0, 1, 0, 1)
            val capacity = ((heightDp - HEADER_DP) / ROW_DP).coerceIn(1, 10)
            val pages = (total + capacity - 1) / capacity
            val page = requestedPage.coerceIn(0, pages - 1)
            val start = page * capacity
            return WidgetLayoutFit(start, minOf(capacity, total - start), page, pages)
        }
    }
}
