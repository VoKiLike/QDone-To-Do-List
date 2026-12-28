package com.volkoweb.qdone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkInfo
import androidx.work.WorkManager
import com.dexterous.flutterlocalnotifications.QDoneRefillPolicy
import dev.fluttercommunity.workmanager.BackgroundWorker
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Best-effort native event trigger after a QDone one-shot is posted, even if
 * Flutter is closed. WorkManager starts the existing canonical DB planner.
 * This receiver NEVER posts notifications or reconstructs tasks from payloads.
 */
class QDoneFiredRefillReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != QDoneRefillPolicy.ACTION) return
        // A fire during queue inspection marks the current request dirty. It
        // gets one bounded recheck, so an ENQUEUED -> RUNNING race can append
        // a successor without launching another receiver worker.
        if (!admission.enter()) return
        val pending = goAsync()
        val app = context.applicationContext
        try {
            executor.execute {
                var released = false
                try {
                    var passes = 0
                    do {
                        passes++
                        enqueueIfNeeded(app)
                        val again = admission.finishPass(allowRecheck = passes < 2)
                        if (!again) {
                            released = true
                            break
                        }
                    } while (true)
                } catch (e: Exception) {
                    if (e is InterruptedException) Thread.currentThread().interrupt()
                    Log.w("QDoneReminders", "Fired refill deferred to periodic/repair worker", e)
                } finally {
                    if (!released) admission.abort()
                    pending.finish()
                }
            }
        } catch (e: RuntimeException) {
            admission.abort()
            pending.finish()
            Log.w("QDoneReminders", "Fired refill executor unavailable", e)
        }
    }

    private fun enqueueIfNeeded(app: Context) {
        val manager = WorkManager.getInstance(app)
        val states = manager.getWorkInfosForUniqueWork(uniqueName)
            .get(1200, TimeUnit.MILLISECONDS).map { it.state }
        val policy = FiredRefillQueuePolicy.choose(states) ?: return
        val input = Data.Builder()
            .putString(BackgroundWorker.DART_TASK_KEY, "qdone.notification_schedule.reconcile")
            .putString("payload_refillSource", "postFire")
            .build()
        val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
            .setInputData(input)
            .build()
        // RUNNING -> append at most one waiting pass. ENQUEUED/BLOCKED
        // already -> no extra work. No active work -> start a new chain.
        manager.enqueueUniqueWork(uniqueName, policy, request)
            .result.get(1800, TimeUnit.MILLISECONDS)
    }

    private companion object {
        const val uniqueName = "qdone.notification_schedule.fired"
        val admission = FiredRefillAdmission()
        // No resident service or polling. The single thread expires when idle.
        val executor = ThreadPoolExecutor(0, 1, 15L, TimeUnit.SECONDS, LinkedBlockingQueue<Runnable>())
    }
}

internal object FiredRefillQueuePolicy {
    fun choose(states: List<WorkInfo.State>): ExistingWorkPolicy? {
        if (states.any { it == WorkInfo.State.ENQUEUED || it == WorkInfo.State.BLOCKED }) return null
        if (states.any { it == WorkInfo.State.RUNNING }) return ExistingWorkPolicy.APPEND_OR_REPLACE
        return ExistingWorkPolicy.REPLACE
    }
}

/** Tiny process-local admission gate: a concurrent fire gets one bounded recheck. */
internal class FiredRefillAdmission {
    private var checking = false
    private var dirty = false

    @Synchronized fun enter(): Boolean {
        if (checking) {
            dirty = true
            return false
        }
        checking = true
        dirty = false
        return true
    }

    @Synchronized fun finishPass(allowRecheck: Boolean): Boolean {
        if (dirty && allowRecheck) {
            dirty = false
            return true
        }
        // If a burst continues past the bounded second check, later alarms
        // and the independent watchdog can request another refill.
        checking = false
        dirty = false
        return false
    }

    @Synchronized fun abort() {
        checking = false
        dirty = false
    }
}
