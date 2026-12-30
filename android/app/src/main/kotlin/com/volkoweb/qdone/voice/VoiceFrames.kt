package com.volkoweb.qdone.voice

import org.json.JSONArray
import kotlin.math.*

/** Decoder-only. All text events presented to Flutter are replaceable snapshots. */
internal class VoiceText {
    private val stable = StringBuilder()
    private var tentative = ""
    var committed: String = ""
        private set
    val partial: String get() = tentative
    private fun add(dst: StringBuilder, words: JSONArray) {
        for (i in 0 until words.length()) {
            val word = words.getJSONObject(i)
            val s = word.getString("text")
            if (s.isEmpty()) continue
            if (dst.isNotEmpty() && !word.optBoolean("join") && !dst.last().isWhitespace() && !s.first().isWhitespace()) dst.append(' ')
            dst.append(s)
        }
    }
    fun reduce(bytes: ByteArray?, final: Boolean): Boolean {
        requireNotNull(bytes)
        val before = committed
        val oldPartial = tentative
        // Rust returns [] for most 40 ms frames. Keep the hot path allocation-free.
        if (bytes.size != 2 || bytes[0] != 91.toByte() || bytes[1] != 93.toByte()) {
            val events = JSONArray(bytes.toString(Charsets.UTF_8))
            for (i in 0 until events.length()) {
                val e = events.getJSONObject(i)
                when (e.getString("type")) {
                    "commit", "replace" -> {
                        if (e.getString("type") == "replace") stable.clear()
                        add(stable, e.getJSONArray("words"))
                        committed = stable.toString()
                        tentative = ""
                    }
                    "partial" -> {
                        val tail = StringBuilder()
                        add(tail, e.getJSONArray("open")); add(tail, e.getJSONArray("tail"))
                        tentative = tail.toString()
                    }
                    // An EOU only describes a pause. Never send or finish from it.
                }
            }
        }
        if (final) tentative = ""
        return final || before != committed || oldPartial != tentative
    }
}

/** 24 speech-frequency bands (Hann-windowed Goertzel) and a signed 48-point envelope. */
internal object VoiceMeter {
    private const val N = 256
    private val weights = DoubleArray(N) { 0.5 - 0.5 * cos(2 * PI * it / (N - 1)) }
    private val coeff = DoubleArray(24) { 2 * cos(2 * PI * (100 * 70.0.pow(it / 23.0)) / 16000) }
    data class Frame(val level: Double, val bands: List<Double>, val wave: List<Double>)
    fun measure(x: FloatArray, size: Int): Frame {
        require(size in 1..x.size)
        val rms = sqrt((0 until size).sumOf { x[it].toDouble() * x[it] } / size)
        val wave = List(48) { j ->
            val start = j * size / 48
            val end = ((j + 1) * size / 48).coerceAtLeast(start + 1)
            var peak = 0.0
            for (i in start until end) if (abs(x[i]) > abs(peak)) peak = x[i].toDouble()
            peak.coerceIn(-1.0, 1.0)
        }
        val samples = DoubleArray(N) { i -> if (i < size) x[i] * weights[i] else 0.0 }
        val bands = List(24) { band ->
            var last = 0.0; var prev = 0.0
            val c = coeff[band]
            for (sample in samples) {
                val next = sample + c * last - prev
                prev = last; last = next
            }
            val power = max(0.0, last * last + prev * prev - c * prev * last)
            (sqrt(power) * 4 / N).coerceIn(0.0, 1.0)
        }
        return Frame(rms.coerceIn(0.0, 1.0), bands, wave)
    }
}
