package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId
import java.time.Instant
import java.util.Date
import java.util.TimeZone

class WidgetDaySnapshotTest {
    @Test fun overdueBeginsAtLocalMidnightEvenForStaleCachedStatuses() {
        val today = LocalDate.parse("2026-12-31")
        val tomorrow = today.plusDays(1)
        val due = JSONObject().put("dueKey", "2026-12-31T09:00").put("status", "overdue")
        assertFalse(WidgetDaySnapshot.isRowOverdue(due, today))
        assertTrue(WidgetDaySnapshot.isRowOverdue(due.put("status", "active"), tomorrow))
        assertFalse(WidgetDaySnapshot.isRowOverdue(due.put("isCompleted", true), tomorrow))
        assertFalse(WidgetDaySnapshot.isRowOverdue(due.put("isCompleted", false).put("status", "archived"), tomorrow))
    }

    @Test fun missingCivilKeyFallsBackToLocalEpochButNeverTrustsCachedOverdueFlag() {
        val timestamp = Instant.parse("2026-12-31T22:30:00Z").toEpochMilli()
        val row = JSONObject().put("dueKey", "broken").put("dueAt", timestamp).put("status", "overdue")
        val day = LocalDate.parse("2027-01-01")
        assertFalse(WidgetDaySnapshot.isRowOverdue(row, day, ZoneId.of("Europe/Kaliningrad")))
        assertTrue(WidgetDaySnapshot.isRowOverdue(row, day, ZoneId.of("UTC")))
        row.remove("dueAt")
        assertFalse(WidgetDaySnapshot.isRowOverdue(row, day))
    }

    @Test fun transparencyDefaultsClampsAndSurvivesStaleRows() {
        for ((saved, expected) in listOf("-1" to 0.0, "0.37" to 0.37, "7" to 1.0, "null" to 0.62)) {
            val raw = """{"v":1,"day":"2026-12-22","tasks":[],"transparency":$saved}"""
            assertEquals(expected, WidgetDaySnapshot.read(raw, "2026-12-22")!!.transparency, 0.00001)
            assertNull(WidgetDaySnapshot.read(raw, "2026-12-23"))
            assertEquals(expected, WidgetDaySnapshot.lastTransparency(raw), 0.00001)
        }
        assertEquals(0.62, WidgetDaySnapshot.lastTransparency(null), 0.00001)
        assertEquals(0.62, WidgetDaySnapshot.lastTransparency("{"), 0.00001)
    }

    @Test fun anOldDayOrMissingPayloadIsNotAnEmptyDay() {
        val today = "2026-12-22"
        val current = """{"v":1,"day":"2026-12-22","tasks":[],"compact":true}"""
        assertEquals(0, WidgetDaySnapshot.read(current, today)!!.rows.length())
        assertNull(WidgetDaySnapshot.read(current, "2026-12-23"))
        for (invalid in listOf(null, "[]", "{", "{}", current.replace("1,", "2,"),
            current.replace("[]", "[{}]"), current.replace("[]", "false"))) {
            assertNull(WidgetDaySnapshot.read(invalid, today))
        }
    }

    @Test fun validRowAndPreferencesSurviveWithoutAnotherRead() {
        val snapshot = WidgetDaySnapshot.read(
            """{"v":1,"day":"2026-12-22","tasks":[{"id":"a/b","title":"План: A | B"}],"compact":true,"theme":"indigo"}""",
            "2026-12-22"
        )!!
        assertEquals("a/b", snapshot.rows.getJSONObject(0).getString("id"))
        assertTrue(snapshot.compact)
        assertEquals("indigo", snapshot.theme)
    }

    @Test fun staleRefreshRetainsTheSelectedAppearanceButNotYesterdayTasks() {
        val stale = """{"v":1,"day":"2026-12-21","tasks":[{"id":"a","title":"A"}],"theme":"light"}"""
        assertNull(WidgetDaySnapshot.read(stale, "2026-12-22"))
        assertEquals("light", WidgetDaySnapshot.lastTheme(stale))
        assertEquals("dark", WidgetDaySnapshot.lastTheme(null))
    }

    @Test fun rolloverReadsOnlyTheBoundedMatchingBucketWithoutTheApp() {
        val raw = """{"v":1,"day":"2026-12-22","tasks":[{"id":"old","title":"Old"}],
            "days":{"2026-12-23":[{"id":"new","title":"New"}],"2026-12-24":[]},"theme":"turquoise"}"""
        val tomorrow = WidgetDaySnapshot.read(raw, "2026-12-23")!!
        assertEquals("new", tomorrow.rows.getJSONObject(0).getString("id"))
        assertEquals("turquoise", tomorrow.theme)
        assertEquals(0, WidgetDaySnapshot.read(raw, "2026-12-24")!!.rows.length())
        assertNull(WidgetDaySnapshot.read(raw, "2026-12-25"))
    }

    @Test fun largeListsSurviveTodayAndMidnightButCorruptOversizedListsAreRefused() {
        fun rows(n: Int) = org.json.JSONArray().apply {
            repeat(n) { put(JSONObject().put("id", "task$it").put("title", "Задача $it")) }
        }
        val root = JSONObject().put("v", 1).put("day", "2026-12-22").put("tasks", rows(74))
            .put("days", JSONObject().put("2026-12-23", rows(100)))
        assertEquals(74, WidgetDaySnapshot.read(root.toString(),"2026-12-22")!!.rows.length())
        assertEquals("task99", WidgetDaySnapshot.read(root.toString(),"2026-12-23")!!.rows.getJSONObject(99).getString("id"))
        assertNull(WidgetDaySnapshot.read(root.put("tasks", rows(101)).toString(),"2026-12-22"))
    }

    @Test fun importedDisplayTextIsBoundedWithoutBreakingUtf16OrTruncatingIdentity() {
        assertEquals("a", WidgetDaySnapshot.label("a🦉b", 2))
        assertEquals("a🦉", WidgetDaySnapshot.label("a🦉b", 3))
        val row = JSONObject().put("id","id".repeat(300)).put("title","t")
        val raw = JSONObject().put("v",1).put("day","today").put("tasks",org.json.JSONArray().put(row))
        assertNull(WidgetDaySnapshot.read(raw.toString(), "today"))
    }

    @Test fun freshnessUsesTheDeviceCalendarNotUtc() {
        val instant = Date.from(Instant.parse("2026-12-21T22:15:00Z"))
        assertEquals("2026-12-22", WidgetDaySnapshot.localDay(instant, TimeZone.getTimeZone("Europe/Kaliningrad")))
        assertEquals("2026-12-21", WidgetDaySnapshot.localDay(instant, TimeZone.getTimeZone("UTC")))
    }
}
