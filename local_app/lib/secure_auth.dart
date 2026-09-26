import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'database.dart';
import 'security.dart';

class SecureVerifierResolution {
  final Map<String,String>? verifier;
  final bool migrated;

  const SecureVerifierResolution({
    required this.verifier,
    required this.migrated,
  });
}


class DatabaseKeyUnavailableException implements Exception {
  final String message;
  const DatabaseKeyUnavailableException([
    this.message =
        'The encrypted database exists but its installation key is unavailable.',
  ]);

  @override
  String toString() => message;
}

class DatabaseKeyResolution {
  final String key;
  final bool shouldPersist;

  const DatabaseKeyResolution({
    required this.key,
    required this.shouldPersist,
  });
}

DatabaseKeyResolution resolveDatabaseHexKey({
  required String? storedKey,
  required bool databaseExists,
  required String Function() generateKey,
}) {
  final normalized=storedKey?.trim();
  if(normalized!=null&&RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(normalized)){
    return DatabaseKeyResolution(key:normalized,shouldPersist:false);
  }

  if(databaseExists){
    throw const DatabaseKeyUnavailableException();
  }

  final generated=generateKey();
  if(!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(generated)){
    throw StateError('Generated database encryption key is invalid.');
  }
  return DatabaseKeyResolution(key:generated,shouldPersist:true);
}

bool securityChangeRequiresReauthentication({
  required bool pinEnabled,
}) => pinEnabled;


class SyncActorResolution {
  final String actorId;
  final bool shouldPersist;

  const SyncActorResolution({
    required this.actorId,
    required this.shouldPersist,
  });
}

