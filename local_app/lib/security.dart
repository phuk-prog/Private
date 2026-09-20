import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class PinSecurity {
  static String newSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static String hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }

  static bool verify(String pin, String salt, String expectedHash) {
    return hashPin(pin, salt) == expectedHash;
  }
}
