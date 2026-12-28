part of '../../main.dart';

class _PastBalancesPage extends StatelessWidget {
  final _Hub hub;
  const _PastBalancesPage({required this.hub});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final checks = hub.store.anchors().toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      return _Page(
        title: 'Past balances',
        children: [
          if (checks.isEmpty)
            const _Note('You have no saved balances yet.')
          else
            _RowsCard([
              for (final a in checks)
                _LinkRow(
                  _dayName(a.date),
                  detail: a.isBankCorrection ? 'From your bank' : null,
                  trailing: Text(
                    _shortMoney(a.totalCents),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: _BlocksPalette.of(context).ink,
                    ),
                  ),
                  onTap: () => _showPastBalance(context, hub, a),
                ),
            ]),
        ],
      );
    },
  );
}

/// One saved balance: what was in each account, with edit and delete.
Future<void> _showPastBalance(
  BuildContext context,
  _Hub hub,
  BalanceAnchor anchor,
) async {
  if (!canEditBalanceAnchor(anchor)) {
    await _showBankBalanceDetails(context, anchor);
    return;
  }
  final entries = hub.store.accountEntriesForDate(anchor.date);
  final owed = hub.store.liabilitiesForDate(anchor.date);
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Balances ${_onDay(anchor.date)}',
              style: _blocksDisplay(22, _BlocksPalette.of(sheetContext).ink),
            ),
            const SizedBox(height: 8),
            for (final e in entries)
              _ValueRow(
                e.accountName,
                _shortMoney(e.amountCents.abs()),
                detail: e.isLiability
                    ? 'You owed'
                    : e.amountCents < 0
                    ? 'Overdrawn'
                    : 'You had',
              ),
            _ValueRow('You could spend', _shortMoney(anchor.totalCents)),
            if (owed > 0) _ValueRow('You owed in total', _shortMoney(owed)),
            const SizedBox(height: 12),
            _BigButton('Edit', () => Navigator.pop(sheetContext, 'edit')),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext, 'delete'),
              child: Text(
                'Delete',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _BlocksPalette.of(sheetContext).negative,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted) return;
  if (action == 'edit') {
    await _openPage<void>(
      context,
      'accounts/balances',
      _BalancesPage(hub: hub, date: anchor.date),
    );
  } else if (action == 'delete') {
    if (!await _confirm(
      context,
      title: 'Delete these balances?',
      message:
          'Later balances will be worked out from the ones you saved before '
          '${_onDay(anchor.date)}.',
      action: 'Delete',
    )) {
      return;
    }
    hub.store.deleteBalanceCheck(anchor.date);
    hub.changed();
    if (context.mounted) _say(context, 'Balances deleted');
  }
}
