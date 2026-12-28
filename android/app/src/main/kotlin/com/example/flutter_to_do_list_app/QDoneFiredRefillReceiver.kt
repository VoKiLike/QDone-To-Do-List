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
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Best-effort native event trigger after a QDone one-shot is posted, even if
 * Flutter is closed. WorkManager starts the existing canonical DB planner.
 * This receiver NEVER posts notifications or reconstructs tasks from payloads.
 */
class QDoneFiredRefillReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != QDoneRefillPolicy.ACTION) return
        // Coalesce simultaneous broadcasts while inspecting the real work chain.
        if (!checking.compareAndSet(false, true)) return
        val pending = goAsync()
        val app = context.applicationContext
        try {
            executor.execute {
                try {
                    val manager = WorkManager.getInstance(app)
                    val states = manager.getWorkInfosForUniqueWork(uniqueName)
                        .get(2, TimeUnit.SECONDS).map { it.state }
                    val policy = FiredRefillQueuePolicy.choose(states) ?: return@execute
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
                        .result.get(3, TimeUnit.SECONDS)
                } catch (e: Exception) {
                    if (e is InterruptedException) Thread.currentThread().interrupt()
                    Log.w("QDoneReminders", "Fired refill deferred to periodic/repair worker", e)
                } finally {
                    checking.set(false)
                    pending.finish()
                }
            }
        } catch (e: RuntimeException) {
            checking.set(false)
            pending.finish()
            Log.w("QDoneReminders", "Fired refill executor unavailable", e)
        }
    }

    private companion object {
        const val uniqueName = "qdone.notification_schedule.fired"
        val checking = AtomicBoolean(false)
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
