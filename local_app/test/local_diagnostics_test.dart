import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/services/local_diagnostics.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync(
      'money_calendar_recovery_marker_',
    );
    LocalDiagnostics.clearRecoveryRequiredForTesting();
    LocalDiagnostics.clearUnexpectedError();
  });

  tearDown(() async {
    LocalDiagnostics.clearRecoveryRequiredForTesting();
    LocalDiagnostics.clearUnexpectedError();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('unexpected error notice state is explicit and clearable', () {
    expect(LocalDiagnostics.unexpectedErrorNotifier.value, 0);
    LocalDiagnostics.reportUnexpectedError();
    expect(LocalDiagnostics.unexpectedErrorNotifier.value, 1);
    LocalDiagnostics.clearUnexpectedError();
    expect(LocalDiagnostics.unexpectedErrorNotifier.value, 0);
  });

  test('recovery-required state persists without financial details', () async {
    await LocalDiagnostics.requireRecovery(
      operation: 'Excel import',
      message: 'Current-run explanation that must not be persisted verbatim.',
      failureType: 'SyntheticFailure',
      directory: dir,
    );

    expect(
      LocalDiagnostics.recoveryRequiredNotifier.value?.operation,
      'Excel import',
    );
    final markerFiles = dir.listSync().whereType<File>().toList();
    expect(markerFiles, hasLength(1));
    final markerText = markerFiles.single.readAsStringSync();
    expect(markerText, contains('"operation":"Excel import"'));
    expect(markerText, contains('"failure_type":"SyntheticFailure"'));
    expect(markerText, isNot(contains('Current-run explanation')));

    LocalDiagnostics.clearRecoveryRequiredForTesting();
    final restored = await LocalDiagnostics.readRecoveryRequired(
      directory: dir,
    );
    expect(restored, isNotNull);
    expect(restored!.operation, 'Excel import');
    expect(restored.failureType, 'SyntheticFailure');
    expect(restored.message, contains('Recovery is required'));
  });

  test('malformed recovery marker fails closed', () async {
    final marker = File(
      '${dir.path}${Platform.pathSeparator}'
      'money_calendar_recovery_required.json',
    );
    marker.writeAsStringSync('not-json');

    final restored = await LocalDiagnostics.readRecoveryRequired(
      directory: dir,
    );

    expect(restored, isNotNull);
    expect(restored!.operation, 'Previous recovery failure');
    expect(
      LocalDiagnostics.recoveryRequiredNotifier.value?.operation,
      'Previous recovery failure',
    );
  });

  test('startup phase breadcrumb is privacy-safe and replaceable', () async {
    await LocalDiagnostics.recordStartupPhase('database_open', directory: dir);
    expect(
      await LocalDiagnostics.readStartupPhase(directory: dir),
      'database_open',
    );

    await LocalDiagnostics.recordStartupPhase('ready', directory: dir);
    expect(await LocalDiagnostics.readStartupPhase(directory: dir), 'ready');

    final phaseFile = dir.listSync().whereType<File>().single;
    final text = phaseFile.readAsStringSync();
    expect(text, contains('"phase":"ready"'));
    expect(text, isNot(contains('account')));
    expect(text, isNot(contains('amount')));
    expect(text, isNot(contains('passphrase')));
  });

  test('verified recovery clears persistent and in-memory marker', () async {
    await LocalDiagnostics.requireRecovery(
      operation: 'Recovery Backup restore',
      message: 'Recovery required.',
      directory: dir,
    );
    expect(dir.listSync().whereType<File>(), isNotEmpty);

    await LocalDiagnostics.clearRecoveryRequired(directory: dir);

    expect(LocalDiagnostics.recoveryRequiredNotifier.value, isNull);
    expect(dir.listSync().whereType<File>(), isEmpty);
    expect(await LocalDiagnostics.readRecoveryRequired(directory: dir), isNull);
  });
  test('startup failure counter resets only after a ready phase', () async {
    await LocalDiagnostics.recordStartupPhase('secure_storage', directory: dir);
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 0);
    await LocalDiagnostics.recordStartupPhase('database_open', directory: dir);
    await LocalDiagnostics.recordStartupPhase('secure_storage', directory: dir);
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 1);
    await LocalDiagnostics.recordStartupPhase('database_key', directory: dir);
    await LocalDiagnostics.recordStartupPhase('secure_storage', directory: dir);
    await LocalDiagnostics.recordStartupPhase('database_open', directory: dir);
    await LocalDiagnostics.recordStartupPhase('secure_storage', directory: dir);
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 3);
    await LocalDiagnostics.recordStartupPhase('ready', directory: dir);
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 0);
  });

  test('failures from an earlier build do not block a new one', () async {
    final dir = Directory.systemTemp.createTempSync('earlier_build_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (var i = 0; i < 4; i++) {
      await LocalDiagnostics.recordStartupPhase(
        'secure_storage',
        directory: dir,
      );
    }
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 3);
    final file = dir.listSync().whereType<File>().single;
    // Builds before this one did not write their number.
    file.writeAsStringSync(
      file.readAsStringSync().replaceFirst(RegExp(r'"build":\d+,'), ''),
    );
    await LocalDiagnostics.recordStartupPhase('secure_storage', directory: dir);
    expect(await LocalDiagnostics.startupFailureCount(directory: dir), 0);
  });
}
