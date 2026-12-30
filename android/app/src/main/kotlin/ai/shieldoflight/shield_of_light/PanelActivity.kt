package ai.shieldoflight.shield_of_light

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine

/// The filing panel as a REAL activity with a transparent window, so it
/// floats over whatever app the user is in while enjoying everything an
/// overlay window is denied: clipboard access, true input focus, and a
/// normal keyboard. Runs its own Dart entrypoint (panelMain).
class PanelActivity : FlutterActivity() {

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

    override fun getDartEntrypointFunctionName(): String = "panelMain"

    override fun getTransparencyMode(): TransparencyMode = TransparencyMode.transparent

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Same version channel as MainActivity: panel filings carry
        // X-App-Version too, and it must be the installed version.
        MainActivity.appContext = applicationContext
        MainActivity.registerAppInfoChannel(flutterEngine)
    }
}
