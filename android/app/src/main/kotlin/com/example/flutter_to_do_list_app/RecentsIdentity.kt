package com.volkoweb.qdone

/**
 * Merges two independent main-thread event streams: the launcher alias selects the art;
 * Flutter / Android supply the current task metadata. A late route write cannot replace
 * the alias, while a later icon selection cannot restore a stale title or theme color.
 *
 * The unmodified source is kept separately: never feed our own output back as platform input.
 */
internal class RecentsIdentity<D : Any>(
    private val copy: (D) -> D,
    private val decorate: (key: String, platform: D?) -> D?,
    private val publish: (D) -> Unit
) {
    private var platform: D? = null
    private var key: String? = null

    /** First restoration isn't an explicit switch and doesn't invalidate unrelated widgets. */
    fun select(next: String): Boolean {
        val switched = key != null && key != next
        key = next
        refresh()
        return switched
    }

    fun platformUpdate(source: D) {
        platform = copy(source)
        publish(key?.let { decorate(it, platform) } ?: source)
    }

    fun refresh() {
        key?.let { decorate(it, platform) }?.let(publish)
    }
}
