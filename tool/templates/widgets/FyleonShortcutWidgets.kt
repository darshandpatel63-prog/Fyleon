package com.fyleon.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews

// Session 25: four home-screen widgets (Videos, Gallery, Music, Voice Recorder).
// Each one is a picture with the Fyleon logo and ONE tap target: it opens Fyleon straight on that feature.
// Nothing runs in the background (updatePeriodMillis = 0). The GPS Camera widget lives in its own file and is unchanged.
abstract class FyleonShortcutWidget : AppWidgetProvider() {
    abstract val openAction: String
    abstract val requestCode: Int
    abstract val iconRes: Int
    abstract val backgroundRes: Int
    abstract val titleRes: Int
    abstract val subtitleRes: Int

    /** The small line under the name; the Music widget shows the song that plays now. */
    open fun subtitleText(context: Context): String = context.getString(subtitleRes)

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) manager.updateAppWidget(id, build(context, manager, id))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle) {
        manager.updateAppWidget(appWidgetId, build(context, manager, appWidgetId))
    }

    private fun build(context: Context, manager: AppWidgetManager, id: Int): RemoteViews {
        // two layouts: a small icon-only tile and a wide one with the name
        val minW = try {
            manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        } catch (e: Exception) {
            0
        }
        val wide = minW >= 110
        val views = RemoteViews(context.packageName, if (wide) R.layout.fyleon_widget_wide else R.layout.fyleon_widget_small)
        views.setInt(R.id.fyleon_widget_root, "setBackgroundResource", backgroundRes)
        views.setImageViewResource(R.id.fyleon_widget_icon, iconRes)
        if (wide) {
            views.setTextViewText(R.id.fyleon_widget_title, context.getString(titleRes))
            views.setTextViewText(R.id.fyleon_widget_subtitle, subtitleText(context))
        }
        val open = Intent(context, MainActivity::class.java)
        open.action = openAction
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pending = PendingIntent.getActivity(context, requestCode, open, flags)
        views.setOnClickPendingIntent(R.id.fyleon_widget_root, pending)
        return views
    }
}

class VideoWidget : FyleonShortcutWidget() {
    override val openAction = FYLEON_ACTION_VIDEO
    override val requestCode = 7021
    override val iconRes = R.drawable.ic_widget_video
    override val backgroundRes = R.drawable.fyleon_widget_bg_video
    override val titleRes = R.string.fyleon_widget_video_title
    override val subtitleRes = R.string.fyleon_widget_subtitle
}

class GalleryWidget : FyleonShortcutWidget() {
    override val openAction = FYLEON_ACTION_GALLERY
    override val requestCode = 7022
    override val iconRes = R.drawable.ic_widget_gallery
    override val backgroundRes = R.drawable.fyleon_widget_bg_gallery
    override val titleRes = R.string.fyleon_widget_gallery_title
    override val subtitleRes = R.string.fyleon_widget_subtitle
}

class MusicWidget : FyleonShortcutWidget() {
    companion object {
        private const val PREFS = "fyleon_widget"

        /** Called from MainActivity when the song changes: stores the title (empty = nothing playing) and redraws the widget. */
        fun setNowPlaying(context: Context, title: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("now", title).apply()
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(android.content.ComponentName(context, MusicWidget::class.java))
            if (ids.isNotEmpty()) MusicWidget().onUpdate(context, mgr, ids)
        }
    }

    override fun subtitleText(context: Context): String {
        val now = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("now", "") ?: ""
        return if (now.isNotEmpty()) now else context.getString(subtitleRes)
    }


    override val openAction = FYLEON_ACTION_MUSIC
    override val requestCode = 7023
    override val iconRes = R.drawable.ic_widget_music
    override val backgroundRes = R.drawable.fyleon_widget_bg_music
    override val titleRes = R.string.fyleon_widget_music_title
    override val subtitleRes = R.string.fyleon_widget_subtitle
}

class RecorderWidget : FyleonShortcutWidget() {
    override val openAction = FYLEON_ACTION_RECORDER
    override val requestCode = 7024
    override val iconRes = R.drawable.ic_widget_recorder
    override val backgroundRes = R.drawable.fyleon_widget_bg_recorder
    override val titleRes = R.string.fyleon_widget_recorder_title
    override val subtitleRes = R.string.fyleon_widget_subtitle
}
