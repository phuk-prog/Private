part of '../../main.dart';

/// Whole pounds, for figures that are only estimates.
String _roughMoney(int cents) => _shortMoney((cents / 100).round() * 100);

/// One debt, with everything you can do to it.
class _DebtPage extends StatelessWidget {
  final _Hub hub;
  final int id;
  const _DebtPage({required this.hub, required this.id});

  LocalDatabase get store => hub.store;

  Future<void> _setActive(BuildContext context, Debt d) async {
    if (d.active &&
        !await _confirm(
          context,
          title: 'Archive ${d.name}?',
          message:
              'Its payments stop appearing on your calendar. The history is '
              'kept and you can reopen it later.',
          action: 'Archive',
        )) {
      return;
    }
    store.updateDebt(
      Debt(
        id: d.id,
        name: d.name,
        type: d.type,
        originalBalanceCents: d.originalBalanceCents,
        defaultPaymentCents: d.defaultPaymentCents,
        paymentFrequency: d.paymentFrequency,
        paymentStartDate: d.paymentStartDate,
        customEvery: d.customEvery,
        customUnit: d.customUnit,
        active: !d.active,
        repayments: d.repayments,
        paymentChanges: d.paymentChanges,
        balanceAnchors: d.balanceAnchors,
        paymentAccountId: d.paymentAccountId,
      ),
    );
    hub.changed();
  }

  Future<void> _delete(BuildContext context, Debt d) async {
    if (!await _confirm(
      context,
      title: 'Delete ${d.name}?',
      message:
          'This also deletes its payments and history. Accounts linked to it '
          'are kept.',
      action: 'Delete',
    )) {
      return;
    }
    if (!context.mounted || _debtById(store, id) == null) return;
    final undo = store.deleteDebtForUndo(id);
    _say(
      context,
      '${d.name} deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          store.restoreDeletedDebt(undo);
          hub.changed();
        },
      ),
    );
    Navigator.of(context).pop();
    hub.changed();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final d = _debtById(store, id);
      if (d == null) return const _Page(title: 'Debt', children: []);
      final palette = _BlocksPalette.of(context);
      final now = DateTime.now();
      final plan = projectDebt(d, now);
      final linked = _debtIsLinked(store, d);
      final recorded = recordedDebtPayments(d, now).length;
      void open(String name, Widget page) =>
          _openPage<void>(context, 'debts/$name', page);
      return _Page(
        title: d.name,
        bottom: TextButton(
          onPressed: () => _delete(context, d),
          child: Text(
            'Delete debt',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: palette.negative,
            ),
          ),
        ),
        children: [
          _BlocksPair([
            _BlocksFact(
              label: 'Left to pay',
              value: _shortMoney(plan.outstandingCents),
              color: const Color(0xFF8A1C3A),
              size: 27,
            ),
            _BlocksFact(
              label: 'Paid off',
              value: !d.active
                  ? 'Archived'
                  : plan.outstandingCents == 0
                  ? 'Done'
                  : plan.payoffDate == null
                  ? (d.aprBasisPoints > 0 && plan.futurePayments.isNotEmpty
                        ? 'Never'
                        : 'Not known')
                  : _monthYear(plan.payoffDate!),
              size: 27,
            ),
          ]),
          if (d.active && d.aprBasisPoints > 0 && plan.outstandingCents > 0)
            _Note(
              plan.interestCents == null
                  ? '$_neverCleared Pay more each time to clear it.'
                  : 'About ${_roughMoney(plan.interestCents!)} of interest still '
                        'to pay at ${aprText(d.aprBasisPoints)}.',
            ),
          if (interestSince(d, now) case final DateTime since
              when d.active &&
                  plan.outstandingCents > 0 &&
                  since.isBefore(day(now)))
            _Note(
              'What you owe includes interest estimated since '
              '${_onDay(since)}. Enter the figure from your statement to put '
              'it right.',
            ),
          _RowsCard([
            if (d.active && plan.futurePayments.length > 1)
              _LinkRow(
                'What if I paid more?',
                detail: 'See the time and interest you’d save',
                onTap: () => open('what-if', _DebtWhatIfPage(hub: hub, id: id)),
              ),
            if (d.active && plan.futurePayments.isNotEmpty)
              _LinkRow(
                'Change future payments',
                detail: 'From a date you pick',
                onTap: () =>
                    open('future', _FuturePaymentsForm(hub: hub, debt: d)),
              ),
            _LinkRow(
              'Payment history',
              detail: recorded == 1 ? '1 payment' : '$recorded payments',
              onTap: () => open('history', _DebtHistoryPage(hub: hub, id: id)),
            ),
            if (!linked)
              _LinkRow(
                'Update what I owe',
                detail: 'Use the figure from your lender',
                onTap: () => open('owed', _DebtBalanceForm(hub: hub, debt: d)),
              ),
            _LinkRow(
              'Edit debt',
              detail: 'Name, payment, interest and dates',
              onTap: () => open('edit', _DebtForm(hub: hub, existing: d)),
            ),
            _LinkRow(
              d.active ? 'Archive' : 'Reopen',
              detail: d.active
                  ? 'Keep the history, stop the payments'
                  : 'Put its payments back on your calendar',
              onTap: () => _setActive(context, d),
            ),
          ]),
          if (linked)
            const _Note(
              'This is linked to one of your accounts, so you change what you '
              'owe under Accounts, Update balances.',
            ),
        ],
      );
    },
  );
}

