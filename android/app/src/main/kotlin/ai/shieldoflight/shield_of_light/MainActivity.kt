package ai.shieldoflight.shield_of_light

import android.content.Intent
import android.os.Bundle
import android.speech.RecognizerIntent
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // Ghost fix, native half (2026-12-30): see KeyboardInsetsFix.kt.
    private var keyboardInsetsFix: KeyboardInsetsFix? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        keyboardInsetsFix = KeyboardInsetsFix(window.decorView).also {
            it.install()
        }
    }

    override fun onResume() {
        super.onResume()
        keyboardInsetsFix?.requestApply()
    }

    private var deepLinkChannel: MethodChannel? = null
    private var voiceResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        appContext = applicationContext

        // App Links (v0.9.29): Dart asks once for the link that
        // launched the app and registers for later ones. The activity
        // is singleTop, so a warm link arrives through onNewIntent,
        // which also refreshes `intent` — getInitialLink therefore
        // always reads the freshest link.
        deepLinkChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shield/deeplinks")
        deepLinkChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                result.success(intent?.dataString)
            } else {
                result.notImplemented()
            }
        }

        // App version (2026-12-23): Dart reads the installed package's
        // versionName so the displayed version can never lag the build.
        registerAppInfoChannel(flutterEngine)

        // Voice filing (v0.9.29): the claim page's mic button lands
        // here; Android's own speech recognizer does the listening.
        val voiceChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shield/voice")
        voiceChannel.setMethodCallHandler { call, result ->
            if (call.method == "startVoice") {
                startVoice(result)
            } else {
                result.notImplemented()
            }
        }

        // Home-screen widget (v0.9.30 staging, native-unverified):
        // after each library refresh the Dart side pushes the live
        // counts line and the latest claim's display verdict; they
        // are stored as JSON in the files directory, where
        // ShieldWidgetProvider reads them, and any placed widget is
        // refreshed immediately.
        val widgetChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shield/widget")
        widgetChannel.setMethodCallHandler { call, result ->
            if (call.method == "updateWidget") {
                val json = call.arguments as? String
                if (json != null) {
                    try {
                        File(filesDir, "shield_widget.json").writeText(json)
                        ShieldWidgetProvider.updateAll(this)
                    } catch (e: Exception) {
                        // A failed write is never worth surfacing:
                        // the widget keeps whatever it last showed.
                    }
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = intent.dataString
        if (link != null) {
            deepLinkChannel?.invokeMethod("onLink", link)
        }
    }

    private fun startVoice(result: MethodChannel.Result) {
        if (voiceResult != null) {
            result.error("busy", "A voice prompt is already open.", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
            )
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Say the claim")
        }
        if (intent.resolveActivity(packageManager) == null) {
            result.error("unavailable", "No speech recognizer on this device.", null)
            return
        }
        voiceResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, VOICE_REQUEST)
        } catch (e: Exception) {
            voiceResult = null
            result.error("unavailable", "No speech recognizer on this device.", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VOICE_REQUEST) {
            val pending = voiceResult
            voiceResult = null
            if (pending == null) return
            if (resultCode == RESULT_OK && data != null) {
                val matches =
                    data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                pending.success(matches?.firstOrNull())
            } else {
                // Cancelled or nothing heard: not an error, just no text.
                pending.success(null)
            }
        }
    }

    companion object {
        private const val VOICE_REQUEST = 7301

        // Set by each activity before registering; the channel
        // handler needs a Context for PackageManager.
        var appContext: android.content.Context? = null

        // Shared with PanelActivity, which runs its own engine.
        fun registerAppInfoChannel(flutterEngine: FlutterEngine) {
            val ctx = appContext ?: return
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shield/appinfo")
                .setMethodCallHandler { call, result ->
                    if (call.method == "getVersionName") {
                        try {
                            val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
                            result.success(info.versionName)
                        } catch (e: Exception) {
                            result.success(null)
                        }
                    } else {
                        result.notImplemented()
                    }
                }
        }
    }
}
