import 'package:flutter/material.dart';

/// Primary destination identity is shared by every navigation presentation.
/// Integer indices exist only at the boundary with Material navigation widgets.
enum AppDestination {
  calendar('Calendar', Icons.calendar_month),
  recurring('Recurring', Icons.repeat),
  balance('Balance', Icons.account_balance_wallet),
  debts('Debts', Icons.payments),
  settings('Settings', Icons.settings);

  const AppDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}
