package com.volkoweb.qdone.voice


internal object VoiceNative {
    val available: Boolean by lazy { runCatching { System.loadLibrary("qdone_voice"); supported() }.getOrDefault(false) }
    private external fun supported(): Boolean
    external fun open(asr: String, vad: String): Long
    external fun push(handle: Long, audio: FloatArray, count: Int): ByteArray?
    external fun finish(handle: Long): ByteArray?
    external fun close(handle: Long)
}
