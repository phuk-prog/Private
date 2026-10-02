import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/secure_auth.dart';
import 'package:money_calendar/security.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = Directory.systemTemp.createTempSync('money_calendar_secure_auth_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}secure-auth.sqlite',
    );
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('new PIN policy requires six numeric digits', () {
    expect(SecureAuth.isValidNewPin('123456'), true);
    expect(SecureAuth.isValidNewPin('1234'), false);
    expect(SecureAuth.isValidNewPin('12345a'), false);
    expect(SecureAuth.isValidNewPin('1234567'), false);
  });

  test(
    'legacy database PIN verifier migrates once into secure storage',
    () async {
      const pin = '1234';
      const salt = 'legacy-salt';
      final hash = sha256.convert(utf8.encode('$salt:$pin')).toString();
      store.db.execute(
        'UPDATE settings SET pin_enabled=1,pin_hash=?,pin_salt=? WHERE id=1',
        [hash, salt],
      );

      final result = await SecureAuth.ensureVerifierForDatabase(store);

      expect(result.migrated, true);
      expect(result.verifier, isNotNull);
      expect(result.verifier!['algorithm'], PinSecurity.legacyAlgorithm);
      expect(
        await PinSecurity.verify(
          pin,
          result.verifier!['salt']!,
          result.verifier!['hash']!,
          algorithm: result.verifier!['algorithm']!,
        ),
        true,
      );
      expect(store.pinEnabled, true);
      expect(store.pinHash, isNull);
      expect(store.pinSalt, isNull);
    },
  );

  test(
    'successful legacy PIN verification upgrades verifier to Argon2id',
    () async {
      const pin = '1234';
      const salt = 'legacy-salt';
      final hash = sha256.convert(utf8.encode('$salt:$pin')).toString();
      await SecureAuth.saveVerifier(hash, salt, PinSecurity.legacyAlgorithm);

      expect(await SecureAuth.verifyCurrentPin(pin), true);

      final upgraded = await SecureAuth.readVerifier();
      expect(upgraded, isNotNull);
      expect(upgraded!['algorithm'], PinSecurity.currentAlgorithm);
      expect(upgraded['salt'], isNot(salt));
      expect(
        await PinSecurity.verify(
          pin,
          upgraded['salt']!,
          upgraded['hash']!,
          algorithm: upgraded['algorithm']!,
        ),
        true,
      );
    },
  );

  test(
    'existing secure verifier wins and stale database verifier is cleared',
    () async {
      final salt = PinSecurity.newSalt();
      final hash = await PinSecurity.hashPin('2468', salt);
      await SecureAuth.saveVerifier(hash, salt, PinSecurity.currentAlgorithm);
      store.db.execute(
        "UPDATE settings SET pin_enabled=1,pin_hash='stale',pin_salt='stale' WHERE id=1",
      );

      final result = await SecureAuth.ensureVerifierForDatabase(store);

      expect(result.migrated, false);
      expect(result.verifier!['hash'], hash);
      expect(result.verifier!['algorithm'], PinSecurity.currentAlgorithm);
      expect(store.pinHash, isNull);
      expect(store.pinSalt, isNull);
    },
  );

  test('PIN-enabled database with no verifier fails closed', () async {
    store.db.execute(
      'UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1',
    );

    expect(
      () async => SecureAuth.ensureVerifierForDatabase(store),
      throwsA(isA<StateError>()),
    );
  });

  test('existing encrypted database keeps a valid stored database key', () {
    const key =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final result = resolveDatabaseHexKey(
      storedKey: key,
      databaseExists: true,
      generateKey: () => throw StateError('must not generate'),
    );
    expect(result.key, key);
    expect(result.shouldPersist, false);
  });

  test(
    'existing encrypted database fails closed when database key is missing',
    () {
      expect(
        () => resolveDatabaseHexKey(
          storedKey: null,
          databaseExists: true,
          generateKey: () => throw StateError('must not generate'),
        ),
        throwsA(isA<DatabaseKeyUnavailableException>()),
      );
    },
  );

  test(
    'existing encrypted database fails closed when stored database key is invalid',
    () {
      expect(
        () => resolveDatabaseHexKey(
          storedKey: 'not-a-valid-key',
          databaseExists: true,
          generateKey: () => throw StateError('must not generate'),
        ),
        throwsA(isA<DatabaseKeyUnavailableException>()),
      );
    },
  );

  test('fresh install creates and persists a database key', () {
    const generated =
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final result = resolveDatabaseHexKey(
      storedKey: null,
      databaseExists: false,
      generateKey: () => generated,
    );
    expect(result.key, generated);
    expect(result.shouldPersist, true);
  });

  test(
    'security changes require current authentication when PIN is enabled',
    () {
      expect(securityChangeRequiresReauthentication(pinEnabled: true), true);
      expect(securityChangeRequiresReauthentication(pinEnabled: false), false);
    },
  );

  test('database without PIN needs no verifier', () async {
    final result = await SecureAuth.ensureVerifierForDatabase(store);
    expect(result.verifier, isNull);
    expect(result.migrated, false);
  });

  test('sync actor id reuses a valid secure-storage identity', () {
    const actor = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final result = resolveSyncActorId(
      storedActorId: actor,
      generateActorId: () => throw StateError('must not generate'),
    );
    expect(result.actorId, actor);
    expect(result.shouldPersist, false);
  });

  test('sync actor id replaces missing or invalid secure-storage identity', () {
    const generated = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final missing = resolveSyncActorId(
      storedActorId: null,
      generateActorId: () => generated,
    );
    final invalid = resolveSyncActorId(
      storedActorId: 'invalid',
      generateActorId: () => generated,
    );
    expect(missing.actorId, generated);
    expect(missing.shouldPersist, true);
    expect(invalid.actorId, generated);
    expect(invalid.shouldPersist, true);
  });

  test(
    'cross-store security transition restores verifier after database failure',
    () async {
      final oldSalt = PinSecurity.newSalt();
      final oldHash = await PinSecurity.hashPin('123456', oldSalt);
      await SecureAuth.saveVerifier(
        oldHash,
        oldSalt,
        PinSecurity.currentAlgorithm,
      );
      store.setPinEnabled();

      final newSalt = PinSecurity.newSalt();
      final newHash = await PinSecurity.hashPin('654321', newSalt);
      store.db.execute('''
      CREATE TRIGGER fail_pin_state_change
      BEFORE UPDATE OF pin_enabled ON settings
      BEGIN
        SELECT RAISE(ABORT,'synthetic pin state failure');
      END
    ''');

      SecurityStateTransitionException? failure;
      try {
        await performRecoverableSecurityStateTransition(
          applySecureState: () => SecureAuth.saveVerifier(
            newHash,
            newSalt,
            PinSecurity.currentAlgorithm,
          ),
          applyDatabaseState: () => store.clearPin(),
          verifyAppliedState: () async => false,
          restoreSecureState: () => SecureAuth.saveVerifier(
            oldHash,
            oldSalt,
            PinSecurity.currentAlgorithm,
          ),
          restoreDatabaseState: () => store.setPinEnabled(),
          verifyRestoredState: () async {
            final verifier = await SecureAuth.readVerifier();
            return store.pinEnabled &&
                verifier?['hash'] == oldHash &&
                verifier?['salt'] == oldSalt &&
                verifier?['algorithm'] == PinSecurity.currentAlgorithm;
          },
        );
      } on SecurityStateTransitionException catch (e) {
        failure = e;
      } finally {
        store.db.execute('DROP TRIGGER fail_pin_state_change');
      }

      expect(failure, isNotNull);
      expect(failure!.recovered, true);
      expect(store.pinEnabled, true);
      final verifier = await SecureAuth.readVerifier();
      expect(verifier?['hash'], oldHash);
      expect(verifier?['salt'], oldSalt);
    },
  );

  test(
    'security transition reports when compensation cannot be verified',
    () async {
      var secureState = 'old';
      var databaseState = 'old';

      SecurityStateTransitionException? failure;
      try {
        await performRecoverableSecurityStateTransition(
          applySecureState: () async => secureState = 'new',
          applyDatabaseState: () async {
            databaseState = 'new';
            throw StateError('synthetic database failure');
          },
          verifyAppliedState: () => false,
          restoreSecureState: () async {
            throw StateError('synthetic secure rollback failure');
          },
          restoreDatabaseState: () async => databaseState = 'old',
          verifyRestoredState: () =>
              secureState == 'old' && databaseState == 'old',
        );
      } on SecurityStateTransitionException catch (e) {
        failure = e;
      }

      expect(failure, isNotNull);
      expect(failure!.recovered, false);
      expect(failure.rollbackCause, isNotNull);
      expect(databaseState, 'old');
      expect(secureState, 'new');
    },
  );

  test('security transition verifies successful applied state', () async {
    var secureState = 'old';
    var databaseState = 'old';

    await performRecoverableSecurityStateTransition(
      applySecureState: () async => secureState = 'new',
      applyDatabaseState: () async => databaseState = 'new',
      verifyAppliedState: () => secureState == 'new' && databaseState == 'new',
      restoreSecureState: () async => secureState = 'old',
      restoreDatabaseState: () async => databaseState = 'old',
      verifyRestoredState: () => secureState == 'old' && databaseState == 'old',
    );

    expect(secureState, 'new');
    expect(databaseState, 'new');
  });
}
