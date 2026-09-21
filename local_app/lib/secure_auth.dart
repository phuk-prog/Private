import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class SecureAuth {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();
  static const _hashKey='money_calendar_pin_hash';
  static const _saltKey='money_calendar_pin_salt';
  static const _databaseKey='money_calendar_database_hex_key';

  static Future<void> saveVerifier(String hash,String salt) async {
    await _storage.write(key:_hashKey,value:hash);
    await _storage.write(key:_saltKey,value:salt);
  }

  static Future<Map<String,String>?> readVerifier() async {
    final hash=await _storage.read(key:_hashKey);
    final salt=await _storage.read(key:_saltKey);
    if(hash==null||salt==null||hash.isEmpty||salt.isEmpty)return null;
    return {'hash':hash,'salt':salt};
  }

  static Future<void> clearVerifier() async {
    await _storage.delete(key:_hashKey);
    await _storage.delete(key:_saltKey);
  }

  static Future<String> databaseHexKey() async {
    final existing=await _storage.read(key:_databaseKey);
    if(existing!=null&&RegExp(r'^[0-9a-fA-F]{64}
  static Future<bool> biometricAvailable() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric() async {
    try {
      return await _auth.authenticate(
        localizedReason:'Unlock Money Calendar',
        biometricOnly:true,
        persistAcrossBackgrounding:true,
      );
    } catch (_) {
      return false;
    }
  }
}
).hasMatch(existing))return existing;
    final random=Random.secure();
    final bytes=List<int>.generate(32,(_)=>random.nextInt(256));
    final key=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
    await _storage.write(key:_databaseKey,value:key);
    return key;
  }

  static Future<bool> biometricAvailable() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric() async {
    try {
      return await _auth.authenticate(
        localizedReason:'Unlock Money Calendar',
        biometricOnly:true,
        persistAcrossBackgrounding:true,
      );
    } catch (_) {
      return false;
    }
  }
}
