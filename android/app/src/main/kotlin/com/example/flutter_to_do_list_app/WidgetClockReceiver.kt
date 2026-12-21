package com.volkoweb.qdone

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.util.Calendar

/**
 * No Flutter process/SQLite startup at midnight. A single inexact non-wakeup
 * alarm asks the launcher to render the next cached civil day; Android may
 * defer it while asleep. The launcher periodic redraw is a second trigger.
 */
class WidgetClockReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in allowedActions) return
        val manager = AppWidgetManager.getInstance(context)
        val provider = ComponentName(context, QDoneWidgetProvider::class.java)
        QDoneWidgetProvider.render(context, manager, manager.getAppWidgetIds(provider))
    }

    companion object {
        private const val MIDNIGHT = "com.volkoweb.qdone.widget.MIDNIGHT"
        private val allowedActions = setOf(
            MIDNIGHT, Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
        )

        private fun pending(context: Context, flag: Int): PendingIntent? =
            PendingIntent.getBroadcast(
                context, 3410,
                Intent(context, WidgetClockReceiver::class.java).setAction(MIDNIGHT),
                PendingIntent.FLAG_IMMUTABLE or flag,
            )

        fun scheduleMidnight(context: Context) {
            val calendar = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 1)
                set(Calendar.MILLISECOND, 0)
            }
            val alarm = context.getSystemService(AlarmManager::class.java)
            val target = pending(context, PendingIntent.FLAG_UPDATE_CURRENT)
            if (alarm != null && target != null) {
                alarm.set(AlarmManager.RTC, calendar.timeInMillis, target)
            }
        }

        fun cancelMidnight(context: Context) {
            val target = pending(context, PendingIntent.FLAG_NO_CREATE) ?: return
            context.getSystemService(AlarmManager::class.java)?.cancel(target)
            target.cancel()
        }
    }
}
