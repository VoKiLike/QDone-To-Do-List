package com.volkoweb.qdone

import androidx.work.ExistingWorkPolicy
import androidx.work.WorkInfo
import com.dexterous.flutterlocalnotifications.QDoneRefillPolicy
import com.dexterous.flutterlocalnotifications.QDoneScheduleGate
import org.junit.Assert.*
import org.junit.Test

class ReminderRefillPolicyTest {
    @Test fun onlyTypedQDoneOneShotTriggersPostFireRefill() {
        assertTrue(QDoneRefillPolicy.ownsOneShot("qdone_tasks_v2", "qdone:v2:task-1:123", false))
        assertFalse(QDoneRefillPolicy.ownsOneShot("qdone_tasks_v2", "qdone:v2:task-1:123", true))
        assertFalse(QDoneRefillPolicy.ownsOneShot("other", "qdone:v2:task-1:123", false))
        assertTrue(QDoneRefillPolicy.ownsOneShot("qdone_tasks_v2", "qdone:v2:старый:id:42", false))
        for (invalid in listOf(null, "qdone:v2::12", "qdone:v2:x:foo",
            "qdone:v2:x:", "legacy", "qdone:v2:" + "a".repeat(8192) + ":1")) {
            assertFalse(invalid, QDoneRefillPolicy.ownsOneShot("qdone_tasks_v2", invalid, false))
        }
    }

    @Test fun imminentGapOverridesAmpleQueueAndSparseQueueDoesNotWake() {
        val now = 1_800_000_000_000L
        assertFalse(QDoneRefillPolicy.shouldRequest(0L, now, 0))
        assertTrue(QDoneRefillPolicy.shouldRequest(-1L, now, 47)) // upgraded app
        assertTrue(QDoneRefillPolicy.shouldRequest(now - 1L, now, 47))
        assertTrue(QDoneRefillPolicy.shouldRequest(now + 15 * 60_000L, now, 47))
        assertFalse(QDoneRefillPolicy.shouldRequest(now + 16 * 60_000L, now, 47))
        assertFalse(QDoneRefillPolicy.shouldRequest(now + 60 * 60_000L, now, 37))
        assertTrue(QDoneRefillPolicy.shouldRequest(now + 60 * 60_000L, now, 36))
        assertTrue(QDoneRefillPolicy.shouldRequest(now + 60 * 60_000L, now, 0))
    }

    @Test fun activeWorkReceivesAtMostOneWaitingPassInsteadOfDroppingFires() {
        assertEquals(ExistingWorkPolicy.REPLACE, FiredRefillQueuePolicy.choose(emptyList()))
        assertEquals(ExistingWorkPolicy.REPLACE, FiredRefillQueuePolicy.choose(
            listOf(WorkInfo.State.SUCCEEDED, WorkInfo.State.FAILED, WorkInfo.State.CANCELLED)))
        assertNull(FiredRefillQueuePolicy.choose(listOf(WorkInfo.State.ENQUEUED)))
        assertEquals(ExistingWorkPolicy.APPEND_OR_REPLACE,
            FiredRefillQueuePolicy.choose(listOf(WorkInfo.State.RUNNING)))
        assertNull(FiredRefillQueuePolicy.choose(
            listOf(WorkInfo.State.RUNNING, WorkInfo.State.BLOCKED)))
        assertNull(FiredRefillQueuePolicy.choose(
            listOf(WorkInfo.State.SUCCEEDED, WorkInfo.State.ENQUEUED)))
    }

    @Test fun fireDuringQueueInspectionGetsBoundedRecheck() {
        val admission = FiredRefillAdmission()
        assertTrue(admission.enter())
        assertFalse(admission.enter())
        assertTrue(admission.finishPass(allowRecheck = true))
        assertFalse(admission.enter())
        assertFalse(admission.finishPass(allowRecheck = false))
        assertTrue(admission.enter()) // no stuck queue following a burst
        admission.abort()
        assertTrue(admission.enter()) // exception path also releases admission
    }

    @Test fun schedulerLeaseSerializesEnginesAndRejectsForeignToken() {
        val gate = QDoneScheduleGate()
        val ui = Any(); val worker = Any(); val widget = Any()
        val granted = mutableListOf<Pair<String, Long>>()
        gate.acquire(ui) { granted.add("ui" to it) }
        gate.acquire(worker) { granted.add("worker" to it) }
        gate.acquire(widget) { granted.add("widget" to it) }
        assertEquals(listOf("ui"), granted.map { it.first })
        val firstToken = granted.single().second
        assertFalse(gate.release(worker, firstToken))
        assertFalse(gate.release(ui, firstToken + 1))
        assertTrue(gate.release(ui, firstToken))
        assertEquals(listOf("ui", "worker"), granted.map { it.first })
        assertTrue(gate.release(worker, granted.last().second))
        assertEquals(listOf("ui", "worker", "widget"), granted.map { it.first })
    }

    @Test fun stoppedWorkerAndDetachedWaiterCannotDeadlockOtherEngines() {
        val gate = QDoneScheduleGate()
        val worker = Any(); val deadWaiter = Any(); val ui = Any()
        val got = mutableListOf<String>()
        var doomedToken = 0L
        gate.acquire(worker) { doomedToken = it; got.add("worker") }
        gate.acquire(deadWaiter) { got.add("dead") }
        gate.acquire(ui) { got.add("ui") }
        gate.detach(deadWaiter)
        gate.detach(worker)
        assertEquals(listOf("worker", "ui"), got)
        assertFalse(gate.release(worker, doomedToken))
    }

    @Test fun deadMessengerDoesNotPoisonNextLease() {
        val gate = QDoneScheduleGate()
        gate.acquire(Any()) { throw IllegalStateException("engine stopped") }
        var granted = false
        gate.acquire(Any()) { granted = true }
        assertTrue(granted)
    }
}
