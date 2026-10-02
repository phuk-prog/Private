import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ScreenPrivacy {
  static const MethodChannel _channel = MethodChannel('money_calendar/privacy');

  static Future<bool> setSecure(bool enabled) async {
    // Money Calendar is Android-only today. Non-Android/widget hosts do not
    // provide the native channel, so treat them as a no-op success.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      await _channel.invokeMethod<void>('setSecure', <String, Object?>{
        'enabled': enabled,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
