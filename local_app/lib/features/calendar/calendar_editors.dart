part of '../../main.dart';

/// Month picker, one-off delete and bank detail sheets.
extension _CalendarEditors on _CalendarTabState {
  Future<void> _deleteOneOff(OneOffTransaction tx) async {
    if (!canMutateCalendarTransaction(tx)) {
      await _showBankTransactionDetails(tx);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${tx.name}?'),
        content: const Text(
          'This removes the one-off transaction from the Calendar calculation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || tx.id == null) return;
    widget.store.deleteOneOff(tx.id!);
    widget.onChanged();
    if (mounted) _update(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            widget.store.addOneOff(
              OneOffTransaction(
                date: tx.date,
                name: tx.name,
                amountCents: tx.amountCents,
                direction: tx.direction,
                category: tx.category,
                iconKey: tx.iconKey,
                sourceType: tx.sourceType,
                accountId: tx.accountId,
                externalReference: tx.externalReference,
                matchState: tx.matchState,
                matchedRecurringPaymentId: tx.matchedRecurringPaymentId,
                matchedScheduledDate: tx.matchedScheduledDate,
              ),
            );
            widget.onChanged();
            if (mounted) _update(() {});
          },
        ),
      ),
    );
  }

  Future<void> _showMonthPicker() async {
    var year = widget.selectedMonth.year;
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
    final picked = await showDialog<DateTime>(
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
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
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
                    final selected =
                        year == widget.selectedMonth.year &&
                        month == widget.selectedMonth.month;
                    final child = Text(monthLabels[index]);
                    return selected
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
    if (picked != null) widget.onMonthChanged(picked);
  }

  Future<void> _showBankTransactionDetails(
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

  Future<void> _showBankBalanceDetails(BalanceAnchor anchor) async {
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
}
