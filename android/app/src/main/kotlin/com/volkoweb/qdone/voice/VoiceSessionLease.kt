package com.volkoweb.qdone.voice

import java.util.concurrent.atomic.AtomicReference

/**
 * Main and the widget popup are distinct Flutter engines in one app process.
 * Either may request the microphone, but neither may own an AudioRecord or a
 * TinyASR session while another engine is still releasing its previous one.
 * Identity, not the caller's session number, determines ownership.
 */
internal class VoiceSessionLease {
    private val holder = AtomicReference<Any?>(null)
    fun acquire(owner: Any): Boolean = holder.compareAndSet(null, owner)
    fun release(owner: Any): Boolean = holder.compareAndSet(owner, null)
}
