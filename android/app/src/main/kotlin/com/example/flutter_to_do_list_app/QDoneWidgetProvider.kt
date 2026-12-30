package com.volkoweb.qdone

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Paint
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.volkoweb.qdone.voice.VoiceWidgetActivity
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

class QDoneWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        render(context, appWidgetManager, appWidgetIds, widgetData)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        render(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    override fun onDisabled(context: Context) {
        WidgetClockReceiver.cancelMidnight(context)
        super.onDisabled(context)
    }

    companion object {
        private const val SNAPSHOT_KEY = "qdone_widget_snapshot_v1"
        private val dayFormatter = DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag("ru"))

        private data class State(val snapshot: WidgetDaySnapshot?, val rows: List<WidgetTask>?,
                                 val ink: WidgetInk, val palette: WidgetPalette, val now: LocalDateTime)

        private fun load(context: Context, widgetData: SharedPreferences): State {
            val raw = runCatching { widgetData.getString(SNAPSHOT_KEY, null) }.getOrNull()
                ?.takeIf { it.length <= WidgetDaySnapshot.MAX_CHARS }
            val now = LocalDateTime.now()
            // The same bounded envelope supplies rows, transparency and fallback
            // palette. Do not parse three days of rows twice on a launcher tap.
            val doc = WidgetDaySnapshot.document(raw)
            val snapshot = WidgetDaySnapshot.fromDocument(doc, now.toLocalDate().toString())
            val display = displayPrefs(context, doc)
            val ink = WidgetInk.from(display.transparency)
            val palette = WidgetPalette.forTheme(context, resolvedTheme(context, display,
                snapshot?.theme ?: doc?.optString("theme", "dark") ?: "dark"))
            val rows = snapshot?.rows?.let { values ->
                (0 until values.length()).map { WidgetTask.fromJson(values.getJSONObject(it), now) }
                    .filter { display.showOverdue || !it.overdue }
            }
            return State(snapshot, rows, ink, palette, now)
        }

        private fun displayPrefs(context: Context, doc: JSONObject?): WidgetDisplayPrefs {
            val settings = runCatching {
                context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .getString("flutter.qdone.settings.v1", null)
            }.getOrNull()
            return WidgetDisplayPrefs.fromDocument(settings, doc)
        }

        private fun resolvedTheme(context: Context, display: WidgetDisplayPrefs, fallback: String): String {
            val systemLight = (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_NO
            return display.resolvedTheme(fallback, systemLight)
        }

        /** Voice widget, its foreground capture, and Plan/Focus use one color choice.
         * Appearance is independent of task rows and never opens SQLite or the model. */
        internal fun widgetAppearance(
            context: Context,
            widgetData: SharedPreferences = HomeWidgetPlugin.getData(context)
        ): Pair<String, Double> {
            val doc = WidgetDaySnapshot.document(
                runCatching { widgetData.getString(SNAPSHOT_KEY, null) }.getOrNull()
            )
            val display = displayPrefs(context, doc)
            return resolvedTheme(context, display, doc?.optString("theme", "dark") ?: "dark") to
                display.transparency
        }

        private data class Metrics(val height: Int, val width: Int, val wide: Boolean,
                                   val largeText: Boolean, val table: Boolean, val fontScale: Float)

        private fun metrics(context: Context, manager: AppWidgetManager, id: Int, state: State): Metrics {
            val options = manager.getAppWidgetOptions(id)
            val config = context.resources.configuration
            val landscape = config.orientation == Configuration.ORIENTATION_LANDSCAPE
            val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 115)
            val width = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH
                else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180)
            val largeText = config.fontScale >= 1.45f
            val table = state.snapshot?.compact == false && !state.rows.isNullOrEmpty() &&
                width >= 315 * config.fontScale.coerceAtLeast(1f) && height >= 133 && !largeText
            return Metrics(height, width, width >= 225, largeText, table, config.fontScale)
        }

        @Suppress("DEPRECATION")
        internal fun render(context: Context, manager: AppWidgetManager, ids: IntArray,
                            widgetData: SharedPreferences = HomeWidgetPlugin.getData(context)) {
            if (ids.isEmpty()) return
            val state = load(context, widgetData)
            val identity = QDoneLauncherIcon.widgetArtwork(context)
            for (id in ids) {
                val m = metrics(context, manager, id, state)
                val count = state.rows?.size ?: 0
                val fit = WidgetLayoutFit.rows(m.height, count, state.snapshot?.compact == true)
                val header = WidgetHeaderFit.agenda(m.width, m.fontScale, fit.scroll && m.table)
                manager.updateAppWidget(id, buildViews(context, id, state.snapshot, state.rows,
                    fit, state.palette, state.now, m.wide, m.largeText, m.table,
                    m.table && !fit.scroll && fit.fitsLegend(m.height), state.ink, identity, header))
                if (fit.scroll && !WidgetListPolicy.inline(Build.VERSION.SDK_INT, count))
                    manager.notifyAppWidgetViewDataChanged(id, R.id.widget_list)
            }
            WidgetClockReceiver.scheduleMidnight(context)
        }

        private fun buildViews(
            context: Context,
            widgetId: Int,
            snapshot: WidgetDaySnapshot?,
            rows: List<WidgetTask>?,
            fit: WidgetLayoutFit,
            palette: WidgetPalette,
            now: LocalDateTime,
            wide: Boolean,
            largeText: Boolean,
            table: Boolean,
            labels: Boolean,
            ink: WidgetInk,
            identity: Int?,
            header: WidgetHeaderFit
        ): RemoteViews {
            val views = RemoteViews(context.packageName,
                if (fit.scroll) R.layout.qdone_widget_scroll else R.layout.qdone_widget)
            // On a very bright or dark wallpaper every label keeps contrast.
            // Empty space is not backed a second time (including empty/focus).
            val inkPalette = palette.readable(ink)
            background(views, R.id.widget_back, palette.frame, ink.frameAlpha)
            for (id in intArrayOf(R.id.widget_headline_back, R.id.widget_day_label_back,
                R.id.widget_status_back, R.id.widget_more_back, R.id.widget_col_time_back, R.id.widget_col_title_back,
                R.id.widget_col_category_back)) {
                contrastPlate(views, id, palette.fill, ink.backingAlpha)
            }
            views.setInt(R.id.widget_header_rule, "setBackgroundColor", (palette.text and 0x00FFFFFF) or 0x30000000)
            views.setViewVisibility(R.id.widget_table_labels, if (labels) View.VISIBLE else View.GONE)
            if (table) {
                for (id in intArrayOf(R.id.widget_col_time, R.id.widget_col_category, R.id.widget_col_title))
                    views.setTextColor(id, palette.text)
            }
            for (id in intArrayOf(R.id.widget_open_app,
                R.id.widget_status, R.id.widget_more)) {
                views.setInt(id, "setBackgroundResource", palette.action)
            }
            // The launcher owns pressed/focused events. The 48dp hit area passes those
            // states to its glyph; tint only the face so the narrow contrast edge survives.
            views.setImageViewResource(R.id.widget_launch_ink, palette.launchGlyph)
            views.setImageViewResource(R.id.widget_open_menu_ink, palette.settingsGlyph)
            views.setImageViewResource(R.id.widget_mic_ink, palette.voiceGlyph)
            views.setViewVisibility(R.id.widget_launch, if (header.launch) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(R.id.widget_mic,
                VoiceWidgetActivity.pendingIntent(context, "agenda", widgetId))
            views.setTextColor(R.id.widget_headline, palette.text)
            views.setTextColor(R.id.widget_day_label, inkPalette.muted)
            views.setTextColor(R.id.widget_status_ink, palette.text)
            views.setTextColor(R.id.widget_more_ink, inkPalette.accent)
            views.setViewVisibility(R.id.widget_identity, if (header.identity) View.VISIBLE else View.GONE)
            val markInset = if (identity == null) (3 * context.resources.displayMetrics.density + 0.5f).toInt() else 0
            views.setViewPadding(R.id.widget_title, markInset, markInset, markInset, markInset)
            views.setViewVisibility(R.id.widget_title_back, if (identity == null) View.VISIBLE else View.GONE)
            if (identity == null) {
                views.setImageViewResource(R.id.widget_title_back, R.drawable.qdone_widget_mark_back)
                views.setInt(R.id.widget_title_back, "setColorFilter", palette.fill)
                views.setInt(R.id.widget_title_back, "setImageAlpha", ink.backingAlpha)
            }
            views.setImageViewResource(R.id.widget_title,
                identity ?: if (palette.isLight) R.drawable.qdone_widget_q_mark_light else R.drawable.qdone_widget_q_mark)
            views.setTextViewText(R.id.widget_headline, context.getString(
                if (snapshot?.compact == true) R.string.widget_focus else R.string.widget_today
            ))
            views.setTextViewText(R.id.widget_day_label, dayFormatter.format(now))
            views.setViewVisibility(R.id.widget_day_label, if (largeText) View.GONE else View.VISIBLE)

            views.setViewVisibility(R.id.widget_day_label_back, if (largeText) View.GONE else View.VISIBLE)

            val openPlan = open(context, Uri.parse("qdone://home"))
            views.setOnClickPendingIntent(R.id.widget_open_app, openPlan)
            views.setOnClickPendingIntent(R.id.widget_launch, openPlan)
            views.setOnClickPendingIntent(R.id.widget_open_menu, open(context, Uri.parse("qdone://widget")))
            views.setOnClickPendingIntent(R.id.widget_status, openPlan)
            views.removeAllViews(R.id.widget_rows)

            if (snapshot == null || rows.isNullOrEmpty()) {
                views.setViewVisibility(R.id.widget_rows, View.GONE)
                views.setViewVisibility(R.id.widget_more, View.GONE)
                views.setViewVisibility(R.id.widget_status, View.VISIBLE)
                val message = context.getString(
                    if (snapshot == null) R.string.widget_refresh_today else R.string.widget_empty_today)
                views.setTextViewText(R.id.widget_status_ink, message)
                views.setContentDescription(R.id.widget_status, message)
                return views
            }

            views.setViewVisibility(R.id.widget_status, View.GONE)
            val showCount = header.more
            views.setViewVisibility(R.id.widget_more, if (showCount) View.VISIBLE else View.GONE)
            if (showCount) {
                views.setTextViewText(R.id.widget_more_ink, "↕ ${rows.size}")
                views.setContentDescription(R.id.widget_more, context.getString(R.string.widget_scroll_count, rows.size))
                views.setOnClickPendingIntent(R.id.widget_more, openPlan)
            }
            views.setViewVisibility(R.id.widget_rows, if (fit.scroll) View.GONE else View.VISIBLE)
            if (fit.scroll) {
                views.setPendingIntentTemplate(R.id.widget_list,
                    WidgetRowActionActivity.template(context, widgetId, snapshot.day))
                if (WidgetListPolicy.inline(Build.VERSION.SDK_INT, rows.size) && Build.VERSION.SDK_INT >= 31) {
                    val items = RemoteViews.RemoteCollectionItems.Builder().setHasStableIds(true).setViewTypeCount(2)
                    rows.forEachIndexed { index, item ->
                        items.addItem(item.stableId(), buildRow(context, item, snapshot, inkPalette, palette,
                            wide, largeText, table, item.endsGroup(rows.getOrNull(index + 1)), ink, collection = true))
                    }
                    views.setRemoteAdapter(R.id.widget_list, items.build())
                } else {
                    // A legacy or large list is loaded on demand, not marshalled in one giant update.
                    @Suppress("DEPRECATION")
                    views.setRemoteAdapter(R.id.widget_list, QDoneWidgetRowsService.intent(context, widgetId))
                }
            } else {
                val visibleRows = rows.take(fit.visible)
                visibleRows.forEachIndexed { index, item ->
                    views.addView(R.id.widget_rows, buildRow(context, item, snapshot, inkPalette, palette,
                        wide, largeText, table, item.endsGroup(visibleRows.getOrNull(index + 1)), ink, collection = false))
                }
            }
            return views
        }

        private fun buildRow(
            context: Context,
            item: WidgetTask,
            snapshot: WidgetDaySnapshot,
            palette: WidgetPalette,
            trim: WidgetPalette,
            wide: Boolean,
            largeText: Boolean,
            table: Boolean,
            showDivider: Boolean,
            ink: WidgetInk,
            collection: Boolean
        ): RemoteViews {
            val row = RemoteViews(context.packageName,
                when {
                    table -> R.layout.qdone_widget_row_table
                    snapshot.compact -> R.layout.qdone_widget_row_compact
                    else -> R.layout.qdone_widget_row
                })
            contrastPlate(row, R.id.widget_task_title_back, palette.fill, ink.backingAlpha)
            contrastPlate(row, R.id.widget_task_meta_back, palette.fill, ink.backingAlpha)
            if (table) {
                contrastPlate(row, R.id.widget_task_time_back, palette.fill, ink.backingAlpha)
                contrastPlate(row, R.id.widget_task_category_back, palette.fill, ink.backingAlpha)
            }
            val state = when {
                item.done -> context.getString(R.string.widget_task_completed)
                item.overdue -> context.getString(R.string.widget_task_overdue)
                else -> null
            }
            val meta = listOfNotNull(state, item.time.takeIf { it.isNotBlank() },
                item.category.takeIf { wide && !snapshot.compact && it.isNotBlank() }).joinToString(" · ")
            row.setTextViewText(R.id.widget_task_title, item.title)
            row.setTextColor(R.id.widget_task_title, if (item.done) palette.muted else palette.text)
            val visibleMeta = if (table && item.overdue && !item.done)
                context.getString(R.string.widget_late_short) else if (table) state.orEmpty() else meta
            val stateInk = when {
                item.done -> palette.success
                item.overdue -> palette.warning
                else -> palette.accent
            }
            val trimInk = when {
                item.done -> trim.success
                item.overdue -> trim.warning
                else -> trim.accent
            }
            row.setInt(R.id.widget_state_mark, "setColorFilter", trimInk)
            row.setInt(R.id.widget_toggle_disc, "setColorFilter", palette.fill)
            row.setInt(R.id.widget_toggle_disc, "setImageAlpha", ink.backingAlpha)
            row.setTextViewText(R.id.widget_task_meta, visibleMeta)
            if (table) {
                row.setTextViewText(R.id.widget_task_time, item.time)
                row.setTextViewText(R.id.widget_task_category, item.category)
                row.setTextColor(R.id.widget_task_time, stateInk)
                row.setTextColor(R.id.widget_task_category, palette.text)
            }
            row.setTextColor(R.id.widget_task_meta, when {
                item.done -> palette.success
                item.overdue -> palette.warning
                else -> palette.muted
            })
            row.setInt(R.id.widget_task_title, "setPaintFlags",
                if (item.done) Paint.ANTI_ALIAS_FLAG or Paint.STRIKE_THRU_TEXT_FLAG else Paint.ANTI_ALIAS_FLAG)
            row.setInt(R.id.widget_task_content, "setBackgroundResource", palette.action)
            row.setInt(R.id.widget_rule, "setBackgroundColor", (palette.text and 0x00FFFFFF) or 0x32000000)
            row.setViewVisibility(R.id.widget_rule, if (showDivider) View.VISIBLE else View.GONE)
            row.setContentDescription(R.id.widget_task_content, listOf(item.title, meta).joinToString(". "))
            row.setViewVisibility(R.id.widget_task_meta, if (largeText || visibleMeta.isBlank()) View.GONE else View.VISIBLE)
            row.setViewVisibility(R.id.widget_task_meta_back, if (largeText || visibleMeta.isBlank()) View.GONE else View.VISIBLE)
            if (collection) {
                row.setOnClickFillInIntent(R.id.widget_task_content, item.fillIn("open", snapshot.day))
            } else row.setOnClickPendingIntent(R.id.widget_task_content,
                open(context, Uri.Builder().scheme("qdone").authority("focus").appendPath(item.id).build()))
            row.setViewVisibility(R.id.widget_toggle_area, if (item.canToggle) View.VISIBLE else if (table) View.INVISIBLE else View.GONE)
            if (item.canToggle) {
                row.setInt(R.id.widget_task_done, "setBackgroundResource", palette.toggleFeedback)
                row.setImageViewResource(R.id.widget_task_done,
                    if (item.done) R.drawable.qdone_widget_check_checked else R.drawable.qdone_widget_check_ready)
                row.setInt(R.id.widget_task_done, "setColorFilter", if (item.done) palette.success else palette.muted)
                row.setContentDescription(R.id.widget_task_done, context.getString(
                    if (item.done) R.string.widget_restore_task else R.string.widget_complete_task,
                    item.title
                ))
                if (collection) row.setOnClickFillInIntent(R.id.widget_task_done, item.fillIn("toggle", snapshot.day))
                else row.setOnClickPendingIntent(R.id.widget_task_done, toggleIntent(context, item, snapshot.day))
            }
            return row
        }

        /** Recreates the list from private storage after process death or launcher rebinding. */
        internal fun serviceRows(context: Context, id: Int): WidgetServiceRows {
            val state = load(context, HomeWidgetPlugin.getData(context))
            val snapshot = state.snapshot ?: return WidgetServiceRows.empty
            val rows = state.rows ?: return WidgetServiceRows.empty
            if (snapshot.compact || rows.isEmpty()) return WidgetServiceRows.empty
            val m = metrics(context, AppWidgetManager.getInstance(context), id, state)
            val readable = state.palette.readable(state.ink)
            return WidgetServiceRows(rows.map { it.stableId() }) { i ->
                buildRow(context, rows[i], snapshot, readable, state.palette, m.wide, m.largeText,
                    m.table, rows[i].endsGroup(rows.getOrNull(i + 1)), state.ink, collection = true)
            }
        }

        internal fun actOnRow(activity: WidgetRowActionActivity, widgetId: Int, day: String, request: Intent) {
            val state = load(activity, HomeWidgetPlugin.getData(activity))
            val manager = AppWidgetManager.getInstance(activity)
            val current = state.snapshot
            if (current == null || current.day != day) {
                render(activity, manager, intArrayOf(widgetId))
                return
            }
            val key = request.getStringExtra("task") ?: return
            val due = request.getStringExtra("due")
            val done = request.getStringExtra("state") ?: return
            val operation = request.getStringExtra("op") ?: return
            val item = state.rows?.firstOrNull {
                WidgetListPolicy.matches(operation, key, due, done, it.id, it.dueKey, it.done, it.canToggle)
            }
            if (item == null) {
                render(activity, manager, intArrayOf(widgetId))
                return
            }
            when (operation) {
                "open" -> activity.launchQDone(Uri.Builder().scheme("qdone").authority("focus").appendPath(item.id).build())
                "toggle" -> if (item.canToggle) toggleIntent(activity, item, current.day).send()
            }
        }

        internal fun contrastPlate(views: RemoteViews, id: Int, fill: Int, alpha: Int) {
            views.setImageViewResource(id, R.drawable.qdone_widget_ink_plate)
            views.setInt(id, "setColorFilter", fill)
            views.setInt(id, "setImageAlpha", alpha)
        }

        internal fun background(views: RemoteViews, viewId: Int, drawable: Int, alpha: Int) {
            views.setImageViewResource(viewId, drawable)
            views.setInt(viewId, "setImageAlpha", alpha)
        }

        private fun open(context: Context, uri: Uri): PendingIntent =
            WidgetRowActionActivity.open(context, uri)

        private fun toggleIntent(context: Context, item: WidgetTask, day: String): PendingIntent {
            val uri = Uri.Builder().scheme("qdone").authority("toggle")
                .appendPath(item.id)
                .appendQueryParameter("day", day)
                .appendQueryParameter("done", if (item.done) "1" else "0")
                .apply { item.dueKey?.let { appendQueryParameter("due", it) } }
                .build()
            return HomeWidgetBackgroundIntent.getBroadcast(context, uri)
        }
    }

    private data class WidgetTask(
        val id: String,
        val title: String,
        val time: String,
        val category: String,
        val overdue: Boolean,
        val done: Boolean,
        val canToggle: Boolean,
        val dueKey: String?
    ) {
        fun endsGroup(next: WidgetTask?) =
            next != null && (done != next.done || overdue != next.overdue)
        fun stableId() = WidgetListPolicy.stableId(id, dueKey)
        fun fillIn(op: String, day: String) = Intent().putExtra("rowDay", day).putExtra("op", op).putExtra("task", id).putExtra("due", dueKey)
            .putExtra("state", if (done) "1" else "0")

        companion object {
            fun fromJson(json: JSONObject, now: LocalDateTime): WidgetTask {
                val status = json.optString("status")
                val dueKey = json.optString("dueKey").takeIf { it.isNotBlank() }
                val overdue = WidgetDaySnapshot.isRowOverdue(json, now.toLocalDate())
                return WidgetTask(
                    json.getString("id"), WidgetDaySnapshot.label(json.optString("title"), 240),
                    WidgetDaySnapshot.label(json.optString("time"), 16),
                    WidgetDaySnapshot.label(json.optString("category"), 60), overdue,
                    json.optBoolean("isCompleted", status == "completed" || status == "archived"),
                    json.optBoolean("canToggle", true), dueKey
                )
            }
        }
    }

    internal data class WidgetPalette(
        val isLight: Boolean,
        val frame: Int,
        val fill: Int,
        val frameLow: Int,
        val frameHigh: Int,
        val action: Int,
        val launchGlyph: Int,
        val settingsGlyph: Int,
        val toggleFeedback: Int,
        val text: Int,
        val muted: Int,
        val accent: Int,
        val warning: Int,
        val success: Int
    ) {
        val voiceGlyph: Int get() = when (launchGlyph) {
            R.drawable.qdone_widget_light_launch -> R.drawable.qdone_widget_light_voice
            R.drawable.qdone_widget_indigo_launch -> R.drawable.qdone_widget_indigo_voice
            R.drawable.qdone_widget_turquoise_launch -> R.drawable.qdone_widget_turquoise_voice
            else -> R.drawable.qdone_widget_graphite_voice
        }

        fun readable(ink: WidgetInk): WidgetPalette {
            fun label(color: Int) = ink.readable(color, text, fill, frameLow, frameHigh)
            return copy(muted = label(muted), warning = label(warning), success = label(success), accent = label(accent))
        }
        companion object {
            private fun c(hex: String) = Color.parseColor("#" + hex)

            fun forTheme(context: Context, theme: String) = when (theme) {
                "light" -> WidgetPalette(true,
                    R.drawable.qdone_widget_light_frame,
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_light_ink_surface),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_light_gradient_low),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_light_gradient_high), R.drawable.qdone_widget_light_action,
                    R.drawable.qdone_widget_light_launch, R.drawable.qdone_widget_light_settings,
                    R.drawable.qdone_widget_light_check_feedback,
                    c("1B1B1D"), c("515151"), c("242426"), c("873C19"), c("17664B"))
                "indigo" -> WidgetPalette(false,
                    R.drawable.qdone_widget_indigo_frame,
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_indigo_ink_surface),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_indigo_gradient_low),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_indigo_gradient_high), R.drawable.qdone_widget_indigo_action,
                    R.drawable.qdone_widget_indigo_launch, R.drawable.qdone_widget_indigo_settings,
                    R.drawable.qdone_widget_indigo_check_feedback,
                    c("F7F3FC"), c("C3B9D8"), c("C8B3FF"), c("F3A66B"), c("67D7B2"))
                "turquoise" -> WidgetPalette(false,
                    R.drawable.qdone_widget_turquoise_frame,
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_turquoise_ink_surface),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_turquoise_gradient_low),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_turquoise_gradient_high), R.drawable.qdone_widget_turquoise_action,
                    R.drawable.qdone_widget_turquoise_launch, R.drawable.qdone_widget_turquoise_settings,
                    R.drawable.qdone_widget_turquoise_check_feedback,
                    c("F0F9FA"), c("B0CBD0"), c("7CE6E0"), c("F1A261"), c("61D5A9"))
                else -> WidgetPalette(false,
                    R.drawable.qdone_widget_graphite_frame,
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_graphite_ink_surface),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_graphite_gradient_low),
                    androidx.core.content.ContextCompat.getColor(context, R.color.widget_graphite_gradient_high), R.drawable.qdone_widget_graphite_action,
                    R.drawable.qdone_widget_graphite_launch, R.drawable.qdone_widget_graphite_settings,
                    R.drawable.qdone_widget_graphite_check_feedback,
                    c("F3F6FC"), c("ADB8D0"), c("80D9F6"), c("F2A05B"), c("5DD6AC"))
            }
        }
    }
}
