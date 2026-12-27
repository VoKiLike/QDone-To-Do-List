package com.volkoweb.qdone

/** Only a navigation hint. A notification never executes a task mutation. */
internal object ReminderTap {
    private val payload = Regex("""qdone:v2:([\w.\-]{1,160}):([0-9]{1,12})""")
    fun taskId(raw: String?): String? =
        raw?.takeIf { it.length <= 184 }?.let { payload.matchEntire(it)?.groupValues?.get(1) }
}
