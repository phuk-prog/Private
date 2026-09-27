import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class LocalDiagnostics {
  static final ValueNotifier<int> recoveryNotifier = ValueNotifier<int>(0);
  static const int _maxEntries = 100;
  static String _recoveryContext='A local app operation needs to be recovered.';

  static String get recoveryContext=>_recoveryContext;

  static void install() {
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      previousFlutterHandler?.call(details);
      unawaited(record(details.exception, details.stack));
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record(error, stack));
      requestUiRecovery(
        context:'An unexpected asynchronous operation failed locally.',
      );
      return true;
    };

    ErrorWidget.builder = (_) => const _SafeErrorPanel();
  }

  static void requestUiRecovery({
    String context='A local app operation needs to be recovered.',
  }) {
    _recoveryContext=context;
    recoveryNotifier.value++;
  }

  static Future<Uri?> exportPrivacySafeReport() async {
    final directory=await getApplicationSupportDirectory();
    final file=File(
      '${directory.path}${Platform.pathSeparator}'
      'money_calendar_diagnostics.jsonl',
    );
    final entries=await file.exists()
        ?await file.readAsLines()
        :const <String>[];
    final report=StringBuffer()
      ..writeln('Money Calendar privacy-safe startup diagnostics')
      ..writeln('Generated: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln()
      ..writeln(
        'This report excludes financial amounts, account names, transaction '
        'names, PIN data, passphrases and database encryption keys.',
      )
      ..writeln()
      ..writeln('Recorded local error entries: ${entries.length}');
    for(final entry in entries){
      report.writeln(entry);
    }
    return FilePicker.saveFile(
      fileName:'money-calendar-startup-diagnostics.txt',
      bytes:Uint8List.fromList(utf8.encode(report.toString())),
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

      final existing =
          await file.exists() ? await file.readAsLines() : <String>[];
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
                    'Money Calendar hit a local error.',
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
