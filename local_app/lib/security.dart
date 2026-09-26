import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

class PinSecurity {
  static const String currentAlgorithm='argon2id-v1';
  static const String legacyAlgorithm='sha256-v0';

  static final Argon2id _argon2 = Argon2id(
    memory: 19 * 1024,
    parallelism: 1,
    iterations: 2,
    hashLength: 32,
  );

  static String newSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static Future<String> hashPin(String pin, String salt) async {
    final key=await _argon2.deriveKeyFromPassword(
      password:pin,
      nonce:base64Url.decode(salt),
    );
    return base64UrlEncode(await key.extractBytes());
  }

  static bool isValidNewPin(String value) =>
      RegExp(r'^\d{6}    String pin,
    String salt,
    String expectedHash, {
    String algorithm=currentAlgorithm,
  }) async {
    if(algorithm==legacyAlgorithm){
      final actual=sha256.convert(utf8.encode('$salt:$pin')).toString();
      return _constantTimeEquals(actual,expectedHash);
    }
    if(algorithm!=currentAlgorithm)return false;
    final actual=await hashPin(pin,salt);
    return _constantTimeEquals(actual,expectedHash);
  }

  static bool _constantTimeEquals(String a,String b) {
    if(a.length!=b.length)return false;
    var diff=0;
    for(var i=0;i<a.length;i++)diff|=a.codeUnitAt(i)^b.codeUnitAt(i);
    return diff==0;
  }
}
).hasMatch(value);

  static Future<bool> verify(
    String pin,
    String salt,
    String expectedHash, {
    String algorithm=currentAlgorithm,
  }) async {
    if(algorithm==legacyAlgorithm){
      final actual=sha256.convert(utf8.encode('$salt:$pin')).toString();
      return _constantTimeEquals(actual,expectedHash);
    }
    if(algorithm!=currentAlgorithm)return false;
    final actual=await hashPin(pin,salt);
    return _constantTimeEquals(actual,expectedHash);
  }

  static bool _constantTimeEquals(String a,String b) {
    if(a.length!=b.length)return false;
    var diff=0;
    for(var i=0;i<a.length;i++)diff|=a.codeUnitAt(i)^b.codeUnitAt(i);
    return diff==0;
  }
}
