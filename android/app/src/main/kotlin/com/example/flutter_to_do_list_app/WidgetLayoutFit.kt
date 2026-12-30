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


/** Header width policy: two new/existing actions stay 48dp. The separate
 * launch glyph duplicates the title's open action and yields first when tight.
 * It must not reduce the title/open hit target or steal list-row space. */
internal data class WidgetHeaderFit(val launch: Boolean, val identity: Boolean, val more: Boolean) {
    companion object {
        fun agenda(width: Int, fontScale: Float, wantMore: Boolean): WidgetHeaderFit {
            val scaledTitle = kotlin.math.ceil(88f * fontScale.coerceAtLeast(1f)).toInt()
            val more = wantMore && width >= 96 + 48 + scaledTitle
            val fixed = 96 + if (more) 48 else 0 // microphone and settings
            val identity = width >= 225 && fontScale < 1.45f &&
                width - fixed >= scaledTitle + 30
            val launch = width >= fixed + 48 + scaledTitle + if (identity) 30 else 0
            return WidgetHeaderFit(launch, identity, more)
        }
    }
}

/** Launcher cells differ across brands: select by actual dp, not cell number. */
internal enum class VoiceWidgetFit { ICON, LABEL, WIDE;
    companion object {
        fun forSize(width: Int, height: Int, fontScale: Float): VoiceWidgetFit {
            val scale = fontScale.coerceAtLeast(1f)
            if (height < 48 || width < 48 + 64 * scale) return ICON
            return if (width >= 96 + 120 * scale && height >= 56 * scale) WIDE else LABEL
        }
    }
}
