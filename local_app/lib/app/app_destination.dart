import 'package:flutter/material.dart';

/// The five pages on the bottom bar.
enum AppDestination {
  home('Home', Icons.home_rounded),
  calendar('Calendar', Icons.calendar_month_rounded),
  recurring('Payments', Icons.payments_rounded),
  accounts('Accounts', Icons.account_balance_wallet_rounded),
  more('More', Icons.menu_rounded);

  const AppDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}
