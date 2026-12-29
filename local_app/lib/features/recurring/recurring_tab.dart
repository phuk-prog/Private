part of '../../main.dart';

const _frequencies = {
  'weekly': 'Every week',
  'every_2_weeks': 'Every 2 weeks',
  'every_4_weeks': 'Every 4 weeks',
  'monthly': 'Every month',
  'quarterly': 'Every 3 months',
  'yearly': 'Every year',
  'custom': 'Something else',
};

String _repeatText(RecurringPayment r) {
  if (r.frequency == 'monthly') {
    return 'Every month, on the ${_ordinal(r.dueDay ?? 1)}';
  }
  if (r.frequency == 'custom' || r.frequency == 'other') {
    return 'Every ${r.customEvery ?? 1} ${r.customUnit ?? 'days'}';
  }
  return _frequencies[r.frequency] ?? r.frequency.replaceAll('_', ' ');
}

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

Set<DateTime> _holidays(LocalDatabase store, DateTime start, DateTime end) =>
    holidaysForRange(start, end, store.region, store.holidays());

List<DateTime> _nextDates(LocalDatabase store, RecurringPayment r, int count) {
  final start = day(DateTime.now());
  final end = addCalendarDays(start, 1100);
  return recurringOccurrences(
    r,
    start,
    end,
    _holidays(store, start, end),
  ).take(count).map((e) => e.date).toList();
}

int _amountOn(RecurringPayment r, DateTime date) {
  for (final m in r.movedDates.entries) {
    if (sameDay(m.value, date)) {
      return r.changedAmounts[m.key] ?? r.amountOn(m.key);
    }
  }
  return r.changedAmounts[day(date)] ?? r.amountOn(day(date));
}

/// The next price change still to come.
MapEntry<DateTime, int>? _nextPrice(RecurringPayment r) {
  final today = day(DateTime.now());
  final coming = [
    for (final e in r.priceChanges.entries)
      if (e.key.isAfter(today)) e,
  ]..sort((a, b) => a.key.compareTo(b.key));
  return coming.firstOrNull;
}

/// Recent and coming payments that were skipped or cost something else.
List<MapEntry<DateTime, int>> _oneTimeChanges(RecurringPayment r) {
  final from = addCalendarDays(day(DateTime.now()), -31);
  return [
    for (final e in r.changedAmounts.entries)
      if (!e.key.isBefore(from) &&
          (r.frozenThrough == null || e.key.isAfter(r.frozenThrough!)))
        e,
  ]..sort((a, b) => a.key.compareTo(b.key));
}

/// Past occurrences are frozen before a rule changes, so history never moves.
({DateTime through, List<PaymentOccurrence> occurrences}) _frozenHistory(
  LocalDatabase store,
  RecurringPayment r,
) {
  final through = addCalendarDays(day(DateTime.now()), -1);
  final start = r.frozenThrough == null
      ? r.startDate ?? DateTime(2000, 1, 1)
      : addCalendarDays(r.frozenThrough!, 1);
  if (start.isAfter(through)) {
    return (through: through, occurrences: <PaymentOccurrence>[]);
  }
  final events = recurringOccurrences(
    r,
    start,
    through,
    _holidays(store, start, through),
  );
  return (
    through: through,
    occurrences: [
      for (final e in events)
        PaymentOccurrence(
          recurringPaymentId: r.id,
          date: e.date,
          name: r.name,
          amountCents: e.amountCents,
          direction: r.direction,
          category: r.category,
          iconKey: r.iconKey,
          accountId: r.accountId,
        ),
    ],
  );
}

RecurringPayment? _recurringById(LocalDatabase store, int id) {
  for (final r in store.recurringPayments()) {
    if (r.id == id) return r;
  }
  return null;
}

class _RecurringTab extends StatefulWidget {
  final _Hub hub;
  const _RecurringTab({required this.hub});

  @override
  State<_RecurringTab> createState() => _RecurringTabState();
}

class _RecurringTabState extends State<_RecurringTab> {
  /// Searching only helps once the list no longer fits on a screen or two.
  static const _searchFrom = 10;
  final _search = TextEditingController();
  String _sort = 'next';