SyncActorResolution resolveSyncActorId({
  required String? storedActorId,
  required String Function() generateActorId,
}) {
  final normalized=storedActorId?.trim().toLowerCase();
  if(normalized!=null&&RegExp(r'^[0-9a-f]{32}
class SecureAuth {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();

  static const _hashKey='money_calendar_pin_hash';
  static const _saltKey='money_calendar_pin_salt';
  static const _algorithmKey='money_calendar_pin_algorithm';
  static const _databaseKey='money_calendar_database_hex_key';
  static const _failedAttemptsKey='money_calendar_pin_failed_attempts';
  static const _retryAfterKey='money_calendar_pin_retry_after';
  static const _biometricEnabledKey='money_calendar_biometric_enabled';
  static const _syncActorIdKey='money_calendar_sync_actor_id';

  static Future<void> saveVerifier(String hash,String salt,String algorithm) async {
    await _storage.write(key:_hashKey,value:hash);
    await _storage.write(key:_saltKey,value:salt);
    await _storage.write(key:_algorithmKey,value:algorithm);
  }

  static Future<Map<String,String>?> readVerifier() async {
    final hash=await _storage.read(key:_hashKey);
    final salt=await _storage.read(key:_saltKey);
    if(hash==null||salt==null||hash.isEmpty||salt.isEmpty)return null;
    final algorithm=await _storage.read(key:_algorithmKey);
    return {'hash':hash,'salt':salt,'algorithm':algorithm??'sha256-v0'};
  }

  static Future<bool> verifyCurrentPin(String pin) async {
    final verifier=await readVerifier();
    if(verifier==null)return false;
    return PinSecurity.verify(
      pin,
      verifier['salt']!,
      verifier['hash']!,
      algorithm:verifier['algorithm']??PinSecurity.legacyAlgorithm,
    );
  }

  static Future<SecureVerifierResolution> ensureVerifierForDatabase(
    LocalDatabase store,
  ) async {
    final current=await readVerifier();

    if(!store.pinEnabled){
      if(current!=null)await clearVerifier();
      return const SecureVerifierResolution(verifier:null,migrated:false);
    }

    if(current!=null){
      if(store.pinHash!=null||store.pinSalt!=null){
        store.migrateLegacyPinToSecureStorage();
      }
      return SecureVerifierResolution(verifier:current,migrated:false);
    }

    final legacyHash=store.pinHash?.trim();
    final legacySalt=store.pinSalt?.trim();
    if(legacyHash!=null&&legacyHash.isNotEmpty&&legacySalt!=null&&legacySalt.isNotEmpty){
      await saveVerifier(
        legacyHash,
        legacySalt,
        PinSecurity.legacyAlgorithm,
      );
      store.migrateLegacyPinToSecureStorage();
      return SecureVerifierResolution(
        verifier:<String,String>{
          'hash':legacyHash,
          'salt':legacySalt,
          'algorithm':PinSecurity.legacyAlgorithm,
        },
        migrated:true,
      );
    }

    throw StateError(
      'PIN lock is enabled but its secure verifier is unavailable.',
    );
  }

  static Future<void> clearVerifier() async {
    await _storage.delete(key:_hashKey);
    await _storage.delete(key:_saltKey);
    await _storage.delete(key:_algorithmKey);
    await _storage.delete(key:_biometricEnabledKey);
    await clearPinFailures();
  }

  static Future<int> failedPinAttempts() async =>
      int.tryParse(await _storage.read(key:_failedAttemptsKey)??'')??0;

  static Future<DateTime?> pinRetryAfter() async {
    final raw=await _storage.read(key:_retryAfterKey);
    return raw==null?null:DateTime.tryParse(raw);
  }

  static Duration _delayForAttempt(int attempts) {
    if(attempts<5)return Duration.zero;
    final exponent=(attempts-5).clamp(0,5).toInt();
    final seconds=30*(1<<exponent);
    return Duration(seconds:seconds.clamp(30,600).toInt());
  }

  static Future<DateTime?> recordFailedPinAttempt() async {
    final attempts=await failedPinAttempts()+1;
    await _storage.write(key:_failedAttemptsKey,value:'$attempts');
    final delay=_delayForAttempt(attempts);
    if(delay==Duration.zero)return null;
    final retry=DateTime.now().add(delay);
    await _storage.write(key:_retryAfterKey,value:retry.toIso8601String());
    return retry;
  }

  static Future<void> clearPinFailures() async {
    await _storage.delete(key:_failedAttemptsKey);
    await _storage.delete(key:_retryAfterKey);
  }

  static String generateDatabaseHexKeyForRecovery() {
    final random=Random.secure();
    final bytes=List<int>.generate(32,(_)=>random.nextInt(256));
    return bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  }

  static Future<String?> storedDatabaseHexKeyForRecovery() =>
      _storage.read(key:_databaseKey);

  static Future<void> persistDatabaseHexKeyForRecovery(String? value) async {
    if(value==null){
      await _storage.delete(key:_databaseKey);
      return;
    }
    if(!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value)){
      throw const FormatException('Invalid recovery database key.');
    }
    await _storage.write(key:_databaseKey,value:value);
  }

  static Future<String> databaseHexKey({required bool databaseExists}) async {
    final existing=await _storage.read(key:_databaseKey);
    final resolution=resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:databaseExists,
      generateKey:_newDatabaseHexKey,
    );
    if(resolution.shouldPersist){
      await _storage.write(key:_databaseKey,value:resolution.key);
    }
    return resolution.key;
  }

  static String _newDatabaseHexKey() {
    final random=Random.secure();
    final bytes=List<int>.generate(32,(_)=>random.nextInt(256));
    return bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  }

  static Future<DatabaseKeyResolution> recoveryDatabaseKeyCandidate() async {
    final existing=await _storage.read(key:_databaseKey);
    return resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:false,
      generateKey:_newDatabaseHexKey,
    );
  }

  static Future<void> persistRecoveryDatabaseHexKey(String key) async {
    if(!RegExp(r'^[0-9a-fA-F]{64}    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
).hasMatch(key)){
      throw const FormatException('Invalid recovery database encryption key.');
    }
    await _storage.write(key:_databaseKey,value:key);
  }

  static Future<String> syncActorId() async {
    final existing=await _storage.read(key:_syncActorIdKey);
    final resolution=resolveSyncActorId(
      storedActorId:existing,
      generateActorId:(){
        final random=Random.secure();
        final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
        return bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
      },
    );
    if(resolution.shouldPersist){
      await _storage.write(
        key:_syncActorIdKey,
        value:resolution.actorId,
      );
    }
    return resolution.actorId;
  }

  static Future<bool> biometricEnabled() async {
    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
).hasMatch(normalized)){
    return SyncActorResolution(
      actorId:normalized,
      shouldPersist:false,
    );
  }
  final generated=generateActorId().trim().toLowerCase();
  if(!RegExp(r'^[0-9a-f]{32}
class SecureAuth {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();

  static const _hashKey='money_calendar_pin_hash';
  static const _saltKey='money_calendar_pin_salt';
  static const _algorithmKey='money_calendar_pin_algorithm';
  static const _databaseKey='money_calendar_database_hex_key';
  static const _failedAttemptsKey='money_calendar_pin_failed_attempts';
  static const _retryAfterKey='money_calendar_pin_retry_after';
  static const _biometricEnabledKey='money_calendar_biometric_enabled';

  static Future<void> saveVerifier(String hash,String salt,String algorithm) async {
    await _storage.write(key:_hashKey,value:hash);
    await _storage.write(key:_saltKey,value:salt);
    await _storage.write(key:_algorithmKey,value:algorithm);
  }

  static Future<Map<String,String>?> readVerifier() async {
    final hash=await _storage.read(key:_hashKey);
    final salt=await _storage.read(key:_saltKey);
    if(hash==null||salt==null||hash.isEmpty||salt.isEmpty)return null;
    final algorithm=await _storage.read(key:_algorithmKey);
    return {'hash':hash,'salt':salt,'algorithm':algorithm??'sha256-v0'};
  }

  static Future<bool> verifyCurrentPin(String pin) async {
    final verifier=await readVerifier();
    if(verifier==null)return false;
    return PinSecurity.verify(
      pin,
      verifier['salt']!,
      verifier['hash']!,
      algorithm:verifier['algorithm']??PinSecurity.legacyAlgorithm,
    );
  }

  static Future<SecureVerifierResolution> ensureVerifierForDatabase(
    LocalDatabase store,
  ) async {
    final current=await readVerifier();

    if(!store.pinEnabled){
      if(current!=null)await clearVerifier();
      return const SecureVerifierResolution(verifier:null,migrated:false);
    }

    if(current!=null){
      if(store.pinHash!=null||store.pinSalt!=null){
        store.migrateLegacyPinToSecureStorage();
      }
      return SecureVerifierResolution(verifier:current,migrated:false);
    }

    final legacyHash=store.pinHash?.trim();
    final legacySalt=store.pinSalt?.trim();
    if(legacyHash!=null&&legacyHash.isNotEmpty&&legacySalt!=null&&legacySalt.isNotEmpty){
      await saveVerifier(
        legacyHash,
        legacySalt,
        PinSecurity.legacyAlgorithm,
      );
      store.migrateLegacyPinToSecureStorage();
      return SecureVerifierResolution(
        verifier:<String,String>{
          'hash':legacyHash,
          'salt':legacySalt,
          'algorithm':PinSecurity.legacyAlgorithm,
        },
        migrated:true,
      );
    }

    throw StateError(
      'PIN lock is enabled but its secure verifier is unavailable.',
    );
  }

  static Future<void> clearVerifier() async {
    await _storage.delete(key:_hashKey);
    await _storage.delete(key:_saltKey);
    await _storage.delete(key:_algorithmKey);
    await _storage.delete(key:_biometricEnabledKey);
    await clearPinFailures();
  }

  static Future<int> failedPinAttempts() async =>
      int.tryParse(await _storage.read(key:_failedAttemptsKey)??'')??0;

  static Future<DateTime?> pinRetryAfter() async {
    final raw=await _storage.read(key:_retryAfterKey);
    return raw==null?null:DateTime.tryParse(raw);
  }

  static Duration _delayForAttempt(int attempts) {
    if(attempts<5)return Duration.zero;
    final exponent=(attempts-5).clamp(0,5).toInt();
    final seconds=30*(1<<exponent);
    return Duration(seconds:seconds.clamp(30,600).toInt());
  }

  static Future<DateTime?> recordFailedPinAttempt() async {
    final attempts=await failedPinAttempts()+1;
    await _storage.write(key:_failedAttemptsKey,value:'$attempts');
    final delay=_delayForAttempt(attempts);
    if(delay==Duration.zero)return null;
    final retry=DateTime.now().add(delay);
    await _storage.write(key:_retryAfterKey,value:retry.toIso8601String());
    return retry;
  }

  static Future<void> clearPinFailures() async {
    await _storage.delete(key:_failedAttemptsKey);
    await _storage.delete(key:_retryAfterKey);
  }

  static Future<String> databaseHexKey({required bool databaseExists}) async {
    final existing=await _storage.read(key:_databaseKey);
    final resolution=resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:databaseExists,
      generateKey:_newDatabaseHexKey,
    );
    if(resolution.shouldPersist){
      await _storage.write(key:_databaseKey,value:resolution.key);
    }
    return resolution.key;
  }

  static String _newDatabaseHexKey() {
    final random=Random.secure();
    final bytes=List<int>.generate(32,(_)=>random.nextInt(256));
    return bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  }

  static Future<DatabaseKeyResolution> recoveryDatabaseKeyCandidate() async {
    final existing=await _storage.read(key:_databaseKey);
    return resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:false,
      generateKey:_newDatabaseHexKey,
    );
  }

  static Future<void> persistRecoveryDatabaseHexKey(String key) async {
    if(!RegExp(r'^[0-9a-fA-F]{64}    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
).hasMatch(key)){
      throw const FormatException('Invalid recovery database encryption key.');
    }
    await _storage.write(key:_databaseKey,value:key);
  }

  static Future<bool> biometricEnabled() async {
    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
).hasMatch(generated)){
    throw StateError('Generated sync actor identity is invalid.');
  }
  return SyncActorResolution(
    actorId:generated,
    shouldPersist:true,
  );
}

