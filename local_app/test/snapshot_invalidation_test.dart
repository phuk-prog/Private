import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('snapshot_invalidation_');
    store = await LocalDatabase.openAtPath('${directory.path}/test.sqlite');
  });

  tearDown(() async {
    store.close();
    await directory.delete(recursive: true);
  });

  test('settings and security audit writes retain the financial snapshot', () {
    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 27),
        name: 'Synthetic bill',
        amountCents: -1200,
      ),
    );
    final before = store.financialSnapshot;
    final loads = store.financialSnapshotLoadCountForTesting;
    final changes = <void Function()>[
      () => store.setThemeMode('light'),
      () => store.setLayoutStyle(3),
      () => store.setBrightnessLevel(2),
      () => store.setTextSize('large'),
      () => store.setLayoutDensity('compact'),
      () => store.setAccentColor('blue'),
      () => store.setHighContrast(true),
      () => store.setReduceAnimation(true),
      () => store.setDateFormat('YYYY-MM-DD'),
      () => store.setLowBalanceThresholdCents(2500),
      () => store.setBackupReminderDays(14),
      () => store.setAutomaticBackupDays(7),
      () => store.setUpdateChannel('test'),
      () => store.setScreenPrivacyEnabled(true),
      () => store.setLockTimeoutSeconds(60),
      store.setPinEnabled,
      store.clearPin,
      () => store.setLastSync(DateTime(2026, 9, 27), 'Synthetic peer'),
    ];
    for (final change in changes) {
      change();
      expect(store.financialSnapshot, same(before));
    }
    expect(store.financialSnapshotLoadCountForTesting, loads);
    expect(
      store.db.select('SELECT * FROM audit_log').length,
      changes.length + 1,
    );
    expect(store.financialSnapshot.oneOffs.single.amountCents, -1200);
  });

  test('financial writes invalidate even if audit insertion fails', () {
    final before = store.financialSnapshot;
    store.db.execute('''CREATE TEMP TRIGGER fail_audit
      BEFORE INSERT ON audit_log
      BEGIN SELECT RAISE(ABORT, 'injected audit failure'); END''');
    expect(
      () => store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 27),
          name: 'Synthetic bill',
          amountCents: -1200,
        ),
      ),
      throwsException,
    );
    // This legacy write commits before its audit; never keep a stale cache.
    expect(store.financialSnapshot, isNot(same(before)));
    expect(store.financialSnapshot.oneOffs.single.amountCents, -1200);
  });

  test('financial edits still reload the next snapshot', () {
    final before = store.financialSnapshot;
    final id = store.insertDebt(
      'Synthetic debt',
      10000,
      1000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final afterInsert = store.financialSnapshot;
    expect(afterInsert, isNot(same(before)));
    expect(afterInsert.debts.single.id, id);
    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 27),
        name: 'Synthetic bill',
        amountCents: -1200,
      ),
    );
    expect(store.financialSnapshot.oneOffs.single.amountCents, -1200);
    expect(store.financialSnapshot.debts.single.id, id);
  });
  test(
    'UI refresh can reuse snapshot until a finance mutation invalidates it',
    () {
      final first = store.financialSnapshot;
      final firstLoads = store.financialSnapshotLoadCountForTesting;
      expect(store.financialSnapshot, same(first));
      expect(store.financialSnapshotLoadCountForTesting, firstLoads);

      store.setThemeMode('dark');
      expect(store.financialSnapshot, same(first));
      expect(store.financialSnapshotLoadCountForTesting, firstLoads);

      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 28),
          name: 'Mutation',
          amountCents: -500,
        ),
      );
      final after = store.financialSnapshot;
      expect(after, isNot(same(first)));
      expect(store.financialSnapshotLoadCountForTesting, firstLoads + 1);
    },
  );
}
