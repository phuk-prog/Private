import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/features/settings/settings_health.dart';

void main() {
  test(
    'unchecked health is neutral and a successful check is timestamped',
    () async {
      final timestamp = DateTime(2026, 12, 13, 12, 30);
      final controller = SettingsHealthController(
        check: () async => 'ok',
        clock: () => timestamp,
      );
      addTearDown(controller.dispose);
      expect(controller.phase, SettingsHealthPhase.notChecked);
      expect(controller.label, 'Not checked');
      expect(controller.lastCheckedAt, isNull);
      await controller.run();
      expect(controller.phase, SettingsHealthPhase.healthy);
      expect(controller.lastCheckedAt, timestamp);
      expect(controller.label, 'Healthy at last check');
    },
  );

  test(
    'repeated taps share one running check and cannot show stale success',
    () async {
      final pending = Completer<String>();
      var calls = 0;
      final controller = SettingsHealthController(
        check: () {
          calls++;
          return pending.future;
        },
      );
      addTearDown(controller.dispose);
      final first = controller.run();
      expect(controller.phase, SettingsHealthPhase.checking);
      expect(controller.label, 'Checking…');
      await controller.run();
      expect(calls, 1);
      pending.complete('foreign key check failed');
      await first;
      expect(controller.phase, SettingsHealthPhase.problem);
      expect(controller.label, 'Problem found');
    },
  );

  test(
    'a failed retry replaces healthy status without exposing exception text',
    () async {
      var fail = false;
      final controller = SettingsHealthController(
        check: () async {
          if (fail) throw StateError('synthetic private detail');
          return 'ok';
        },
      );
      addTearDown(controller.dispose);
      await controller.run();
      expect(controller.phase, SettingsHealthPhase.healthy);
      fail = true;
      await controller.run();
      expect(controller.phase, SettingsHealthPhase.problem);
      expect(controller.couldNotFinish, true);
      expect(controller.label, 'Check could not finish');
      expect(controller.label, isNot(contains('synthetic private detail')));
      fail = false;
      await controller.run();
      expect(controller.phase, SettingsHealthPhase.healthy);
      expect(controller.couldNotFinish, false);
    },
  );

  test('late completion after disposal does not publish or throw', () async {
    final pending = Completer<String>();
    final controller = SettingsHealthController(check: () => pending.future);
    var notifications = 0;
    controller.addListener(() => notifications++);
    final running = controller.run();
    expect(notifications, 1);
    controller.dispose();
    pending.complete('ok');
    await running;
    await controller.run();
    expect(notifications, 1);
    expect(controller.lastCheckedAt, isNull);
  });
}
