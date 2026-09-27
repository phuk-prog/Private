import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/secure_auth.dart';
import 'package:money_calendar/security.dart';
import 'package:money_calendar/sync/sync_pairing.dart';

void main(){
  late Directory dir;
  late LocalDatabase store;

  setUp(()async{
    FlutterSecureStorage.setMockInitialValues(<String,String>{});
    dir=Directory.systemTemp.createTempSync('money_calendar_secure_auth_');
    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}secure-auth.sqlite',
    );
  });

  tearDown((){
    store.close();
    if(dir.existsSync())dir.deleteSync(recursive:true);
  });

  test('legacy database PIN verifier migrates once into secure storage', ()async{
    const pin='1234';
    const salt='legacy-salt';
    final hash=sha256.convert(utf8.encode('$salt:$pin')).toString();
    store.db.execute(
      'UPDATE settings SET pin_enabled=1,pin_hash=?,pin_salt=? WHERE id=1',
      [hash,salt],
    );

    final result=await SecureAuth.ensureVerifierForDatabase(store);

    expect(result.migrated,true);
    expect(result.verifier,isNotNull);
    expect(result.verifier!['algorithm'],PinSecurity.legacyAlgorithm);
    expect(
      await PinSecurity.verify(
        pin,
        result.verifier!['salt']!,
        result.verifier!['hash']!,
        algorithm:result.verifier!['algorithm']!,
      ),
      true,
    );
    expect(store.pinEnabled,true);
    expect(store.pinHash,isNull);
    expect(store.pinSalt,isNull);
  });

  test('successful legacy PIN authentication upgrades verifier to Argon2id', ()async{
    const pin='1234';
    const salt='legacy-auth-salt';
    final legacyHash=sha256.convert(utf8.encode('$salt:$pin')).toString();
    await SecureAuth.saveVerifier(
      legacyHash,
      salt,
      PinSecurity.legacyAlgorithm,
    );

    expect(await SecureAuth.verifyCurrentPin(pin),true);

    final upgraded=await SecureAuth.readVerifier();
    expect(upgraded,isNotNull);
    expect(upgraded!['algorithm'],PinSecurity.currentAlgorithm);
    expect(upgraded['hash'],isNot(legacyHash));
    expect(
      await PinSecurity.verify(
        pin,
        upgraded['salt']!,
        upgraded['hash']!,
        algorithm:upgraded['algorithm']!,
      ),
      true,
    );
  });

  test('wrong legacy PIN does not upgrade verifier', ()async{
    const pin='1234';
    const salt='legacy-wrong-salt';
    final legacyHash=sha256.convert(utf8.encode('$salt:$pin')).toString();
    await SecureAuth.saveVerifier(
      legacyHash,
      salt,
      PinSecurity.legacyAlgorithm,
    );

    expect(await SecureAuth.verifyCurrentPin('9999'),false);

    final unchanged=await SecureAuth.readVerifier();
    expect(unchanged,isNotNull);
    expect(unchanged!['algorithm'],PinSecurity.legacyAlgorithm);
    expect(unchanged['hash'],legacyHash);
    expect(unchanged['salt'],salt);
  });

  test('existing secure verifier wins and stale database verifier is cleared', ()async{
    final salt=PinSecurity.newSalt();
    final hash=await PinSecurity.hashPin('2468',salt);
    await SecureAuth.saveVerifier(hash,salt,PinSecurity.currentAlgorithm);
    store.db.execute(
      "UPDATE settings SET pin_enabled=1,pin_hash='stale',pin_salt='stale' WHERE id=1",
    );

    final result=await SecureAuth.ensureVerifierForDatabase(store);

    expect(result.migrated,false);
    expect(result.verifier!['hash'],hash);
    expect(result.verifier!['algorithm'],PinSecurity.currentAlgorithm);
    expect(store.pinHash,isNull);
    expect(store.pinSalt,isNull);
  });

  test('PIN-enabled database with no verifier fails closed', ()async{
    store.db.execute(
      'UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1',
    );

    expect(
      ()async=>SecureAuth.ensureVerifierForDatabase(store),
      throwsA(isA<StateError>()),
    );
  });

  test('existing encrypted database keeps a valid stored database key', (){
    const key='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final result=resolveDatabaseHexKey(
      storedKey:key,
      databaseExists:true,
      generateKey:()=>throw StateError('must not generate'),
    );
    expect(result.key,key);
    expect(result.shouldPersist,false);
  });

  test('existing encrypted database fails closed when database key is missing', (){
    expect(
      ()=>resolveDatabaseHexKey(
        storedKey:null,
        databaseExists:true,
        generateKey:()=>throw StateError('must not generate'),
      ),
      throwsA(isA<DatabaseKeyUnavailableException>()),
    );
  });

  test('existing encrypted database fails closed when stored database key is invalid', (){
    expect(
      ()=>resolveDatabaseHexKey(
        storedKey:'not-a-valid-key',
        databaseExists:true,
        generateKey:()=>throw StateError('must not generate'),
      ),
      throwsA(isA<DatabaseKeyUnavailableException>()),
    );
  });

  test('fresh install creates and persists a database key', (){
    const generated='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final result=resolveDatabaseHexKey(
      storedKey:null,
      databaseExists:false,
      generateKey:()=>generated,
    );
    expect(result.key,generated);
    expect(result.shouldPersist,true);
  });


  test('security changes require current authentication when PIN is enabled', () {
    expect(securityChangeRequiresReauthentication(pinEnabled:true),true);
    expect(securityChangeRequiresReauthentication(pinEnabled:false),false);
  });


  test('database without PIN needs no verifier', ()async{
    final result=await SecureAuth.ensureVerifierForDatabase(store);
    expect(result.verifier,isNull);
    expect(result.migrated,false);
  });

  test('sync actor id reuses a valid secure-storage identity', (){
    const actor='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final result=resolveSyncActorId(
      storedActorId:actor,
      generateActorId:()=>throw StateError('must not generate'),
    );
    expect(result.actorId,actor);
    expect(result.shouldPersist,false);
  });

  test('sync actor id replaces missing or invalid secure-storage identity', (){
    const generated='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final missing=resolveSyncActorId(
      storedActorId:null,
      generateActorId:()=>generated,
    );
    final invalid=resolveSyncActorId(
      storedActorId:'invalid',
      generateActorId:()=>generated,
    );
    expect(missing.actorId,generated);
    expect(missing.shouldPersist,true);
    expect(invalid.actorId,generated);
    expect(invalid.shouldPersist,true);
  });

  test('sync identity is stable in secure storage and fingerprint matches public key', ()async{
    final first=await SecureAuth.syncIdentity();
    final second=await SecureAuth.syncIdentity();

    expect(first.seed,second.seed);
    expect(first.publicKeyBytes,second.publicKeyBytes);
    expect(first.fingerprint,second.fingerprint);
    expect(
      first.fingerprint,
      syncIdentityFingerprint(first.publicKeyBytes),
    );
  });

  test('rotating sync identity changes key material and fingerprint', ()async{
    final before=await SecureAuth.syncIdentity();
    final after=await SecureAuth.rotateSyncIdentity();
    final persisted=await SecureAuth.syncIdentity();

    expect(after.seed,isNot(before.seed));
    expect(after.publicKeyBytes,isNot(before.publicKeyBytes));
    expect(after.fingerprint,isNot(before.fingerprint));
    expect(persisted.seed,after.seed);
    expect(persisted.fingerprint,after.fingerprint);
  });


}