class SecureAuth {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();

  static const _hashKey='money_calendar_pin_hash';
  static const _saltKey='money_calendar_pin_salt';
  static const _algorithmKey='money_calendar_pin_algorithm';
  static const _databaseKey='money_calendar_database_hex_key';
  static const _failedAttemptsKey='money_calendar_pin_failed_attempts';
  static const _retryAfterKey='money_calendar_pin_retry_after';
  static const _biometricEnabledKey='money_calendar_biometric_enabled';

  static Future<void> saveVerifier(String hash,String salt,String algorithm) async {
    await _storage.write(key:_hashKey,value:hash);
    await _storage.write(key:_saltKey,value:salt);
    await _storage.write(key:_algorithmKey,value:algorithm);
  }

  static Future<Map<String,String>?> readVerifier() async {
    final hash=await _storage.read(key:_hashKey);
    final salt=await _storage.read(key:_saltKey);
    if(hash==null||salt==null||hash.isEmpty||salt.isEmpty)return null;
    final algorithm=await _storage.read(key:_algorithmKey);
    return {'hash':hash,'salt':salt,'algorithm':algorithm??'sha256-v0'};
  }

  static Future<bool> verifyCurrentPin(String pin) async {
    final verifier=await readVerifier();
    if(verifier==null)return false;
    return PinSecurity.verify(
      pin,
      verifier['salt']!,
      verifier['hash']!,
      algorithm:verifier['algorithm']??PinSecurity.legacyAlgorithm,
    );
  }

