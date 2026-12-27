package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class ReminderTapTest {
    @Test fun onlyTypedTaskPayloadIsANavigationHint() {
        assertEquals("a95f-20", ReminderTap.taskId("qdone:v2:a95f-20:123456"))
        for (invalid in listOf(null, "qdone://widget", "qdone:v2:../settings:4", "qdone:v2:x:foo",
            "qdone:v2:abc:1:0", "qdone:v2::12")) {
            assertNull(ReminderTap.taskId(invalid))
        }
    }
}
