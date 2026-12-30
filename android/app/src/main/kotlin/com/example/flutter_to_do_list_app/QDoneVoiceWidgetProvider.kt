package com.volkoweb.qdone

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.volkoweb.qdone.voice.VoiceWidgetActivity
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * A single foreground capture action. This provider never opens the mic,
 * launches the model, reads tasks, or starts a service while rendering.
 */
class QDoneVoiceWidgetProvider : HomeWidgetProvider() {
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

    companion object {
        internal fun render(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            widgetData: SharedPreferences = HomeWidgetPlugin.getData(context)
        ) {
            if (ids.isEmpty()) return
            val (theme, transparency) = QDoneWidgetProvider.widgetAppearance(context, widgetData)
            val palette = QDoneWidgetProvider.WidgetPalette.forTheme(context, theme)
            val ink = WidgetInk.from(transparency)
            val readable = palette.readable(ink)
            val config = context.resources.configuration
            val landscape = config.orientation == Configuration.ORIENTATION_LANDSCAPE
            for (id in ids) {
                val options = manager.getAppWidgetOptions(id)
                val width = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH
                    else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 48)
                val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                    else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 48)
                val fit = VoiceWidgetFit.forSize(width, height, config.fontScale)
                val views = RemoteViews(context.packageName,
                    if (fit == VoiceWidgetFit.ICON) R.layout.qdone_voice_widget_compact
                    else R.layout.qdone_voice_widget)
                QDoneWidgetProvider.background(views, R.id.voice_widget_frame, palette.frame, ink.frameAlpha)
                views.setInt(R.id.voice_widget_tap, "setBackgroundResource", palette.action)
                views.setImageViewResource(R.id.voice_widget_mic, palette.voiceGlyph)
                views.setImageViewResource(R.id.voice_widget_mark,
                    if (palette.isLight) R.drawable.qdone_widget_q_mark_light else R.drawable.qdone_widget_q_mark)
                views.setInt(R.id.voice_widget_mark_back, "setColorFilter", palette.fill)
                views.setInt(R.id.voice_widget_mark_back, "setImageAlpha", ink.backingAlpha)
                views.setInt(R.id.voice_widget_badge_back, "setColorFilter", palette.fill)
                // The compact Q badge intentionally occludes just its small
                // overlap with the mark. On labelled layouts use normal ink.
                views.setInt(R.id.voice_widget_badge_back, "setImageAlpha",
                    if (fit == VoiceWidgetFit.ICON) 255 else ink.backingAlpha)
                // No text in a 1x1 cell; on wider hosts the entire surface is
                // still one accessible action, not separate tiny hit areas.
                if (fit != VoiceWidgetFit.ICON) {
                    val wide = fit == VoiceWidgetFit.WIDE
                    val scale = config.fontScale.coerceAtLeast(1f)
                    val fullLabel = wide || width >= 48 + 90 * scale
                    val caption = wide || (fullLabel && height >= 48 * scale)
                    views.setTextViewText(R.id.voice_widget_title, context.getString(
                        if (fullLabel) R.string.widget_voice_name else R.string.widget_voice_label))
                    views.setTextViewText(R.id.voice_widget_caption, context.getString(
                        if (wide) R.string.widget_voice_caption else R.string.widget_voice_caption_short))
                    views.setTextColor(R.id.voice_widget_title, palette.text)
                    views.setTextColor(R.id.voice_widget_caption, readable.muted)
                    QDoneWidgetProvider.contrastPlate(views, R.id.voice_widget_title_back, palette.fill, ink.backingAlpha)
                    QDoneWidgetProvider.contrastPlate(views, R.id.voice_widget_caption_back, palette.fill, ink.backingAlpha)
                    views.setViewVisibility(R.id.voice_widget_caption_group, if (caption) View.VISIBLE else View.GONE)
                    views.setViewVisibility(R.id.voice_widget_left_mic_group, if (wide) View.GONE else View.VISIBLE)
                    views.setViewVisibility(R.id.voice_widget_mark_group, if (wide) View.VISIBLE else View.GONE)
                    views.setViewVisibility(R.id.voice_widget_right_mic_group, if (wide) View.VISIBLE else View.GONE)
                    views.setImageViewResource(R.id.voice_widget_mic_right, palette.voiceGlyph)
                    views.setInt(R.id.voice_widget_badge_right_back, "setColorFilter", palette.fill)
                    views.setInt(R.id.voice_widget_badge_right_back, "setImageAlpha", ink.backingAlpha)
                }
                views.setOnClickPendingIntent(R.id.voice_widget_tap,
                    VoiceWidgetActivity.pendingIntent(context, "voice", id))
                manager.updateAppWidget(id, views)
            }
        }
    }
}
