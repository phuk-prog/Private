part of '../../main.dart';

/// Chooses which account a payment uses. Hidden until an account exists.
class _AccountField extends StatelessWidget {
  final LocalDatabase store;
  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  const _AccountField({
    required this.store,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final accounts = spendingAccounts(store.balanceAccounts());
    if (accounts.isEmpty) return const SizedBox.shrink();
    final known = accounts.any((a) => a.id == value) ? value : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: DropdownButtonFormField<int?>(
        key: ValueKey('account-field-$known-${accounts.length}'),
        isExpanded: true,
        value: known,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('Not chosen')),
          for (final a in accounts)
            DropdownMenuItem<int?>(
              value: a.id,
              child: Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

String _accountFieldLabel(String direction) =>
    direction == 'in' ? 'Goes into' : 'Comes out of';

/// The account label for a payment, or null when none is chosen.
String? _accountLabel(LocalDatabase store, int? accountId) {
  if (accountId == null) return null;
  for (final a in store.balanceAccounts()) {
    if (a.id == accountId) return a.label;
  }
  return null;
}

/// Everything saved. With [ticks], payments sit on the day the money really
/// goes; without, on the day they were due, for lists that show both.
FinanceInputs _allInputs(LocalDatabase store, {bool ticks = true}) {
  final inputs = FinanceInputs(
    anchors: store.anchors(),
    recurring: store.recurringPayments(),
    oneOffs: store.oneOffs(),
    debts: store.debts(),
    occurrences: store.paymentOccurrences(),
  );
  if (!ticks) return inputs;
  final today = day(DateTime.now());
  return applyTicks(
    inputs,
    ticks: store.billTicks(),
    manual: store.manualPayments(),
    today: today,
    holidays: holidaysForRange(
      addCalendarDays(today, -manualReachDays),
      today,
      store.region,
      store.holidays(),
    ),
  );
}

/// Checks each account against its own payments for the next month.
List<AccountOutlook> _accountOutlooks(LocalDatabase store) {
  final accounts = spendingAccounts(store.balanceAccounts());
  if (accounts.isEmpty) return const [];
  final today = day(DateTime.now());
  final through = forecastEndForMonths(today, 1);
  final inputs = _allInputs(store);
  final entries = store.financialSnapshot.balanceEntries;
  final holidays = holidaysForRange(
    today,
    through,
    store.region,
    store.holidays(),
  );
  return [
    for (final account in accounts)
      accountOutlook(
        account: account,
        inputs: inputs,
        entries: entries,
        today: today,
        through: through,
        holidays: holidays,
      ),
  ];
}

/// What savings accounts in the current view will hold. Null when that is not
/// part of the same balance check, or when savings are all there is to see.
ForecastProjection? _savingsForecast(
  LocalDatabase store,
  FinanceInputs inputs,
  AccountScope? scope,
  DateTime through,
) {
  final accounts = [
    for (final a in spendingAccounts(store.balanceAccounts()))
      if (scope == null || scope.accountIds.contains(a.id)) a,
  ];
  final ids = {
    for (final a in accounts)
      if (a.isSavings) a.id!,
  };
  if (ids.isEmpty || ids.length == accounts.length) return null;
  final today = day(DateTime.now());
  final savings = inputs.forAccounts(
    ids,
    store.financialSnapshot.balanceEntries,
  );
  DateTime? latest(FinanceInputs i) {
    DateTime? out;
    for (final a in i.anchors) {
      final date = day(a.date);
      if (!date.isAfter(today) && (out == null || date.isAfter(out))) {
        out = date;
      }
    }
    return out;
  }

  final checked = latest(savings);
  if (checked == null || checked != latest(inputs)) return null;
  return savings.forecast(
    start: today,
    end: through,
    thresholdCents: 0,
    holidays: holidaysForRange(today, through, store.region, store.holidays()),
  );
}

typedef _Unassigned = ({List<RecurringPayment> payments, List<Debt> debts});

/// Active payments that no account check can include yet.
_Unassigned _unassignedPayments(LocalDatabase store) {
  final known = {
    for (final a in spendingAccounts(store.balanceAccounts())) a.id,
  };
  if (known.isEmpty) return (payments: const [], debts: const []);
  final today = day(DateTime.now());
  return (
    payments: [
      for (final r in store.recurringPayments())
        if (r.active &&
            r.id != null &&
            !known.contains(r.accountId) &&
            (r.endDate == null || !r.endDate!.isBefore(today)))
          r,
    ],
    debts: [
      for (final d in store.debts())
        if (d.active &&
            d.id != null &&
            !known.contains(d.paymentAccountId) &&
            debtOutstandingAt(d, today) > 0)
          d,
    ],
  );
}

/// The account pieces shared by the calendar and forecast screens.
class _AccountsView {
  final Widget? chips;
  final List<Widget> banners;
  final Widget card;
  const _AccountsView({
    required this.chips,
    required this.banners,
    required this.card,
  });
}

class _AccountChips extends StatelessWidget {
  final List<AccountScope> scopes;
  final AccountScope? selected;
  final List<AccountOutlook> outlooks;
  final ValueChanged<AccountScope?> onSelect;
  const _AccountChips({
    required this.scopes,
    required this.selected,
    required this.outlooks,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    key: const Key('account-chips'),
    spacing: 8,
    children: [
      ChoiceChip(
        showCheckmark: false,
        label: const Text('Everyone'),
        selected: selected == null,
        onSelected: (_) => onSelect(null),
      ),
      for (final scope in scopes) _chip(scope),
    ],
  );

  Widget _chip(AccountScope scope) {
    final mine = outlooks.where((o) => scope.accountIds.contains(o.account.id));
    final short = mine.any((o) => o.isShort);
    final known = mine.every((o) => o.isKnown);
    return Semantics(
      hint: short
          ? 'Not enough for the bills'
          : known
          ? 'Enough for the bills'
          : 'Balance not set',
      child: ChoiceChip(
        showCheckmark: false,
        avatar: Icon(
          short
              ? Icons.warning_rounded
              : known
              ? Icons.check_circle_rounded
              : Icons.help_outline_rounded,
          size: 18,
        ),
        label: Text(scope.label),
        selected: scope.sameAs(selected),
        onSelected: (_) => onSelect(scope),
      ),
    );
  }
}

/// Answers "is there enough in each account to pay its bills?".
class _AccountOutlookCard extends StatelessWidget {
  final List<AccountOutlook> outlooks;
  final List<AccountMove> moves;
  final int unassigned;
  final ValueChanged<AccountOutlook> onOpen;
  final VoidCallback onAssign;
  final VoidCallback onBalance;
  const _AccountOutlookCard({
    required this.outlooks,
    required this.moves,
    required this.unassigned,
    required this.onOpen,
    required this.onAssign,
    required this.onBalance,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    if (outlooks.isEmpty) {
      return _BlocksCard(
        onTap: onBalance,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Split money by account',
              style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Add each person\'s accounts to see if there is enough in each '
              'one to pay its bills.',
              style: TextStyle(fontSize: 15, color: palette.soft),
            ),
          ],
        ),
      );
    }
    return _BlocksCard(
      child: Column(
        key: const Key('account-outlook-card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Enough for the bills?',
            style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
          ),
          Text(
            'Up to ${_shortDay(outlooks.first.through)}',
            style: TextStyle(fontSize: 13, color: palette.soft),
          ),
          const SizedBox(height: 4),
          for (final o in outlooks)
            if (o.isShort) _row(palette, o),
          for (final o in outlooks)
            if (!o.isShort) _row(palette, o),
          if (unassigned > 0) ...[
            const SizedBox(height: 8),
            Text(
              '$unassigned ${unassigned == 1 ? 'payment has' : 'payments have'} '
              'no account yet, so ${unassigned == 1 ? 'it is' : 'they are'} '
              'not counted here.',
              style: TextStyle(fontSize: 14, color: palette.ink),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: onAssign,
                child: const Text('Choose accounts'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(_BlocksPalette palette, AccountOutlook o) {
    final color = !o.isKnown
        ? palette.cardAlt
        : o.isShort
        ? palette.warning
        : palette.good;
    final String detail;
    if (!o.isKnown) {
      detail = 'Add its balance to check';
    } else if (o.isShort) {
      detail =
          '${_shortMoney(o.shortByCents)} short from '
          '${_shortDay(o.firstShortDate ?? o.lowestDate!)}';
    } else {
      detail =
          '${o.account.isSavings ? 'Savings' : 'Enough'}. '
          'Lowest ${_shortMoney(o.lowestCents)} on ${_shortDay(o.lowestDate!)}';
    }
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
              : Icons.check_rounded,
          size: 24,
          color: moneyReadableForeground(color),
        ),
      ),
      title: o.account.label,
      detail: detail,
      amount: _shortMoney(o.balanceTodayCents),
      amountDetail: o.isKnown ? '${_shortMoney(o.moneyOutCents)} due' : null,
      onTap: () => o.isKnown ? onOpen(o) : onBalance(),
    );
  }
}

/// One warning per account that will run out, shown above the calendar.
class _ShortAccountBanner extends StatelessWidget {
  final AccountOutlook outlook;
  final List<AccountMove> moves;
  final VoidCallback onTap;
  const _ShortAccountBanner({
    required this.outlook,
    required this.moves,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = _BlocksPalette.of(context).warning;
    final ink = moneyReadableForeground(color);
    return _BlocksCard(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Icon(Icons.warning_rounded, color: ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${outlook.account.label} cannot cover its bills from '
                  '${_shortDay(outlook.firstShortDate ?? outlook.lowestDate!)}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  moveAdvice(
                    outlook,
                    moves,
                    today: DateTime.now(),
                    money: _shortMoney,
                    dateText: _shortDay,
                  ),
                  style: TextStyle(fontSize: 15, color: ink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lists every payment without an account so all can be set in one place.
class _AssignAccountsDialog extends StatefulWidget {
  final LocalDatabase store;
  const _AssignAccountsDialog({required this.store});

  @override
  State<_AssignAccountsDialog> createState() => _AssignAccountsDialogState();
}

class _AssignAccountsDialogState extends State<_AssignAccountsDialog> {
  late final _Unassigned items = _unassignedPayments(widget.store);
  final Map<int, int> _payments = {};
  final Map<int, int> _debts = {};

  Widget _item(
    String title,
    String label,
    int? value,
    ValueChanged<int?> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        _AccountField(
          store: widget.store,
          label: label,
          value: value,
          onChanged: onChanged,
        ),
      ],
    ),
  );

  void _choose(Map<int, int> target, int id, int? account) => setState(() {
    if (account == null) {
      target.remove(id);
    } else {
      target[id] = account;
    }
  });

  void _save() {
    for (final entry in _payments.entries) {
      widget.store.assignRecurringAccount(entry.key, entry.value);
    }
    for (final entry in _debts.entries) {
      widget.store.assignDebtAccount(entry.key, entry.value);
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose accounts'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Pick whose account each payment uses.'),
            for (final r in items.payments)
              _item(
                '${r.name}, ${_shortMoney(r.amountCents, signed: true)}',
                _accountFieldLabel(r.direction),
                _payments[r.id],
                (v) => _choose(_payments, r.id!, v),
              ),
            for (final d in items.debts)
              _item(
                '${d.name}, ${_shortMoney(-d.defaultPaymentCents)}',
                _accountFieldLabel('out'),
                _debts[d.id],
                (v) => _choose(_debts, d.id!, v),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _payments.isEmpty && _debts.isEmpty ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}
