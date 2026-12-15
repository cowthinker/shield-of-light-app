package ai.shieldoflight.shield_of_light

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.TransparencyMode

/// The filing panel as a REAL activity with a transparent window, so it
/// floats over whatever app the user is in while enjoying everything an
/// overlay window is denied: clipboard access, true input focus, and a
/// normal keyboard. Runs its own Dart entrypoint (panelMain).
class PanelActivity : FlutterActivity() {
    override fun getDartEntrypointFunctionName(): String = "panelMain"

    override fun getTransparencyMode(): TransparencyMode = TransparencyMode.transparent
}
