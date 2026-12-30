package com.volkoweb.qdone.voice

import java.util.UUID

/**
 * The popup carries only an unguessable short-lived token into the exported
 * launcher Activity. Raw spoken text is never in Intent data/extras, a file,
 * prefs, a widget snapshot, or logs. A process restart loses the draft.
 */
internal class VoiceWidgetHandoff(private val millis: () -> Long) {
    private data class Entry(val token: String, val text: String, val deadline: Long, val claimed: Boolean)
    private var entry: Entry? = null

    private fun active(): Entry? {
        val current = entry ?: return null
        if (millis() >= current.deadline) { entry = null; return null }
        return current
    }

    @Synchronized fun offer(text: String): String? {
        if (active() != null || text.isBlank() || text.length > MAX_TEXT) return null
        val token = UUID.randomUUID().toString()
        entry = Entry(token, text, millis() + 120_000L, false)
        return token
    }

    /** Called only by MainActivity on receipt of the explicit internal handoff intent. */
    @Synchronized fun claim(token: String?): Boolean {
        val current = active() ?: return false
        if (token == null || current.claimed || token != current.token) return false
        entry = current.copy(claimed = true)
        return true
    }

    /** Only the active assistant route may request this. Duplicate polls do nothing. */
    @Synchronized fun consume(): String? {
        val current = active() ?: return null
        if (!current.claimed) return null
        entry = null
        return current.text
    }

    @Synchronized fun revoke(token: String) {
        if (entry?.token == token && entry?.claimed == false) entry = null
    }

    @Synchronized fun expire() { active() }

    companion object {
        const val MAX_TEXT = 2000 // TaskSuggestion.maxInputLength (UTF-16)
        const val ACTION = "com.volkoweb.qdone.VOICE_WIDGET_HANDOFF"
        const val EXTRA_TOKEN = "qdone.voiceWidgetToken"
        val shared = VoiceWidgetHandoff { android.os.SystemClock.elapsedRealtime() }
    }
}