  /// 'all', 'regular' or 'debts'.
  String _show = 'all';

  LocalDatabase get store => widget.hub.store;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final all = store.recurringPayments();
    final next = <RecurringPayment, DateTime?>{
      for (final r in all) r: _nextDates(store, r, 1).firstOrNull,
    };
    final debts = store.debts();
    final both = all.isNotEmpty && debts.isNotEmpty;
    final show = both ? _show : 'all';
    final searchable = show != 'debts' && all.length >= _searchFrom;
    final wanted = searchable ? _search.text.trim().toLowerCase() : '';
    final rows = all
        .where((r) => r.name.toLowerCase().contains(wanted))
        .toList();
    rows.sort((a, b) {
      if (_sort == 'name') {
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      if (_sort == 'amount') {
        return b.amountCents.abs().compareTo(a.amountCents.abs());
      }
      final ad = next[a], bd = next[b];
      if (ad == null || bd == null) {
        return ad == bd
            ? a.name.compareTo(b.name)
            : ad == null
            ? 1
            : -1;
      }
      return ad.compareTo(bd);
    });
    return _TabPage(
      title: 'Payments',
      children: [
        _ButtonRow([
          _NewButton(
            'Add payment',
            color: palette.action,
            onPressed: () => _openPage<void>(
              context,
              'recurring/add',
              _RecurringForm(hub: widget.hub),
            ),
          ),
          _NewButton(
            'Add debt',
            color: _debtColour,
            onPressed: () => _openPage<void>(
              context,
              'debts/add',
              _DebtForm(hub: widget.hub),
            ),
          ),
        ]),
        if (all.isEmpty && debts.isEmpty)
          const _BlocksCard(
            child: _Note(
              'Add payment is for wages, rent and bills that repeat. Add debt '
              'is for loans and cards you are paying off.',
            ),
          )
        else
          _BlocksRecurringSummary(store: store),
        if (both)
          _Segments<String>(
            options: const {
              'all': 'All',
              'regular': 'Regular',
              'debts': 'Debts',
            },
            selected: show,
            onChanged: (v) => setState(() => _show = v),
          ),
        if (searchable)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Sort',
                icon: Icon(Icons.swap_vert_rounded, color: palette.ink),
                onPressed: () async {
                  final picked = await _choose<String>(
                    context,
                    title: 'Sort by',
                    options: const {
                      'next': 'Next date',
                      'name': 'Name',
                      'amount': 'Biggest first',
                    },
                    selected: _sort,
                  );
                  if (picked != null) setState(() => _sort = picked.value);
                },
              ),
            ],
          ),
        if (show != 'debts' && all.isNotEmpty)
          const _Heading('Regular payments'),
        if (show != 'debts' && rows.isNotEmpty)
          _RowsCard([
            for (final r in rows)
              _BlocksPaymentRow(
                leading: _CategoryChip(
                  category: r.category,
                  icon: _paymentIcon(
                    r.iconKey,
                    category: r.category,
                    name: r.name,
                  ),
                ),
                title: r.name,
                detail: !r.active
                    ? 'Paused'
                    : next[r] == null
                    ? 'Finished'
                    : 'Next: ${_onDay(next[r]!)}',
                amount: _shortMoney(
                  r.amountOn(day(DateTime.now())),
                  signed: true,
                ),
                positive: r.amountCents > 0,
                struck: !r.active,
                onTap: () => _openRecurring(context, widget.hub, r.id),
              ),
          ])
        else if (show != 'debts' && all.isNotEmpty)
          const _Note('No payments match that search.'),
        if (show != 'regular' && debts.isNotEmpty)
          ..._debtSection(context, widget.hub),
      ],
    );
  }
}

void _openRecurring(BuildContext context, _Hub hub, int? id) {
  if (id == null || _recurringById(hub.store, id) == null) {
    _say(
      context,
      'This is kept as history. The recurring payment has been deleted.',
    );
    return;
  }
  _openPage<void>(
    context,
    'recurring/payment',
    _RecurringPage(hub: hub, id: id),
  );
}

