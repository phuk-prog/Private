import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../app/app_metadata.dart';

class RecoveryRequiredState {
  final String operation;
  final String message;
  final String? failureType;

  const RecoveryRequiredState({
    required this.operation,
    required this.message,
    this.failureType,
  });
}

class LocalDiagnostics {
  static final ValueNotifier<int> recoveryNotifier = ValueNotifier<int>(0);
  static final ValueNotifier<int> unexpectedErrorNotifier = ValueNotifier<int>(
    0,
  );
  static final ValueNotifier<RecoveryRequiredState?> recoveryRequiredNotifier =
      ValueNotifier<RecoveryRequiredState?>(null);
  static const int _maxEntries = 100;
  static const String _recoveryRequiredFileName =
      'money_calendar_recovery_required.json';
  static const String _startupPhaseFileName =
      'money_calendar_startup_phase.json';
  static const Set<String> _startupPhases = <String>{
    'secure_storage',
    'recovery_required',
    'database_key',
    'database_open',
    'security_verifier',
    'recovery_finalize',
    'ready',
  };

  static void install() {
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      previousFlutterHandler?.call(details);
      unawaited(record(details.exception, details.stack));
      reportUnexpectedError();
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record(error, stack));
      reportUnexpectedError();
      return true;
    };

    ErrorWidget.builder = (_) => const _SafeErrorPanel();
  }

  static void requestUiRecovery() {
    if (recoveryRequiredNotifier.value != null) return;
    recoveryNotifier.value++;
  }

  static void reportUnexpectedError() {
    unexpectedErrorNotifier.value++;
  }

  static void clearUnexpectedError() {
    unexpectedErrorNotifier.value = 0;
  }

  static Future<File> _startupPhaseFile({Directory? directory}) async {
    final root = directory ?? await getApplicationSupportDirectory();
    await root.create(recursive: true);
    return File('${root.path}${Platform.pathSeparator}$_startupPhaseFileName');
  }

  static Future<void> recordStartupPhase(
    String phase, {
    Directory? directory,
  }) async {
    if (!_startupPhases.contains(phase)) {
      throw ArgumentError.value(phase, 'phase', 'Unknown startup phase');
    }
    try {
      final file = await _startupPhaseFile(directory: directory);
      String? previousPhase;
      var failures = 0;
      if (await file.exists()) {
        try {
          final previous = jsonDecode(await file.readAsString());
          if (previous is Map<String, dynamic>) {
            previousPhase = previous['phase']?.toString();
            failures = (previous['consecutive_failures'] as num?)?.toInt() ?? 0;
            // Installing another build may be what fixes startup, so failures
            // of the last one do not count against it.
            if (previous['build'] != appBuildCode) {
              previousPhase = null;
              failures = 0;
            }
          }
        } catch (_) {}
      }
      if (phase == 'secure_storage') {
        failures = previousPhase != null && previousPhase != 'ready'
            ? failures + 1
            : 0;
      } else if (phase == 'ready') {
        failures = 0;
      }
      final payload = jsonEncode(<String, Object?>{
        'version': 2,
        'phase': phase,
        'build': appBuildCode,
        'consecutive_failures': failures,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      });
      await file.writeAsString('$payload\n', flush: true);
    } catch (_) {
      // Startup breadcrumbs are diagnostic only and must never block startup.
    }
  }

  static Future<Map<String, Object?>> _readStartupState({
    Directory? directory,
  }) async {
    try {
      final file = await _startupPhaseFile(directory: directory);
      if (!await file.exists()) return const <String, Object?>{};
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return const <String, Object?>{};
      final version = (decoded['version'] as num?)?.toInt() ?? 1;
      if (version != 1 && version != 2) return const <String, Object?>{};
      final phase = decoded['phase']?.toString();
      if (phase == null || !_startupPhases.contains(phase)) {
        return const <String, Object?>{};
      }
      return <String, Object?>{
        'phase': phase,
        'consecutive_failures':
            (decoded['consecutive_failures'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return const <String, Object?>{};
    }
  }

  static Future<String?> readStartupPhase({Directory? directory}) async =>
      (await _readStartupState(directory: directory))['phase']?.toString();

  static Future<int> startupFailureCount({Directory? directory}) async =>
      ((await _readStartupState(directory: directory))['consecutive_failures']
          as int?) ??
      0;

  static Future<File> _recoveryRequiredFile({Directory? directory}) async {
    final root = directory ?? await getApplicationSupportDirectory();
    await root.create(recursive: true);
    return File(
      '${root.path}${Platform.pathSeparator}$_recoveryRequiredFileName',
    );
  }

  static Future<void> requireRecovery({
    required String operation,
    required String message,
    String? failureType,
    Directory? directory,
  }) async {
    final state =
        recoveryRequiredNotifier.value ??
        RecoveryRequiredState(
          operation: operation,
          message: message,
          failureType: failureType,
        );
    recoveryRequiredNotifier.value = state;

    try {
      final file = await _recoveryRequiredFile(directory: directory);
      final payload = jsonEncode(<String, Object?>{
        'version': 1,
        'operation': state.operation,
        'failure_type': state.failureType,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      });
      await file.writeAsString('$payload\n', flush: true);
    } catch (e, stack) {
      // The current run must remain blocked even if the marker cannot be
      // persisted. Record the storage failure without replacing the original
      // recovery-required state.
      await record(e, stack);
    }
  }

  static Future<RecoveryRequiredState?> readRecoveryRequired({
    Directory? directory,
  }) async {
    final file = await _recoveryRequiredFile(directory: directory);
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
        throw const FormatException('Unsupported recovery marker.');
      }
      final operation = decoded['operation']?.toString().trim();
      if (operation == null || operation.isEmpty) {
        throw const FormatException('Missing recovery operation.');
      }
      final failureType = decoded['failure_type']?.toString().trim();
      final state = RecoveryRequiredState(
        operation: operation,
        message:
            'A previous financial operation could not verify its rollback. '
            'Recovery is required before normal use can continue.',
        failureType: failureType == null || failureType.isEmpty
            ? null
            : failureType,
      );
      recoveryRequiredNotifier.value = state;
      return state;
    } catch (e, stack) {
      await record(e, stack);
      final state = RecoveryRequiredState(
        operation: 'Previous recovery failure',
        message:
            'BudgetMate found a recovery-required marker that could '
            'not be read safely. Normal use stays blocked until a verified '
            'Recovery Backup succeeds.',
        failureType: e.runtimeType.toString(),
      );
      recoveryRequiredNotifier.value = state;
      return state;
    }
  }

  static Future<void> clearRecoveryRequired({Directory? directory}) async {
    final file = await _recoveryRequiredFile(directory: directory);
    if (await file.exists()) await file.delete();
    recoveryRequiredNotifier.value = null;
  }

  @visibleForTesting
  static void clearRecoveryRequiredForTesting() {
    recoveryRequiredNotifier.value = null;
  }

  static Future<Uri?> exportPrivacySafeReport() async {
    final directory = await getApplicationSupportDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}'
      'money_calendar_diagnostics.jsonl',
    );
    final entries = await file.exists()
        ? await file.readAsLines()
        : const <String>[];
    final report = StringBuffer()
      ..writeln('BudgetMate privacy-safe startup diagnostics')
      ..writeln('Generated: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln()
      ..writeln(
        'This report excludes financial amounts, account names, transaction '
        'names, PIN data, passphrases and database encryption keys.',
      )
      ..writeln()
      ..writeln('Last startup phase: ${await readStartupPhase() ?? 'unknown'}')
      ..writeln('Recorded local error entries: ${entries.length}');
    for (final entry in entries) {
      report.writeln(entry);
    }
    return FilePicker.saveFile(
      fileName: 'budgetmate-startup-diagnostics.txt',
      bytes: Uint8List.fromList(utf8.encode(report.toString())),
    );
  }

  static Future<void> record(Object error, StackTrace? stack) async {
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}money_calendar_diagnostics.jsonl',
      );
      final frames = (stack?.toString() ?? '')
          .split('\n')
          .where((line) => line.contains('package:money_calendar/'))
          .take(8)
          .map((line) => line.replaceAll(RegExp(r'\s+\([^)]*\)$'), ''))
          .toList(growable: false);
      final entry = jsonEncode(<String, Object?>{
        'time': DateTime.now().toUtc().toIso8601String(),
        'type': error.runtimeType.toString(),
        'frames': frames,
      });

      final existing = await file.exists()
          ? await file.readAsLines()
          : <String>[];
      final next = <String>[
        ...existing.skip(
          existing.length >= _maxEntries
              ? existing.length - _maxEntries + 1
              : 0,
        ),
        entry,
      ];
      await file.writeAsString('${next.join('\n')}\n', flush: true);
    } catch (_) {
      // Diagnostics must never become a reason the finance app fails.
    }
  }
}

class RecoveryRequiredPanel extends StatelessWidget {
  final RecoveryRequiredState state;

  const RecoveryRequiredPanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return Material(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.health_and_safety_outlined, size: 52),
                  const SizedBox(height: 12),
                  const Text(
                    'Recovery required',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Text(state.message, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    'Operation: ${state.operation}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Normal app use is blocked because the live database could '
                    'not be verified after a failed rollback. Do not reset, '
                    'overwrite or continue editing this installation. Close '
                    'and reopen BudgetMate; use Recovery Mode to inspect '
                    'and restore a verified Recovery Backup if required.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: LocalDiagnostics.exportPrivacySafeReport,
                    icon: const Icon(Icons.file_download_outlined),
                    label: const Text('Export privacy-safe diagnostics'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SafeErrorPanel extends StatelessWidget {
  const _SafeErrorPanel();

  @override
  Widget build(BuildContext context) {
    return Material(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  const Text(
                    'BudgetMate hit a local error.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Your financial data has not been sent anywhere. '
                    'A privacy-safe diagnostic was kept on this device.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: LocalDiagnostics.requestUiRecovery,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Return to Calendar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
