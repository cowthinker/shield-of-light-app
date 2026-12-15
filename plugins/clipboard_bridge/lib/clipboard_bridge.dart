import 'package:flutter/services.dart';

/// Bridge to the one context Android trusts with the clipboard: a
/// foreground activity of this app. From the overlay, grab() flashes a
/// transparent activity that reads the clipboard and hands the text
/// back; if Android blocks the launch, it simply returns null.
class ClipboardBridge {
  static const MethodChannel _channel =
      MethodChannel('shield/clipboard_bridge');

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
