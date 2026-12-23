package com.volkoweb.qdone

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** Versioned, read-only view of the bounded snapshot committed by Flutter. */
internal data class WidgetDaySnapshot(
    val day: String,
    val rows: JSONArray,
    val compact: Boolean,
    val transparency: Double,
    val theme: String
) {
    companion object {
        const val MAX_TASKS = 100
        // At most the current day plus three bounded buckets. Reject a corrupt
        // envelope before parsing it on a widget broadcast/launcher binder thread.
        const val MAX_CHARS = 1_000_000

        // Clip presentation only; never shorten an ID (that could target a different task).
        fun label(value: String, maxUnits: Int): String {
            if (value.length <= maxUnits) return value
            val end = if (Character.isHighSurrogate(value[maxUnits - 1])) maxUnits - 1 else maxUnits
            return value.substring(0, end)
        }

        fun localDay(date: Date = Date(), zone: TimeZone = TimeZone.getDefault()): String =
            SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { timeZone = zone }.format(date)

        /** The due minute triggers reminders, never overdue styling. ISO keys
         * from Flutter are local civil times. The old epoch is a fallback
         * for earlier snapshots; an old cached status alone proves no date. */
        fun isRowOverdue(row: JSONObject, today: LocalDate, zone: ZoneId = ZoneId.systemDefault()): Boolean {
            val state = row.optString("status")
            if (row.optBoolean("isCompleted") || state == "completed" || state == "archived") return false
            val dueDay = runCatching { LocalDateTime.parse(row.optString("dueKey")).toLocalDate() }.getOrNull()
                ?: (row.opt("dueAt") as? Number)?.let {
                    runCatching { Instant.ofEpochMilli(it.toLong()).atZone(zone).toLocalDate() }.getOrNull()
                }
            return dueDay?.isBefore(today) == true
        }

        // A stale task list must never be shown. Its appearance preference, however,
        // stays valid for the refresh affordance even before the app next opens.
        fun lastTheme(raw: String?): String =
            raw?.let { runCatching { JSONObject(it).optString("theme", "dark") }.getOrNull() }
                ?: "dark"

        private fun transparency(obj: JSONObject): Double =
            obj.optDouble("transparency", 0.62).takeIf { it.isFinite() }?.coerceIn(0.0, 1.0) ?: 0.62

        fun lastTransparency(raw: String?): Double =
            raw?.let { runCatching { transparency(JSONObject(it)) }.getOrNull() } ?: 0.62

        /** No snapshot, old schema/day, or corrupt rows => refresh, never "no tasks". */
        fun read(raw: String?, today: String): WidgetDaySnapshot? {
            return fromDocument(document(raw), today)
        }

        fun document(raw: String?): JSONObject? {
            if (raw.isNullOrBlank() || raw.length > MAX_CHARS) return null
            return runCatching { JSONObject(raw) }.getOrNull()
        }

        fun fromDocument(obj: JSONObject?, today: String): WidgetDaySnapshot? {
            if (obj == null) return null
            if (obj.optInt("v", -1) != 1) return null
            val rows = if (obj.optString("day") == today) {
                obj.optJSONArray("tasks")
            } else {
                obj.optJSONObject("days")?.optJSONArray(today)
            } ?: return null
            if (rows.length() > MAX_TASKS) return null
            for (index in 0 until rows.length()) {
                val row = rows.optJSONObject(index) ?: return null
                val id = row.optString("id")
                if (id.isBlank() || id.length > 512 || row.optString("dueKey").length > 64 || !row.has("title")) return null
            }
            return WidgetDaySnapshot(today, rows, obj.optBoolean("compact"), transparency(obj), obj.optString("theme", "dark"))
        }
    }
}
