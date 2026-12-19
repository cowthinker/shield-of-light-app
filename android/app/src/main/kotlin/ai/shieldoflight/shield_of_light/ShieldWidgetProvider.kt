package ai.shieldoflight.shield_of_light

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

// Home-screen widget (v0.9.30 staging, NATIVE-UNVERIFIED — written
// without a device or a local Android build to check it against):
// shows the node's name, the live counts line and the latest claim's
// display verdict, exactly as the Dart side last wrote them to
// files/shield_widget.json after a library refresh. Until the app has
// run once with data, the counts line reads "Open the app to refresh".
class ShieldWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    companion object {
        // Called by MainActivity after the Dart side writes fresh
        // widget data, so a placed widget updates without waiting
        // for the system's own (here disabled) update period.
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, ShieldWidgetProvider::class.java)
            )
            if (ids.isNotEmpty()) {
                ShieldWidgetProvider().onUpdate(context, manager, ids)
            }
        }

        private fun buildViews(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.shield_widget)
            var counts = "Open the app to refresh"
            var latest = ""
            try {
                val f = File(context.filesDir, "shield_widget.json")
                if (f.exists()) {
                    val j = JSONObject(f.readText())
                    val c = j.optString("counts", "")
                    if (c.isNotEmpty()) counts = c
                    latest = j.optString("latest", "")
                }
            } catch (e: Exception) {
                // Corrupt or partial file: keep the fallback text.
            }
            views.setTextViewText(R.id.widgetCounts, counts)
            views.setTextViewText(R.id.widgetLatest, latest)
            val launch = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
            if (launch != null) {
                val pending = PendingIntent.getActivity(
                    context, 0, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widgetRoot, pending)
            }
            return views
        }
    }
}
