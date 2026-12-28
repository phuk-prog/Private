import 'package:flutter/material.dart';

/// The five pages on the bottom bar.
enum AppDestination {
  calendar('Calendar', Icons.calendar_month_rounded),
  recurring('Recurring', Icons.repeat_rounded),
  accounts('Accounts', Icons.account_balance_wallet_rounded),
  debts('Debts', Icons.trending_down_rounded),
  more('More', Icons.menu_rounded);

  const AppDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}
