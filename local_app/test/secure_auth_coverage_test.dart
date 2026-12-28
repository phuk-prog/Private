import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/secure_auth.dart';
import 'package:money_calendar/security.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('new look marker is remembered', () async {
    expect(await SecureAuth.readNewLookMarker(), isNull);
    await SecureAuth.writeNewLookMarker();
    expect(await SecureAuth.readNewLookMarker(), isNotNull);
  });

  test('resolution helpers fail closed on invalid generated identities', () {
    expect(
      () => resolveDatabaseHexKey(
        storedKey: null,
        databaseExists: false,
        generateKey: () => 'invalid',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => resolveSyncActorId(
        storedActorId: null,
        generateActorId: () => 'invalid',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      const DatabaseKeyUnavailableException().toString(),
      contains('installation key is unavailable'),
    );
    expect(
      SecurityStateTransitionException(
        cause: StateError('x'),
        recovered: true,
      ).toString(),
      contains('previous protection state was restored'),
    );
    expect(
      SecurityStateTransitionException(
        cause: StateError('x'),
        recovered: false,
      ).toString(),
      contains('could not be verified'),
    );
  });

  test(
    'verifier storage handles missing, default, valid, invalid, and clear states',
    () async {
      expect(await SecureAuth.readVerifier(), isNull);
      expect(await SecureAuth.verifyCurrentPin('123456'), isFalse);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'money_calendar_pin_hash': 'hash',
        'money_calendar_pin_salt': 'salt',
      });
      final legacy = await SecureAuth.readVerifier();
      expect(legacy?['algorithm'], 'sha256-v0');

      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final salt = PinSecurity.newSalt();
      final hash = await PinSecurity.hashPin('123456', salt);
      await SecureAuth.saveVerifier(hash, salt, PinSecurity.currentAlgorithm);
      expect(
        await SecureAuth.verifyPinAndUpgrade(
          pin: '000000',
          salt: salt,
          hash: hash,
          algorithm: PinSecurity.currentAlgorithm,
        ),
        isFalse,
      );
      expect(await SecureAuth.verifyCurrentPin('123456'), isTrue);
      await SecureAuth.clearVerifier();
      expect(await SecureAuth.readVerifier(), isNull);
    },
  );

  test(
    'PIN failure counters apply bounded retry delay and can be cleared',
    () async {
      for (var i = 0; i < 4; i++) {
        expect(await SecureAuth.recordFailedPinAttempt(), isNull);
      }
      final retry = await SecureAuth.recordFailedPinAttempt();
      expect(retry, isNotNull);
      expect(await SecureAuth.failedPinAttempts(), 5);
      expect(await SecureAuth.pinRetryAfter(), isNotNull);
      await SecureAuth.clearPinFailures();
      expect(await SecureAuth.failedPinAttempts(), 0);
      expect(await SecureAuth.pinRetryAfter(), isNull);
    },
  );

  test(
    'database recovery key APIs validate, persist, reuse, and delete keys',
    () async {
      final generated = await SecureAuth.databaseHexKey(databaseExists: false);
      expect(generated, hasLength(64));
      expect(await SecureAuth.storedDatabaseHexKeyForRecovery(), generated);
      expect(await SecureAuth.databaseHexKey(databaseExists: true), generated);

      await expectLater(
        SecureAuth.persistDatabaseHexKeyForRecovery('bad'),
        throwsA(isA<FormatException>()),
      );
      await SecureAuth.persistDatabaseHexKeyForRecovery(null);
      expect(await SecureAuth.storedDatabaseHexKeyForRecovery(), isNull);

      final candidate = await SecureAuth.recoveryDatabaseKeyCandidate();
      expect(candidate.shouldPersist, isTrue);
      expect(candidate.key, hasLength(64));
      await SecureAuth.persistRecoveryDatabaseHexKey(candidate.key);
      expect(await SecureAuth.storedDatabaseHexKeyForRecovery(), candidate.key);
    },
  );

  test('sync actor identity is generated once and then reused', () async {
    final first = await SecureAuth.syncActorId();
    final second = await SecureAuth.syncActorId();
    expect(first, hasLength(32));
    expect(second, first);
  });

  test(
    'biometric preference persists and unavailable platform fails closed',
    () async {
      expect(await SecureAuth.biometricEnabled(), isFalse);
      await SecureAuth.setBiometricEnabled(true);
      expect(await SecureAuth.biometricEnabled(), isTrue);
      await SecureAuth.setBiometricEnabled(false);
      expect(await SecureAuth.biometricEnabled(), isFalse);
      expect(await SecureAuth.biometricAvailable(), isFalse);
      expect(await SecureAuth.authenticateBiometric(), isFalse);
    },
  );
}