  static Future<SecureVerifierResolution> ensureVerifierForDatabase(
    LocalDatabase store,
  ) async {
    final current=await readVerifier();

    if(!store.pinEnabled){
      if(current!=null)await clearVerifier();
      return const SecureVerifierResolution(verifier:null,migrated:false);
    }

    if(current!=null){
      if(store.pinHash!=null||store.pinSalt!=null){
        store.migrateLegacyPinToSecureStorage();
      }
      return SecureVerifierResolution(verifier:current,migrated:false);
    }

    final legacyHash=store.pinHash?.trim();
    final legacySalt=store.pinSalt?.trim();
    if(legacyHash!=null&&legacyHash.isNotEmpty&&legacySalt!=null&&legacySalt.isNotEmpty){
      await saveVerifier(
        legacyHash,
        legacySalt,
        PinSecurity.legacyAlgorithm,
      );
      store.migrateLegacyPinToSecureStorage();
      return SecureVerifierResolution(
        verifier:<String,String>{
          'hash':legacyHash,
          'salt':legacySalt,
          'algorithm':PinSecurity.legacyAlgorithm,
        },
        migrated:true,
      );
    }

    throw StateError(
      'PIN lock is enabled but its secure verifier is unavailable.',
    );
  }

  static Future<void> clearVerifier() async {
    await _storage.delete(key:_hashKey);
    await _storage.delete(key:_saltKey);
    await _storage.delete(key:_algorithmKey);
    await _storage.delete(key:_biometricEnabledKey);
    await clearPinFailures();
  }

