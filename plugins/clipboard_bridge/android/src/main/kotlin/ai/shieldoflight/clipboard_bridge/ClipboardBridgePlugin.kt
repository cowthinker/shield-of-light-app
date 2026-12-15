package ai.shieldoflight.clipboard_bridge

import android.content.BroadcastReceiver
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class ClipboardBridgePlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context
    private var pending: Result? = null
    private var receiver: BroadcastReceiver? = null
    private val handler = Handler(Looper.getMainLooper())

    companion object {
        const val ACTION_GRABBED = "ai.shieldoflight.CLIPBOARD_GRABBED"

        @Volatile
        var panelMode: String = "claim"
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "shield/clipboard_bridge")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        complete(null)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        if (call.method == "openPanel") {
            panelMode = call.argument<String>("mode") ?: "claim"
            val intent = Intent()
            intent.setClassName(
                appContext.packageName,
                "ai.shieldoflight.shield_of_light.PanelActivity"
            )
            intent.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION or
                    Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
            )
            // A PendingIntent launch carries the strongest exemption from
            // Android's background-activity-start rules - the same reason
            // notifications can always open an app. Direct startActivity
            // from a service context is the first thing Samsung blocks.
            try {
                val pi = android.app.PendingIntent.getActivity(
                    appContext,
                    0,
                    intent,
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                        android.app.PendingIntent.FLAG_IMMUTABLE
                )
                pi.send()
                result.success(true)
            } catch (e: Exception) {
                try {
                    appContext.startActivity(intent)
                    result.success(true)
                } catch (e2: Exception) {
                    result.success(false)
                }
            }
            return
        }
        if (call.method == "panelMode") {
            result.success(panelMode)
            return
        }
        if (call.method != "grab") {
            result.notImplemented()
            return
        }
        // Fast path: a direct read (works when our app is foregrounded).
        val direct = readClipboard(appContext)
        if (!direct.isNullOrEmpty()) {
            result.success(direct)
            return
        }
        complete(null) // clear any stale request
        pending = result
        registerReceiver()
        try {
            val intent = Intent(appContext, ClipboardBridgeActivity::class.java)
            intent.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION or
                    Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
            )
            appContext.startActivity(intent)
        } catch (e: Exception) {
            complete(null)
            return
        }
        // If Android blocked the launch, no broadcast will come - do not
        // leave the caller hanging.
        handler.postDelayed({ complete(null) }, 1300)
    }

    private fun registerReceiver() {
        if (receiver != null) return
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                complete(intent?.getStringExtra("text"))
            }
        }
        val filter = IntentFilter(ACTION_GRABBED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            appContext.registerReceiver(receiver, filter)
        }
    }

    private fun complete(text: String?) {
        val r = pending ?: return
        pending = null
        r.success(text)
    }
}