/// Everything about one recurring payment, with its actions.
class _RecurringPage extends StatelessWidget {
  final _Hub hub;
  final int id;
  const _RecurringPage({required this.hub, required this.id});

  /// Explains a date that moved because of a weekend or bank holiday.
  String _moved(RecurringPayment r, DateTime actual, Set<DateTime> holidays) {
    if (r.workingDayRule != 'next_working_day' &&
        r.workingDayRule != 'previous_working_day') {
      return '';
    }
    final from = addCalendarDays(actual, -12), to = addCalendarDays(actual, 12);
    for (final e in recurringOccurrences(
      r.copyWith(workingDayRule: 'exact', clearFrozenThrough: true),
      from,
      to,
      holidays,
    )) {
      if (sameDay(e.date, actual)) continue;
      if (!sameDay(
        applyWorkingDayRule(e.date, r.workingDayRule, holidays),
        actual,
      )) {
        continue;
      }
      final why = e.date.weekday > DateTime.friday ? 'weekend' : 'bank holiday';
      return 'Moved from ${_shortWeekdays[e.date.weekday - 1]} '
          '${e.date.day}, $why';
    }
    return '';
  }

  void _toggle(BuildContext context, RecurringPayment r) {
    final history = _frozenHistory(hub.store, r);
    hub.store.updateRecurringWithFrozenHistory(
      r,
      r.copyWith(active: !r.active, frozenThrough: history.through),
      history.occurrences,
      history.through,
    );
    hub.changed();
  }

  void _delete(BuildContext context, RecurringPayment r) {
    final history = _frozenHistory(hub.store, r);
    hub.store.deleteRecurringWithFrozenHistory(
      r,
      history.occurrences,
      history.through,
    );
    _say(
      context,
      '${r.name} deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          hub.store.restoreRecurring(
            r.copyWith(frozenThrough: history.through),
          );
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
      final r = _recurringById(hub.store, id);
      if (r == null) return const _Page(title: 'Payment', children: []);
      final palette = _BlocksPalette.of(context);
      final color = palette.category(r.category);
      final ink = moneyReadableForeground(color);
      final account = _accountLabel(hub.store, r.accountId);
      final dates = _nextDates(hub.store, r, 3);
      final holidays = dates.isEmpty
          ? const <DateTime>{}
          : _holidays(hub.store, dates.first, dates.last);
      final small = TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: ink,
      );
      return _Page(
        title: r.name,
        bottom: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BigButton(
              'Edit',
              () => _openPage<void>(
                context,
                'recurring/edit',
                _RecurringForm(hub: hub, existing: r),
              ),
            ),
            const SizedBox(height: 8),
            _ButtonRow([
              _SoftButton(
                r.active ? 'Pause' : 'Resume',
                () => _toggle(context, r),
              ),
              _SoftButton(
                'Copy',
                () => _openPage<void>(
                  context,
                  'recurring/copy',
                  _RecurringForm(hub: hub, copyOf: r),
                ),
              ),
              _SoftButton('Delete', () => _delete(context, r), danger: true),
            ]),
          ],
        ),
        children: [
          _BlocksCard(
            color: color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_repeatText(r), style: small),
                _FitText(
                  _shortMoney(r.amountOn(day(DateTime.now())).abs()),
                  _blocksDisplay(48, ink),
                ),
                Text(
                  account == null
                      ? r.category
                      : '${r.category}, ${r.direction == 'in' ? 'into' : 'from'} $account',
                  style: small,
                ),
              ],
            ),
          ),
          _Heading(r.active ? 'Next dates' : 'Paused'),
          if (!r.active)
            const _Note('It is not on your calendar until you resume it.')
          else if (dates.isEmpty)
            const _Note('There are no more payments.')
          else
            _RowsCard([
              for (final d in dates)
                _ValueRow(
                  _dayName(d),
                  _shortMoney(_amountOn(r, d).abs()),
                  detail: _moved(r, d, holidays),
                ),
            ]),
          if (_oneTimeChanges(r) case final changes
              when changes.isNotEmpty) ...[
            const _Heading('Changed for one payment'),
            _RowsCard([
              for (final c in changes)
                _LinkRow(
                  _dayName(c.key),
                  detail: c.value == 0
                      ? 'Skipped'
                      : '${_shortMoney(c.value.abs())} instead of '
                            '${_shortMoney(r.amountOn(c.key).abs())}',
                  trailing: TextButton(
                    onPressed: () {
                      hub.store.setPaymentAmount(id, c.key, null);
                      hub.changed();
                    },
                    child: const Text('Put back'),
                  ),
                ),
            ]),
          ],
          if (r.active && dates.isNotEmpty)
            _RowsCard([
              _LinkRow(
                'Price change',
                detail: switch (_nextPrice(r)) {
                  final MapEntry<DateTime, int> p =>
                    '${_shortMoney(p.value)} from ${_onDay(p.key)}',
                  null => 'Set a new amount from a date',
                },
                onTap: () => _openPage<void>(
                  context,
                  'recurring/price',
                  _PriceChangeForm(hub: hub, payment: r),
                ),
              ),
            ]),
          if (r.endDate != null) _Note('Last date: ${_onDay(r.endDate!)}.'),
        ],
      );
    },
  );
}

