import '../models.dart';

class FinancialSnapshot {
  final List<RecurringPayment> recurring;
  final List<PaymentOccurrence> paymentOccurrences;
  final List<OneOffTransaction> oneOffs;
  final List<BalanceAnchor> anchors;
  final List<FinanceAccount> accounts;
  final List<BalanceAccountEntry> balanceEntries;
  final Set<DateTime> holidays;
  final List<Debt> debts;

  const FinancialSnapshot({
    required this.recurring,
    required this.paymentOccurrences,
    required this.oneOffs,
    required this.anchors,
    required this.accounts,
    required this.balanceEntries,
    required this.holidays,
    required this.debts,
  });

  static const empty = FinancialSnapshot(
    recurring: <RecurringPayment>[],
    paymentOccurrences: <PaymentOccurrence>[],
    oneOffs: <OneOffTransaction>[],
    anchors: <BalanceAnchor>[],
    accounts: <FinanceAccount>[],
    balanceEntries: <BalanceAccountEntry>[],
    holidays: <DateTime>{},
    debts: <Debt>[],
  );

  List<FinanceAccount> get activeAccounts =>
      accounts.where((account) => account.active).toList(growable: false);

  List<BalanceAccountEntry> entriesFor(DateTime date) =>
      balanceEntries
          .where((entry) =>
              entry.date.year == date.year &&
              entry.date.month == date.month &&
              entry.date.day == date.day)
          .toList(growable: false);
}
