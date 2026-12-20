package ai.shieldoflight.shield_of_light

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

// Home-screen widget (v0.9.30, device-proven in the .30 pass;
// latest-verdict block added v0.9.32, native side unverified until
// the .32 device slate): shows the node's name, the live counts
// line and the latest verdict — the claim's own words, its display
// verdict and confidence — exactly as the Dart side last wrote
// them to files/shield_widget.json after a library refresh. The
// tap opens that claim through the App Links route; until the app
// has run once with data, the counts line reads
// "Open the app to refresh" and the tap just opens the app.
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
            var claim = ""
            var meta = latest
            var number = 0
            try {
                val f2 = File(context.filesDir, "shield_widget.json")
                if (f2.exists()) {
                    val j2 = JSONObject(f2.readText())
                    claim = j2.optString("latestClaim", "")
                    val m = j2.optString("latestMeta", "")
                    if (m.isNotEmpty()) meta = m
                    number = j2.optInt("latestNumber", 0)
                }
            } catch (e: Exception) {
                // Partial data: the counts/latest lines still stand.
            }
            views.setTextViewText(
                R.id.widgetLatestClaim,
                if (claim.isNotEmpty()) "\u201C$claim\u201D" else ""
            )
            views.setViewVisibility(
                R.id.widgetLatestLabel,
                if (claim.isNotEmpty()) View.VISIBLE else View.GONE
            )
            views.setTextViewText(R.id.widgetLatest, meta)
            val tap: Intent? = if (number > 0) {
                Intent(
                    Intent.ACTION_VIEW,
                    Uri.parse("https://shieldoflight.net/check/$number")
                ).setPackage(context.packageName)
            } else {
                context.packageManager
                    .getLaunchIntentForPackage(context.packageName)
            }
            if (tap != null) {
                val pending = PendingIntent.getActivity(
                    context, number, tap,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widgetRoot, pending)
            }
            return views
        }
    }
}