class _DebtWhatIfPage extends StatefulWidget {
  final _Hub hub;
  final int id;
  const _DebtWhatIfPage({required this.hub, required this.id});

  @override
  State<_DebtWhatIfPage> createState() => _DebtWhatIfPageState();
}

class _DebtWhatIfPageState extends State<_DebtWhatIfPage> {
  int _extra = 2500;

  @override
  Widget build(BuildContext context) {
    final d = _debtById(widget.hub.store, widget.id);
    if (d == null) return const _Page(title: 'Debt', children: []);
    final palette = _BlocksPalette.of(context);
    final usual = projectDebt(d, DateTime.now());
    final more = _withExtra(d, _extra);
    final before = usual.payoffDate;
    final after = more.payoffDate;
    return _Page(
      title: 'What if I paid more?',
      children: [
        _Note(
          'You pay ${_shortMoney(d.defaultPaymentCents)} now. Add this much to '
          'each payment:',
        ),
        _Segments<int>(
          options: {
            for (final cents in const [2500, 5000, 10000])
              cents: _shortMoney(cents, signed: true),
          },
          selected: _extra,
          onChanged: (v) => setState(() => _extra = v),
        ),
        if (after == null)
          const _BlocksCard(child: _Note(_neverCleared))
        else ...[
          _BlocksFact(
            label: 'You would finish',
            value: _shortDayWithYear(after),
            detail: before == null
                ? 'Your payments now never clear it'
                : before.isAfter(after)
                ? '${_sooner(before, after)} than ${_shortDayWithYear(before)}'
                : 'The same as now',
            color: palette.good,
            size: 32,
          ),
          if (d.aprBasisPoints > 0)
            _BlocksFact(
              label: usual.interestCents == null
                  ? 'Interest you would pay'
                  : 'Interest you would save',
              value: _roughMoney(
                usual.interestCents == null
                    ? more.interestCents!
                    : usual.interestCents! - more.interestCents!,
              ),
              detail: 'At ${aprText(d.aprBasisPoints)}',
              size: 32,
            )
          else
            const _Note(
              'No interest rate is saved for this debt. If it has one, add it '
              'under Edit debt to see what you would save.',
            ),
        ],
        const _Note(
          'This is an estimate and nothing is saved. Check your lender does '
          'not charge for paying early.',
        ),
      ],
    );
  }
}

class _DebtHistoryPage extends StatefulWidget {
  final _Hub hub;
  final int id;
  const _DebtHistoryPage({required this.hub, required this.id});

  @override
  State<_DebtHistoryPage> createState() => _DebtHistoryPageState();
}

class _DebtHistoryPageState extends State<_DebtHistoryPage> {
  int _visible = 12;

  LocalDatabase get store => widget.hub.store;

  bool _manual(DebtBalanceAnchor a) {
    final note = a.note?.trim() ?? '';
    return note.isEmpty || note == 'Manual current balance';
  }

