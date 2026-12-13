import 'package:flutter/foundation.dart';

enum SettingsHealthPhase { notChecked, checking, healthy, problem }

/// A completed check describes one point in time, never a permanent guarantee.
/// Raw database results and exceptions stay out of the presentation model.
class SettingsHealthController extends ChangeNotifier {
  final Future<String> Function() check;
  final DateTime Function() clock;
  SettingsHealthPhase phase = SettingsHealthPhase.notChecked;
  DateTime? lastCheckedAt;
  bool couldNotFinish = false;
  bool _disposed = false;

  SettingsHealthController({required this.check, DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  String get label => switch (phase) {
    SettingsHealthPhase.notChecked => 'Not checked',
    SettingsHealthPhase.checking => 'Checking…',
    SettingsHealthPhase.healthy => 'Healthy at last check',
    SettingsHealthPhase.problem =>
      couldNotFinish ? 'Check could not finish' : 'Problem found',
  };

  Future<void> run() async {
    if (_disposed || phase == SettingsHealthPhase.checking) return;
    phase = SettingsHealthPhase.checking;
    couldNotFinish = false;
    notifyListeners();
    try {
      final result = await check();
      if (_disposed) return;
      phase = result == 'ok'
          ? SettingsHealthPhase.healthy
          : SettingsHealthPhase.problem;
    } catch (_) {
      if (_disposed) return;
      phase = SettingsHealthPhase.problem;
      couldNotFinish = true;
    }
    if (_disposed) return;
    lastCheckedAt = clock();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
