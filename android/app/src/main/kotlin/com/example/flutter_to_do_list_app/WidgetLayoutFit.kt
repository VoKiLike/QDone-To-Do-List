package com.volkoweb.qdone

/** A list that already fits remains naturally sized; no opaque filler or fake scroll. */
internal data class WidgetLayoutFit(val visible: Int, val scroll: Boolean) {
    fun fitsLegend(heightDp: Int): Boolean = heightDp - 48 - visible * 48 >= 16
    companion object {
        fun rows(heightDp: Int, total: Int, focus: Boolean): WidgetLayoutFit {
            if (total <= 0) return WidgetLayoutFit(0, false)
            if (focus) return WidgetLayoutFit(1, false)
            val capacity = ((heightDp - 48) / 48).coerceIn(1, 16)
            return WidgetLayoutFit(minOf(total, capacity), total > capacity)
        }
    }
}

/** API 31+ small data sets may be sent directly; older or long lists are lazy. */
internal object WidgetListPolicy {
    fun inline(api: Int, count: Int) = api >= 31 && count in 1..16
    fun matches(action: String, key: String, due: String?, state: String, rowKey: String,
                rowDue: String?, rowDone: Boolean, toggleable: Boolean): Boolean =
        (action == "open" || action == "toggle") && key == rowKey && due == rowDue &&
        state == (if (rowDone) "1" else "0") && (action == "open" || toggleable)

    fun stableId(id: String, due: String?): Long {
        // Non-secret list identity. Do not use String.hashCode (32 bits) or the
        // position, which changes when earlier items are completed/removed.
        var value = -3750763034362895579L
        for (c in "${id.length}:$id:${due.orEmpty()}") value = (value xor c.code.toLong()) * 1099511628211L
        return value
    }
}
