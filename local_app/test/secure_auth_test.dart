import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/secure_auth.dart';
import 'package:money_calendar/security.dart';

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

  test('database without PIN needs no verifier', ()async{
    final result=await SecureAuth.ensureVerifierForDatabase(store);
    expect(result.verifier,isNull);
    expect(result.migrated,false);
  });
}
