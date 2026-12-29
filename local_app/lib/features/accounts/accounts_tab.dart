part of '../../main.dart';

const _accountTypes = {
  'current': 'Current account',
  'savings': 'Savings',
  'cash': 'Cash',
  'other_asset': 'Other money I have',
  'credit_card': 'Credit card',
  'loan': 'Loan',
  'other_liability': 'Other money I owe',
};

String _accountKind(String type) =>
    const {'credit_card', 'loan', 'other_liability'}.contains(type)
    ? 'liability'
    : 'cash';

IconData _accountIcon(FinanceAccount account) => switch (account.accountType) {
  'savings' => Icons.savings_rounded,
  'cash' => Icons.payments_rounded,
  'credit_card' => Icons.credit_card_rounded,
  'loan' => Icons.account_balance_rounded,
  _ =>
    account.isLiability
        ? Icons.receipt_long_rounded
        : Icons.account_balance_wallet_rounded,
};

Debt? _debtById(LocalDatabase store, int? id) {
  for (final d in store.debts()) {
    if (id != null && d.id == id) return d;
  }
  return null;
}

/// What is owed on a card or loan: its debt if linked, or the last check.
int? _owedToday(LocalDatabase store, FinanceAccount account) {
  final debt = _debtById(store, account.linkedDebtId);
  if (debt != null) return debtOutstandingAt(debt, DateTime.now());
  BalanceAccountEntry? latest;
  for (final e in store.financialSnapshot.balanceEntries) {
    if (e.accountId != account.id) continue;
    if (latest == null || e.date.isAfter(latest.date)) latest = e;
  }
  return latest?.amountCents.abs();
}

class _AccountsTab extends StatelessWidget {
  final _Hub hub;
  const _AccountsTab({required this.hub});

  LocalDatabase get store => hub.store;

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final outlooks = _accountOutlooks(store);
    final owed = store.balanceAccounts().where((a) => a.isLiability).toList();
    final hasAccounts = outlooks.isNotEmpty || owed.isNotEmpty;
    final unassigned = _unassignedPayments(store);
    final loose = unassigned.payments.length + unassigned.debts.length;
    final checks = store.anchors().where((a) => !a.date.isAfter(today)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final now = _safeNow(store);
    final safe = now.safe;
    final moves = suggestMoves(outlooks, today);
    const white = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
    return _TabPage(
      title: 'Accounts',
      action: 'Add',
      onAction: () =>
          _openPage<void>(context, 'accounts/add', _AccountForm(hub: hub)),
      children: [
        _BlocksCard(
          color: palette.hero,
          onTap: safe == null
              ? null
              : () => _openPage<void>(context, 'safe', _SafePage(hub: hub)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Safe to spend', style: white),
              _FitText(
                _shortMoney(safe?.cents),
                _blocksDisplay(48, Colors.white),
              ),
              Text(
                checks.isEmpty
                    ? hasAccounts
                          ? 'Enter your balances to get started'
                          : 'Add your accounts, then enter what is in them'
                    : sameDay(checks.last.date, today)
                    ? 'Checked today'
                    : _balanceAge(store) >= balanceCheckDays
                    ? 'Last checked ${_balanceAge(store)} days ago'
                    : 'Last checked ${_onDay(checks.last.date)}',
                style: white,
              ),
              if (safe != null) ...[
                const SizedBox(height: 10),
                const Row(
                  children: [
                    Expanded(child: Text('How it’s worked out', style: white)),
                    Icon(Icons.chevron_right_rounded, color: Colors.white),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (outlooks.isNotEmpty) ...[
          _Heading(
            safe == null
                ? 'You have'
                : 'You have ${_shortMoney(now.forecast.days.first.closingBalanceCents)}',
          ),
          _RowsCard([for (final o in outlooks) _outlookRow(context, o, moves)]),
        ],
        if (loose > 0)
          _BlocksCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loose == 1
                      ? '1 payment has no account yet, so it is not counted '
                            'above.'
                      : '$loose payments have no account yet, so they are not '
                            'counted above.',
                  style: TextStyle(fontSize: 15, color: palette.ink),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () async {
                    final saved = await showDialog<bool>(
                      context: context,
                      builder: (_) => _AssignAccountsDialog(store: store),
                    );
                    if (saved == true) hub.changed();
                  },
                  child: const Text('Choose accounts'),
                ),
              ],
            ),
          ),
        if (owed.isNotEmpty) ...[
          const _Heading('You owe'),
          _RowsCard([
            for (final a in owed)
              _BlocksPaymentRow(
                leading: _CategoryChip(category: 'Debt', icon: _accountIcon(a)),
                title: a.label,
                detail: a.linkedDebtId == null
                    ? _accountTypes[a.accountType] ?? 'Money owed'
                    : 'Linked to ${_debtById(store, a.linkedDebtId)?.name ?? 'a debt'}',
                amount: _shortMoney(_owedToday(store, a)),
                onTap: () => _edit(context, a),
              ),
          ]),
        ],
        if (hasAccounts)
          _BigButton(
            'Update balances',
            () => _openPage<void>(
              context,
              'accounts/balances',
              _BalancesPage(hub: hub),
            ),
          ),
        if (store.anchors().isNotEmpty)
          TextButton(
            onPressed: () => _openPage<void>(
              context,
              'accounts/past-balances',
              _PastBalancesPage(hub: hub),
            ),
            child: const Text(
              'Past balances',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  void _edit(BuildContext context, FinanceAccount account) => _openPage<void>(
    context,
    'accounts/edit',
    _AccountForm(hub: hub, existing: account),
  );

  Widget _outlookRow(
    BuildContext context,
    AccountOutlook o,
    List<AccountMove> moves,
  ) {
    final palette = _BlocksPalette.of(context);
    final color = !o.isKnown
        ? palette.cardAlt
        : o.isShort
        ? palette.warning
        : palette.good;
    return _BlocksPaymentRow(
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          !o.isKnown
              ? Icons.help_outline_rounded
              : o.isShort
              ? Icons.warning_rounded
              : _accountIcon(o.account),
          size: 23,
          color: moneyReadableForeground(color),
        ),
      ),
      title: o.account.label,
      detail: !o.isKnown
          ? 'No balance yet'
          : o.isShort
          ? moveAdvice(
              o,
              moves,
              today: DateTime.now(),
              money: _shortMoney,
              dateText: _shortDay,
            )
          : 'Enough for its bills',
      amount: _shortMoney(o.balanceTodayCents),
      onTap: () => _openPage<void>(
        context,
        'accounts/account',
        _AccountPage(hub: hub, id: o.account.id!),
      ),
    );
  }
}
