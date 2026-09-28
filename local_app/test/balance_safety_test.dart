import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/balance_policies.dart';
import 'package:money_calendar/models.dart';

void main() {
  test('future dates are rejected for real balance checks', () {
    expect(
      canRecordActualBalanceCheck(
        DateTime(2026, 9, 27),
        today: DateTime(2026, 9, 26),
      ),
      false,
    );
    expect(
      canRecordActualBalanceCheck(
        DateTime(2026, 9, 26),
        today: DateTime(2026, 9, 26),
      ),
      true,
    );
  });

  test(
    'bank-derived balance anchors are read-only in generic balance editor',
    () {
      expect(
        canEditBalanceAnchor(
          BalanceAnchor(
            date: DateTime(2026, 9, 1),
            totalCents: 10000,
            sourceType: 'bank',
          ),
        ),
        false,
      );
      expect(
        canEditBalanceAnchor(
          BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 10000),
        ),
        true,
      );
    },
  );

  test('connected account removal requires lifecycle disconnect', () {
    expect(
      requiresBankDisconnect(
        const FinanceAccount(
          id: 1,
          name: 'Bank',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          connectionRef: 'connection-1',
        ),
      ),
      true,
    );
    expect(
      requiresBankDisconnect(
        const FinanceAccount(
          id: 2,
          name: 'Cash',
          accountType: 'cash',
          accountKind: 'cash',
        ),
      ),
      false,
    );
  });
}
