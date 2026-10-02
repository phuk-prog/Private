import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/async_action_guard.dart';

void main() {
  test(
    'guard suppresses duplicate keyed async action and reports busy state',
    () async {
      final guard = AsyncActionGuard();
      final completer = Completer<void>();
      var calls = 0;
      var notifications = 0;
      guard.addListener(() => notifications++);

      final first = guard.run<void>('backup', () async {
        calls++;
        await completer.future;
      });
      expect(guard.isRunning('backup'), isTrue);

      final duplicate = await guard.run<int>('backup', () async {
        calls++;
        return 1;
      });
      expect(duplicate, isNull);
      expect(calls, 1);

      final independent = guard.run<void>('update', () async {
        calls++;
      });
      await independent;
      expect(calls, 2);
      expect(guard.isRunning('backup'), isTrue);

      completer.complete();
      await first;

      expect(guard.isRunning('backup'), isFalse);
      expect(guard.hasRunningActions, isFalse);
      expect(notifications, greaterThanOrEqualTo(4));
      guard.dispose();
    },
  );
}
