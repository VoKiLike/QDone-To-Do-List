package com.volkoweb.qdone

import android.app.Activity
import android.app.ActivityOptions
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/** One explicit click template per list, not one PendingIntent per task. The body
 * opens directly from a user-launched activity, never from a background broadcast.
 * A checkbox only forwards the validated, idempotent native callback; no Flutter
 * activity, task card or window is shown for it. No permission prompts here. */
class WidgetRowActionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val uri = intent.data ?: return
            if (savedInstanceState != null) return
            // The immutable fixed-row/header intent always addresses this private,
            // stable activity. Resolve the *current* enabled alias only on tap.
            if (intent.action == HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION) {
                val allowed = uri.scheme == "qdone" && (
                    (uri.authority in setOf("home", "widget") && uri.pathSegments.isEmpty()) ||
                    (uri.authority == "focus" && uri.pathSegments.singleOrNull()?.isNotEmpty() == true)
                )
                if (allowed) launchQDone(uri)
                return
            }
            val parts = uri.pathSegments
            if (intent.action != ACTION ||
                uri.scheme != "qdone-widget" || uri.authority != "rows-click" || parts.size != 2) return
            val id = parts[0].toIntOrNull() ?: return
            if (QDoneWidgetRowsService.ownsWidget(this, id) && parts[1] == intent.getStringExtra("rowDay"))
                QDoneWidgetProvider.actOnRow(this, id, parts[1], intent)
        } catch (_: PendingIntent.CanceledException) {
            Log.w("QDoneWidget", "Widget action expired")
        } finally {
            // Theme.NoDisplay requires synchronous finish, including malformed/stale clicks.
            finish()
        }
    }

    internal fun launchQDone(uri: Uri) {
        try {
            startActivity(QDoneLauncherIcon.widgetLaunchIntent(this, uri))
        } catch (_: ActivityNotFoundException) {
            // A simultaneous icon switch may disable the resolved alias in
            // between lookup and dispatch. Resolve the new choice once.
            try {
                startActivity(QDoneLauncherIcon.widgetLaunchIntent(this, uri))
            } catch (_: ActivityNotFoundException) {
                Log.w("QDoneWidget", "No enabled app alias available")
            }
        }
    }

    companion object {
        internal fun open(context: Context, uri: Uri): PendingIntent =
            HomeWidgetLaunchIntent.getActivity(context, WidgetRowActionActivity::class.java, uri)

        private const val ACTION = "com.volkoweb.qdone.WIDGET_ROW_ACTION"
        internal fun template(context: Context, id: Int, day: String): PendingIntent {
            val target = Intent(context, WidgetRowActionActivity::class.java).setPackage(context.packageName).apply {
                action = ACTION
                data = Uri.Builder().scheme("qdone-widget").authority("rows-click")
                    .appendPath(id.toString()).appendPath(day).build()
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val options = if (Build.VERSION.SDK_INT >= 35) ActivityOptions.makeBasic().apply {
                setPendingIntentCreatorBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
            }.toBundle() else null
            return PendingIntent.getActivity(context, id, target, flags, options)
        }
    }
}
