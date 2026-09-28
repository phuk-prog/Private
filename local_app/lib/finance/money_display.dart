import 'financial_input.dart';

String formatMoneyDisplay(int? cents, {required String currencySymbol}) {
  if (cents == null) return 'Unknown';
  final sign = cents < 0 ? '-' : '';
  final parts = formatFinancialAmount(cents.abs()).split('.');
  final digits = parts[0];
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (match) => ',',
  );
  return sign + currencySymbol + grouped + '.' + parts[1];
}
