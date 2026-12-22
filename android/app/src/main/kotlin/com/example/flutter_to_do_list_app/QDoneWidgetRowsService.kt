package com.volkoweb.qdone

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews
import android.widget.RemoteViewsService

/** Each widget ID has its own adapter; the intent contains no task data. */
class QDoneWidgetRowsService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        val id = intent.data?.lastPathSegment?.toIntOrNull() ?: AppWidgetManager.INVALID_APPWIDGET_ID
        val context = applicationContext
        return object : RemoteViewsFactory {
            @Volatile private var rows = WidgetServiceRows.empty
            private fun reload() {
                rows = if (ownsWidget(context, id)) QDoneWidgetProvider.serviceRows(context, id)
                    else WidgetServiceRows.empty
            }
            override fun onCreate() = reload()
            override fun onDataSetChanged() = reload()
            override fun getCount() = rows.keys.size
            override fun getItemId(position: Int) = rows.keys.getOrNull(position) ?: -1L
            override fun getViewAt(position: Int): RemoteViews? {
                val current = rows
                return if (position in current.keys.indices) current.render(position) else null
            }
            override fun getLoadingView(): RemoteViews? = null
            override fun getViewTypeCount() = 2 // normal list or wide table
            override fun hasStableIds() = true
            override fun onDestroy() { rows = WidgetServiceRows.empty }
        }
    }

    companion object {
        fun intent(context: Context, id: Int) = Intent(context, QDoneWidgetRowsService::class.java).apply {
            data = Uri.Builder().scheme("qdone-widget").authority("rows").appendPath(id.toString()).build()
        }
        internal fun ownsWidget(context: Context, id: Int): Boolean =
            id != AppWidgetManager.INVALID_APPWIDGET_ID && AppWidgetManager.getInstance(context)
                .getAppWidgetInfo(id)?.provider == ComponentName(context, QDoneWidgetProvider::class.java)
    }
}

internal data class WidgetServiceRows(val keys: List<Long>, val render: (Int) -> RemoteViews?) {
    companion object { val empty = WidgetServiceRows(emptyList()) { null } }
}
