import 'package:flutter/material.dart';

enum AppDestination {
  calendar('Calendar', Icons.calendar_month),
  recurring('Recurring', Icons.repeat),
  balance('Balance', Icons.account_balance_wallet),
  debts('Debts', Icons.payments),
  settings('Settings', Icons.settings);

  final String label;
  final IconData icon;

  const AppDestination(this.label, this.icon);

  static AppDestination fromIndex(int index) =>
      values[index.clamp(0, values.length - 1)];
}
