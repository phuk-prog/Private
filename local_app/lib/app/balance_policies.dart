import '../models.dart';

bool canRecordActualBalanceCheck(
  DateTime date, {
  required DateTime today,
}) {
  final value=DateTime(date.year,date.month,date.day);
  final cutoff=DateTime(today.year,today.month,today.day);
  return !value.isAfter(cutoff);
}

bool canEditBalanceAnchor(BalanceAnchor anchor) =>
    !anchor.isBankCorrection;

bool requiresBankDisconnect(FinanceAccount account) =>
    account.isConnected && account.connectionRef!=null;