  Future<void> _changeDate(Debt d, DebtRepayment p) async {
    final picked = await showDatePicker(
      context: context,
      helpText: 'New date for this payment',
      firstDate: DateTime(2000),
      lastDate: addCalendarDays(DateTime.now(), 60),
      initialDate: p.date,
    );
    if (picked == null || !mounted) return;
    store.moveDebtPayment(
      d,
      due: _usualDate(d, p.date),
      from: p.date,
      to: day(picked),
      amountCents: p.amountCents,
      now: DateTime.now(),
    );
    widget.hub.changed();
  }

  Future<void> _deletePayment(DebtRepayment p) async {
    if (p.id == null ||
        !await _confirm(
          context,
          title: 'Delete this payment?',
          message: '${_shortMoney(p.amountCents)} on ${_dayName(p.date)}',
          action: 'Delete',
        )) {
      return;
    }
    store.deleteRepaymentById(p.id!);
    widget.hub.changed();
  }

  Future<void> _correction(Debt d, DebtBalanceAnchor a) async {
    final picked = await _choose<String>(
      context,
      title: _dayName(a.date),
      options: const {'edit': 'Edit', 'delete': 'Delete'},
      selected: '',
    );
    if (picked == null || !mounted) return;
    if (picked.value == 'edit') {
      await _openPage<void>(
        context,
        'debts/owed',
        _DebtBalanceForm(hub: widget.hub, debt: d, existing: a),
      );
    } else if (await _confirm(
      context,
      title: 'Delete this figure?',
      message:
          'What you owe will be worked out from the figure before it and the '
          'payments you recorded.',
      action: 'Delete',
    )) {
      store.deleteDebtBalanceAnchor(d.id!, a.date);
      widget.hub.changed();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.hub,
    builder: (context, _) {
      final d = _debtById(store, widget.id);
      if (d == null) return const _Page(title: 'Debt', children: []);
      final now = DateTime.now();
      final paid = recordedDebtPayments(d, now).reversed.toList();
      final figures = [...d.balanceAnchors]
        ..sort((a, b) => b.date.compareTo(a.date));
      final planned = d.active
          ? projectDebt(d, now).futurePayments
          : const <DebtPaymentProjection>[];
      final palette = _BlocksPalette.of(context);
      Widget money(int cents) => Text(
        _shortMoney(cents),
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      );
      return _Page(
        title: 'Payment history',
        children: [
          if (paid.isEmpty)
            const _Note('You have not recorded any payments yet.')
          else ...[
            const _Heading('Paid'),
            _RowsCard([
              for (final p in paid)
                _LinkRow(
                  _dayName(p.date),
                  detail: p.isExtra
                      ? 'Extra payment'
                      : 'Tap to change the date',
                  onTap: p.isExtra || p.id == null
                      ? null
                      : () => _changeDate(d, p),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      money(p.amountCents),
                      if (p.id != null)
                        IconButton(
                          tooltip: 'Delete payment',
                          onPressed: () => _deletePayment(p),
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: palette.soft,
                          ),
                        ),
                    ],
                  ),
                ),
            ]),
          ],
          if (figures.isNotEmpty)
            _Fold(
              title: 'Figures from your lender',
              detail: figures.length == 1
                  ? '1 time you set what you owe'
                  : '${figures.length} times you set what you owe',
              children: [
                _RowsCard([
                  for (final a in figures)
                    _LinkRow(
                      _dayName(a.date),
                      detail: _manual(a)
                          ? 'Entered by you'
                          : a.note == 'Linked account balance check'
                          ? 'From Update balances'
                          : a.note == 'Connected bank balance correction'
                          ? 'From your bank'
                          : a.note,
                      trailing: money(a.balanceCents),
                      onTap: _manual(a) ? () => _correction(d, a) : null,
                    ),
                ]),
              ],
            ),
          if (planned.isNotEmpty)
            _Fold(
              title: 'Still to pay',
              detail: planned.length == 1
                  ? '1 payment'
                  : '${planned.length} payments',
              children: [
                _RowsCard([
                  for (final p in planned.take(_visible))
                    _ValueRow(
                      _dayName(p.date),
                      _shortMoney(p.amountCents),
                      detail: p.overridden ? 'Changed amount' : '',
                    ),
                ]),
                if (planned.length > _visible)
                  _SoftButton(
                    'Show more (${planned.length - _visible} left)',
                    () => setState(() => _visible += 24),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
