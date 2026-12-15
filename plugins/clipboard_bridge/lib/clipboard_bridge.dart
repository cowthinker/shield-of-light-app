import 'package:flutter/services.dart';

/// Bridge to the one context Android trusts with the clipboard: a
/// foreground activity of this app. From the overlay, grab() flashes a
/// transparent activity that reads the clipboard and hands the text
/// back; if Android blocks the launch, it simply returns null.
class ClipboardBridge {
  static const MethodChannel _channel =
      MethodChannel('shield/clipboard_bridge');

  /// Open the filing panel as a real (translucent) activity of the
  /// app. Returns false when Android blocks the launch, so callers can
  /// fall back gracefully.
  static Future<bool> openPanel(String mode) async {
    try {
      return await _channel
              .invokeMethod<bool>('openPanel', <String, String>{'mode': mode}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// The mode ('claim' or 'bait') the panel was last opened with.
  static Future<String> panelMode() async {
    try {
      return await _channel.invokeMethod<String>('panelMode') ?? 'claim';
    } catch (_) {
      return 'claim';
    }
  }

  static Future<String?> grab() async {
    try {
      final String? text = await _channel
          .invokeMethod<String>('grab')
          .timeout(const Duration(milliseconds: 1800),
              onTimeout: () => null);
      final String t = (text ?? '').trim();
      return t.isEmpty ? null : t;
    } catch (_) {
      return null;
    }
  }
}
