package ai.shieldoflight.shield_of_light

import android.os.Build
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsAnimation

/**
 * The native half of the ghost fix (2026-12-30).
 *
 * Flutter 3.50.3 can restore a stale keyboard inset after the app
 * returns from the background: viewInsets.bottom goes back to the
 * keyboard's height with no keyboard on screen, and every Scaffold
 * body lays out short by that amount over a black void
 * (flutter#191156; fixed upstream in the 3.52 beta, in no stable
 * yet as of 2026-12-30). The Dart half,
 * _StaleKeyboardInsetGuard in main.dart, refuses to lay out around
 * such an inset; this half repairs the engine's value itself by
 * asking Android to re-apply the insets it actually has now (IME
 * hidden) once each IME animation has ended — after the engine's
 * stale re-dispatch, which happens at animation end — and again on
 * resume for returns that run no animation.
 *
 * The callback sits on the decor view and continues into the
 * subtree, so the Flutter view's own insets handling is untouched.
 * Remove this file, its installs in MainActivity/PanelActivity and
 * the Dart guard once the build toolchain is a stable Flutter
 * containing flutter#191453.
 */
class KeyboardInsetsFix(private val decorView: View) {

    private val applyInsets = Runnable { decorView.requestApplyInsets() }

    fun install() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        decorView.setWindowInsetsAnimationCallback(
            object : WindowInsetsAnimation.Callback(
                DISPATCH_MODE_CONTINUE_ON_SUBTREE
            ) {
                override fun onProgress(
                    insets: WindowInsets,
                    runningAnimations: MutableList<WindowInsetsAnimation>
                ): WindowInsets = insets

                override fun onEnd(animation: WindowInsetsAnimation) {
                    if (animation.typeMask and WindowInsets.Type.ime() == 0) {
                        return
                    }
                    // Posted, not run inline: this must land after
                    // the engine's own end-of-animation dispatch.
                    decorView.post(applyInsets)
                }
            }
        )
    }

    /** Re-apply the real insets now and once more after the return
     *  transition settles, covering resumes with no IME animation. */
    fun requestApply() {
        decorView.post(applyInsets)
        decorView.postDelayed(applyInsets, 450)
    }
}