  static Future<int> failedPinAttempts() async =>
      int.tryParse(await _storage.read(key:_failedAttemptsKey)??'')??0;

  static Future<DateTime?> pinRetryAfter() async {
    final raw=await _storage.read(key:_retryAfterKey);
    return raw==null?null:DateTime.tryParse(raw);
  }

  static Duration _delayForAttempt(int attempts) {
    if(attempts<5)return Duration.zero;
    final exponent=(attempts-5).clamp(0,5).toInt();
    final seconds=30*(1<<exponent);
    return Duration(seconds:seconds.clamp(30,600).toInt());
  }

  static Future<DateTime?> recordFailedPinAttempt() async {
    final attempts=await failedPinAttempts()+1;
    await _storage.write(key:_failedAttemptsKey,value:'$attempts');
    final delay=_delayForAttempt(attempts);
    if(delay==Duration.zero)return null;
    final retry=DateTime.now().add(delay);
    await _storage.write(key:_retryAfterKey,value:retry.toIso8601String());
    return retry;
  }

  static Future<void> clearPinFailures() async {
    await _storage.delete(key:_failedAttemptsKey);
    await _storage.delete(key:_retryAfterKey);
  }

  static Future<String> databaseHexKey({required bool databaseExists}) async {
    final existing=await _storage.read(key:_databaseKey);
    final resolution=resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:databaseExists,
      generateKey:_newDatabaseHexKey,
    );
    if(resolution.shouldPersist){
      await _storage.write(key:_databaseKey,value:resolution.key);
    }
    return resolution.key;
  }

  static String _newDatabaseHexKey() {
    final random=Random.secure();
    final bytes=List<int>.generate(32,(_)=>random.nextInt(256));
    return bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  }

  static Future<DatabaseKeyResolution> recoveryDatabaseKeyCandidate() async {
    final existing=await _storage.read(key:_databaseKey);
    return resolveDatabaseHexKey(
      storedKey:existing,
      databaseExists:false,
      generateKey:_newDatabaseHexKey,
    );
  }

  static Future<void> persistRecoveryDatabaseHexKey(String key) async {
    if(!RegExp(r'^[0-9a-fA-F]{64}    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
).hasMatch(key)){
      throw const FormatException('Invalid recovery database encryption key.');
    }
    await _storage.write(key:_databaseKey,value:key);
  }

  static Future<bool> biometricEnabled() async {
    try {
      return (await _storage.read(key:_biometricEnabledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setBiometricEnabled(bool enabled) async {
    if(enabled){
      await _storage.write(key:_biometricEnabledKey,value:'1');
    }else{
      await _storage.delete(key:_biometricEnabledKey);
    }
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
