package com.volkoweb.qdone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker
import java.util.concurrent.Executor

/**
 * The existing FLN boot receiver restores its OS alarm ledger immediately;
 * this worker reconciles it from the task database and current device clock.
 * None of these broadcasts is treated as a request to show an alarm.
 */
class QDoneScheduleRepairReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in repairActions) return
        val pending = goAsync()
        try {
            val input = Data.Builder()
                .putString(BackgroundWorker.DART_TASK_KEY, "qdone.notification_schedule.reconcile")
                .build()
            val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                .setInputData(input)
                .build()
            val enqueue = WorkManager.getInstance(context).enqueueUniqueWork(
                "qdone.notification_schedule.repair", ExistingWorkPolicy.REPLACE, request)
            enqueue.result.addListener(Runnable { pending.finish() }, Executor { it.run() })
        } catch (e: RuntimeException) {
            Log.w("QDoneReminders", "Repair registration deferred to periodic worker", e)
            pending.finish()
        }
    }

    private companion object {
        val repairActions = setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED",
            "android.intent.action.QUICKBOOT_POWERON",
            "com.huawei.intent.action.QUICKBOOT_POWERON",
            "com.huawei.android.intent.action.QUICKBOOT_POWERON")
    }
}
