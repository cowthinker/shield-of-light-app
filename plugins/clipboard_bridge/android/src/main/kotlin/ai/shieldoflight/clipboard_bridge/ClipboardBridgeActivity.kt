package ai.shieldoflight.clipboard_bridge

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle

fun readClipboard(context: Context): String? {
    return try {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = cm.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        clip.getItemAt(0).coerceToText(context)?.toString()
    } catch (e: Exception) {
        null
    }
}

/// A fully transparent activity whose only job is to exist in the
/// foreground for a moment - the one state in which Android lets an
/// app read its clipboard - then hand the text back and vanish.
class ClipboardBridgeActivity : Activity() {
    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        overridePendingTransition(0, 0)
    }

    override fun onResume() {
        super.onResume()
        if (done) return
        done = true
        val text = readClipboard(this)
        val intent = Intent(ClipboardBridgePlugin.ACTION_GRABBED)
        intent.setPackage(packageName)
        if (!text.isNullOrEmpty()) intent.putExtra("text", text)
        sendBroadcast(intent)
        finish()
        overridePendingTransition(0, 0)
    }
}
