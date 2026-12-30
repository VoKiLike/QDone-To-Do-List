package com.volkoweb.qdone.voice

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*

class VoiceFramesTest {
    private fun VoiceText.step(s: String, final: Boolean = false) = reduce(s.toByteArray(), final)

    @Test fun revisesPartialWithoutDuplicationAndDoesNotInterpretPauseAsSend() {
        val t = VoiceText()
        t.step("""[{"type":"partial","open":[{"text":"На"}],"tail":[{"text":"встречу"}]}]""")
        assertEquals("На встречу", t.partial); assertEquals("", t.committed)
        t.step("""[{"type":"commit","words":[{"text":"На"}]},{"type":"partial","open":[],"tail":[{"text":"завтра"}]},{"type":"eou","at":1.2,"p":0.95}]""")
        assertEquals("На", t.committed); assertEquals("завтра", t.partial)
        t.step("""[{"type":"commit","words":[{"text":"завтра"},{"text":",","join":true},{"text":"встреча"}]}]""", true)
        assertEquals("На завтра, встреча", t.committed); assertEquals("", t.partial)
    }
    @Test fun finishCanReplaceOrReturnEmptyAndNeverPromotesSpeculativeText() {
        val t = VoiceText()
        t.step("""[{"type":"commit","words":[{"text":"Фраза"}]},{"type":"partial","open":[{"text":"временное"}],"tail":[]}]""")
        assertFalse(t.step("[]")); assertTrue(t.step("[]", true))
        assertEquals("Фраза", t.committed); assertEquals("", t.partial)
        t.step("""[{"type":"replace","words":[{"text":"Готово"}]}]""", true)
        assertEquals("Готово", t.committed)
    }
    @Test fun realFrequenciesAreSeparatedAndSilenceHasNoFakeMotion() {
        val zero = VoiceMeter.measure(FloatArray(640), 640)
        assertEquals(0.0, zero.level, 0.0); assertTrue(zero.bands.all { it == 0.0 }); assertTrue(zero.wave.all { it == 0.0 })
        for (band in listOf(7, 18)) {
            val hz = 100 * 70.0.pow(band / 23.0)
            val pcm = FloatArray(640) { (0.25 * sin(2 * PI * it * hz / 16000)).toFloat() }
            val m = VoiceMeter.measure(pcm, pcm.size)
            assertEquals(24, m.bands.size); assertEquals(48, m.wave.size)
            assertEquals(band, m.bands.indices.maxBy { m.bands[it] }); assertTrue(m.level in 0.16..0.19)
            assertTrue(m.wave.any { it < 0 } && m.wave.any { it > 0 })
        }
    }
    @Test fun shortFinalChunkIsBounded() {
        val m = VoiceMeter.measure(floatArrayOf(-0.2f), 1)
        assertTrue(m.level in 0.19..0.21); assertEquals(48, m.wave.size); assertEquals(24, m.bands.size)
        assertTrue(m.wave.all { it in -1.0..1.0 }); assertTrue(m.bands.all { it in 0.0..1.0 })
    }
}
