package com.fyleon.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

// Session 20: home-screen widget "Fyleon GPS Camera" (a camera whose lens is the Fyleon logo).
// One tap opens Fyleon straight on the GPS Camera. The widget never runs anything in the background:
// it is a picture with one tap target, and updatePeriodMillis is 0.
class GpsCameraWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) manager.updateAppWidget(id, build(context, manager, id))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: android.os.Bundle) {
        manager.updateAppWidget(appWidgetId, build(context, manager, appWidgetId))
    }

    private fun build(context: Context, manager: AppWidgetManager, id: Int): RemoteViews {
        // two layouts: a small icon-only tile and a wide one with the name
        val minW = try {
            manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        } catch (e: Exception) {
            0
        }
        val layout = if (minW >= 110) R.layout.gps_camera_widget_wide else R.layout.gps_camera_widget_small
        val views = RemoteViews(context.packageName, layout)

        val open = Intent(context, MainActivity::class.java)
        open.action = FYLEON_ACTION_GPS_CAMERA
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pending = PendingIntent.getActivity(context, 7020, open, flags)
        views.setOnClickPendingIntent(R.id.gps_widget_root, pending)
        return views
    }
}
