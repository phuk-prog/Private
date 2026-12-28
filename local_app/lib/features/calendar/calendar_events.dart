part of '../../main.dart';

Future<DateTime?> _pickMonth(BuildContext context, DateTime selected) async {
  var year = selected.year;
  const monthLabels = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return showDialog<DateTime>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Choose month'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous year',
                    onPressed: year <= 2000
                        ? null
                        : () => setDialogState(() => year--),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      '$year',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next year',
                    onPressed: year >= 2100
                        ? null
                        : () => setDialogState(() => year++),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  childAspectRatio: 2.1,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: 12,
                itemBuilder: (context, index) {
                  final month = index + 1;
                  final current =
                      year == selected.year && month == selected.month;
                  final child = Text(monthLabels[index]);
                  return current
                      ? FilledButton.tonal(
                          onPressed: () => Navigator.pop(
                            dialogContext,
                            DateTime(year, month, 1),
                          ),
                          child: child,
                        )
                      : TextButton(
                          onPressed: () => Navigator.pop(
                            dialogContext,
                            DateTime(year, month, 1),
                          ),
                          child: child,
                        );
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _showBankTransactionDetails(
  BuildContext context,
  OneOffTransaction transaction,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Bank transaction'),
      content: Text(
        '${transaction.name}\n'
        '${_dateText(transaction.date)} • ${_money(transaction.amountCents)}\n\n'
        'This transaction came from connected/imported bank data and is '
        'kept read-only so provider timestamps, matching and sync history '
        'cannot be rewritten as a manual transaction.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<void> _showBankBalanceDetails(
  BuildContext context,
  BalanceAnchor anchor,
) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Bank balance correction'),
      content: Text(
        '${_dateText(anchor.date)} • ${_money(anchor.totalCents)}\n\n'
        'This balance came from provider data and is kept read-only. '
        'Create a separate manual balance check if you need to record a '
        'different trusted balance without changing the original bank fact.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

OneOffTransaction? _oneOffById(LocalDatabase store, int? id) {
  for (final t in store.oneOffs()) {
    if (id != null && t.id == id) return t;
  }
  return null;
}

BalanceAnchor? _anchorOn(LocalDatabase store, DateTime date) {
  for (final anchor in store.anchors()) {
    if (sameDay(anchor.date, date)) return anchor;
  }
  return null;
}

IconData _eventIcon(MoneyEvent e) => switch (e.kind) {
  'balance_anchor' => Icons.tune_rounded,
  'debt_repayment' ||
  'debt_recorded' ||
  'debt_extra' => Icons.credit_card_rounded,
  _ => _paymentIcon(e.iconKey),
};

String _eventStatus(MoneyEvent e) => switch (e.kind) {
  'debt_repayment' => 'Debt payment, not recorded yet',
  'debt_recorded' => 'Debt payment made',
  'debt_extra' => 'Extra debt payment made',
  'one_off' when e.sourceType == 'bank' => 'From your bank',
  'one_off' => 'One-off',
  _ => e.category,
};

/// Opens whatever a calendar, forecast or activity line came from.
Future<void> _openEvent(BuildContext context, _Hub hub, MoneyEvent e) async {
  if (e.sourceId != null &&
      const {
        'recurring',
        'actual_recurring',
        'debt_repayment',
        'debt_recorded',
      }.contains(e.kind)) {
    return _openPayment(context, hub, e);
  }
  switch (e.kind) {
    case 'balance_anchor':
      final anchor = _anchorOn(hub.store, e.date);
      if (anchor == null) return;
      await _showPastBalance(context, hub, anchor);
    case 'one_off':
      final transaction = _oneOffById(hub.store, e.sourceId);
      if (transaction == null) return;
      if (!canMutateCalendarTransaction(transaction)) {
        await _showBankTransactionDetails(context, transaction);
        return;
      }
      await _openPage<void>(
        context,
        'one-off/edit',
        _OneOffForm(hub: hub, date: transaction.date, existing: transaction),
      );
    case 'debt_repayment' || 'debt_recorded' || 'debt_extra':
      _openDebt(context, hub, e.sourceId);
    default:
      _openRecurring(context, hub, e.sourceId);
  }
}
