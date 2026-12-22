package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class RecentsIdentityTest {
    private data class Card(var title: String, val color: Int = 0, val icon: String? = null)
    private class Harness {
        var unavailable = false
        val writes = mutableListOf<Card>()
        val bridge = RecentsIdentity(
            copy = { card: Card -> card.copy() },
            decorate = { key, source ->
                if (unavailable) null else (source ?: Card("QDone Preview")).copy(icon = key)
            },
            publish = { writes.add(it) }
        )
    }

    @Test fun rapidChangesThenLateFlutterUpdateShowLastIconAndCurrentTheme() {
        val h = Harness()
        assertFalse(h.bridge.select("original"))
        assertTrue(h.bridge.select("winter"))
        assertTrue(h.bridge.select("cube_black"))
        h.bridge.platformUpdate(Card("Календарь", 17))
        assertEquals(Card("Календарь", 17, "cube_black"), h.writes.last())
        h.bridge.refresh() // Enter Recents without a new Flutter frame.
        assertEquals(Card("Календарь", 17, "cube_black"), h.writes.last())
        assertFalse(h.bridge.select("cube_black")) // Normal resume.
        assertTrue(h.bridge.select("original"))
        assertEquals(Card("Календарь", 17, "original"), h.writes.last())
    }

    @Test fun coldProcessPassesEarlyPlatformMetadataThenRestoresAliasFromPackageManager() {
        val h = Harness()
        h.bridge.refresh()
        assertTrue(h.writes.isEmpty())
        val initial = Card("QDone",123)
        h.bridge.platformUpdate(initial)
        assertSame(initial,h.writes.last())
        initial.title = "mutated by caller"
        assertFalse(h.bridge.select("inverse"))
        assertEquals(Card("QDone",123,"inverse"), h.writes.last())
    }

    @Test fun failedDecorationDoesNotDropPlatformWriteOrOverwriteLatestKey() {
        val h = Harness()
        h.bridge.select("winter")
        h.unavailable = true
        val next = Card("Меню", 9)
        h.bridge.platformUpdate(next)
        assertSame(next, h.writes.last())
        h.bridge.refresh()
        assertEquals(2, h.writes.size)
        h.unavailable = false
        h.bridge.refresh()
        assertEquals(Card("Меню",9,"winter"), h.writes.last())
    }
}