/// A plain line with a value on the right.
class _ValueRow extends StatelessWidget {
  final String label;
  final String value;
  final String detail;
  const _ValueRow(this.label, this.value, {this.detail = ''});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final style = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: palette.ink,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: style),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: TextStyle(fontSize: 14, color: palette.soft),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _RowLabel(Text(value, textAlign: TextAlign.end, style: style)),
          ],
        ),
      ),
    );
  }
}

/// One of the two buttons that start something new, in its own colour.
class _NewButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onPressed;
  const _NewButton(this.label, {required this.color, required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(54),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.add_rounded),
    label: Text(
      label,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

/// Sets a new price from a date, such as a rent rise.
class _PriceChangeForm extends StatefulWidget {
  final _Hub hub;
  final RecurringPayment payment;
  const _PriceChangeForm({required this.hub, required this.payment});

  @override
  State<_PriceChangeForm> createState() => _PriceChangeFormState();
}

class _PriceChangeFormState extends State<_PriceChangeForm> {
  late final MapEntry<DateTime, int>? _old = _nextPrice(widget.payment);
  late final String _original = _old == null
      ? ''
      : formatFinancialAmount(_old.value);
  late final _amount = TextEditingController(text: _original);
  final _focus = FocusNode();
  late DateTime? _from = _old?.key;
  String? _amountError, _dateError;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _write(DateTime? from, int? cents) {
    final store = widget.hub.store;
    final id = widget.payment.id!;
    if (_old != null) store.setPriceChange(id, _old.key, null);
    if (from != null) store.setPriceChange(id, from, cents);
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  void _save() {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    setState(() {
      _amountError = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount');
      _dateError = _from == null ? 'Choose when it starts.' : null;
    });
    if (_amountError != null) return _focus.requestFocus();
    if (_dateError != null) return;
    _write(_from, amount.minorUnits);
  }

  Future<void> _pickFrom() async {
    final first = addCalendarDays(day(DateTime.now()), 1);
    final current = _from ?? first;
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(2100),
      initialDate: current.isBefore(first) ? first : current,
    );
    if (picked != null && mounted) {
      setState(() {
        _from = picked;
        _dateError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Price change',
    unsaved: _amount.text != _original || _from != _old?.key,
    bottom: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BigButton('Save change', _save),
        if (_old != null) ...[
          const SizedBox(height: 8),
          _SoftButton('Remove', () => _write(null, null), danger: true),
        ],
      ],
    ),
    children: [
      _AmountCard(
        'New amount',
        _amount,
        focus: _focus,
        error: _amountError,
        note:
            'It is ${_shortMoney(widget.payment.amountOn(day(DateTime.now())).abs())} now.',
      ),
      _RowsCard([
        _ChoiceRow(
          'Starts on',
          _from == null ? 'Choose' : _dayName(_from!),
          _pickFrom,
          error: _dateError,
        ),
      ]),
    ],
  );
}
