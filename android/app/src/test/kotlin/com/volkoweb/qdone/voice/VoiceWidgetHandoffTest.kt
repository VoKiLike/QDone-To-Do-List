package com.volkoweb.qdone.voice

import org.junit.Assert.*
import org.junit.Test

class VoiceWidgetHandoffTest {
    @Test fun noTextBeforeClaimWrongTokenOrFreshProcess() {
        var clock = 0L
        val h = VoiceWidgetHandoff { clock }
        val text = "Завтра в пятнадцать часов к врачу"
        val token = h.offer(text)!!
        assertFalse(token.contains(text))
        assertNull(h.consume())
        assertFalse(h.claim("forged"))
        assertNull(h.consume())
        assertFalse(VoiceWidgetHandoff { clock }.claim(token))
        assertTrue(h.claim(token))
        assertFalse(h.claim(token))
        assertEquals(text, h.consume())
        assertNull(h.consume())
        assertFalse(h.claim(token))
    }

    @Test fun expiredOrRevokedReceiptCannotBeReplayedAndDoesNotMaskNewOffer() {
        var clock = 0L
        val h = VoiceWidgetHandoff { clock }
        val old = h.offer("первый")!!
        assertNull(h.offer("нельзя перезаписать"))
        clock += 120_000L
        h.expire()
        assertFalse(h.claim(old))
        val next = h.offer("второй")!!
        h.revoke(old)
        assertTrue(h.claim(next))
        h.revoke(next) // launch failure cannot revoke once Activity has claimed
        assertEquals("второй", h.consume())
        val cancelled = h.offer("отмена")!!
        h.revoke(cancelled)
        assertFalse(h.claim(cancelled))
        assertNull(h.consume())
    }

    @Test fun blankAndExcessiveTextRejectedAndUtf16LimitMatchesDart() {
        val h = VoiceWidgetHandoff { 0L }
        assertNull(h.offer("   "))
        assertNull(h.offer("а".repeat(2001)))
        assertNull(h.offer("😀".repeat(1001)))
        val max = "а".repeat(2000)
        val token = h.offer(max)!!
        assertTrue(h.claim(token))
        assertEquals(max, h.consume())
    }

    @Test fun claimedReceiptAlsoExpiresBeforeConsume() {
        var clock = 0L
        val h = VoiceWidgetHandoff { clock }
        val t = h.offer("секрет")!!
        assertTrue(h.claim(t))
        clock += 120_001L
        assertNull(h.consume())
    }

    @Test fun staleOwnerCannotReleaseAnotherMicrophoneSession() {
        val lease = VoiceSessionLease()
        val main = Any()
        val widget = Any()
        assertTrue(lease.acquire(main))
        assertFalse(lease.acquire(widget))
        assertFalse(lease.release(widget))
        // A canceled main session retains the lease until native close.
        assertFalse(lease.acquire(widget))
        assertTrue(lease.release(main))
        assertTrue(lease.acquire(widget))
        assertFalse(lease.release(main))
        assertFalse(lease.acquire(main))
        assertTrue(lease.release(widget))
    }
}
