import 'package:flutter/services.dart';

class ScreenPrivacy {
  static const MethodChannel _channel = MethodChannel('money_calendar/privacy');

  static Future<void> setSecure(bool enabled) async {
    try {
      await setSecureVerified(enabled);
    } catch (_) {
      // Desktop/widget tests and unsupported hosts intentionally ignore this.
    }
  }

  static Future<void> setSecureVerified(bool enabled) async {
    await _channel.invokeMethod<void>('setSecure', <String, Object?>{
      'enabled': enabled,
    });
  }
}
