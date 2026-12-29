part of '../../main.dart';

/// The only place account balances are entered.
class _BalancesPage extends StatefulWidget {
  final _Hub hub;
  final DateTime? date;
  const _BalancesPage({required this.hub, this.date});

  @override
  State<_BalancesPage> createState() => _BalancesPageState();
}

class _BalancesPageState extends State<_BalancesPage> {
  late DateTime _date;
  final Map<int, TextEditingController> _values = {};
  final Map<int, FocusNode> _focus = {};
  final Map<int, String> _errors = {};

  /// Whether any box shows a balance we worked out rather than a saved one.
  bool _filledIn = false;
  String _original = '';

  /// What each account should hold today, going by what has been entered.
  Map<int, int> _expected = const {};

  LocalDatabase get store => widget.hub.store;
  List<FinanceAccount> get _accounts => [
    for (final a in store.balanceAccounts())
      if (a.id != null && !a.isLiability) a,
    for (final a in store.balanceAccounts())
      if (a.id != null && a.isLiability) a,
  ];
  String get _signature =>
      [for (final a in _accounts) _controller(a).text].join('|');

  @override
  void initState() {
    super.initState();
    _load(widget.date ?? DateTime.now());
  }

  @override
  void dispose() {
    for (final c in _values.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(FinanceAccount a) =>
      _values.putIfAbsent(a.id!, () {
        final c = TextEditingController();
        c.addListener(() {
          if (mounted) setState(() {});
        });
        return c;
      });

  void _load(DateTime date) {
    _date = day(date);
    _errors.clear();
    _filledIn = false;
    final isToday = sameDay(_date, DateTime.now());
    final saved = {
      for (final e in store.accountEntriesForDate(_date))
        if (e.accountId != null) e.accountId!: e,
    };
    final expected = <int, int>{
      if (isToday)
        for (final o in _accountOutlooks(store))
          if (o.balanceTodayCents != null) o.account.id!: o.balanceTodayCents!,
    };
    _expected = expected;
    for (final a in _accounts) {
      final entry = saved[a.id];
      final debt = isToday ? _debtById(store, a.linkedDebtId) : null;
      int? cents;
      if (entry != null) {
        cents = a.isLiability ? entry.amountCents.abs() : entry.amountCents;
      } else if (expected[a.id] != null) {
        cents = expected[a.id];
        _filledIn = true;
      } else if (a.isLiability && debt != null) {
        cents = debtOutstandingAt(debt, _date);
        _filledIn = true;
      }
      _controller(a).text = cents == null ? '' : formatFinancialAmount(cents);
    }
    _original = _signature;
  }

  FinancialAmountParseResult _parse(FinanceAccount a) => parseFinancialAmount(
    _controller(a).text,
    // A bank account can be overdrawn, but an amount owed is always positive.
    allowNegative: !a.isLiability,
  );

  /// How far the figure typed in is from what was expected.
  int? _difference(FinanceAccount a) {
    final expected = _expected[a.id];
    final entered = _parse(a);
    return a.isLiability || expected == null || !entered.isValid
        ? null
        : entered.minorUnits! - expected;
  }

  /// Removed accounts that a saved check still counts.
  List<String> get _removed {
    final current = {for (final a in store.balanceAccounts()) a.id};
    return [
      for (final e in store.accountEntriesForDate(_date))
        if (!current.contains(e.accountId)) e.accountName,
    ];
  }

  Future<void> _pickDate() async {
    final today = day(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDate: _date.isAfter(today) ? today : _date,
    );
    if (picked != null && mounted) setState(() => _load(picked));
  }

  Future<void> _save() async {
    if (!canRecordActualBalanceCheck(_date, today: DateTime.now())) {
      _say(context, 'Balances cannot be dated in the future.');
      return;
    }
    setState(() {
      _errors.clear();
      for (final a in _accounts) {
        final result = _parse(a);
        if (!result.isValid) {
          _errors[a.id!] = financialInputErrorText(
            result.error,
            fieldName: a.isLiability ? 'What you owe' : 'Balance',
          );
        }
      }
    });
    if (_errors.isNotEmpty) {
      _focus[_errors.keys.first]?.requestFocus();
      return;
    }
    final removed = _removed;
    // Updating today's figures is normal. Rewriting an older day is not.
    if (store.hasAnchorOn(_date) &&
        (!sameDay(_date, DateTime.now()) || removed.isNotEmpty) &&
        !await _confirm(
          context,
          title: 'Replace these balances?',
          message:
              'You already saved balances for ${_onDay(_date)}.'
              '${removed.isEmpty ? '' : '\n\nNo longer counted, because you removed them: ${removed.join(', ')}.'}',
          action: 'Replace',
        )) {
      return;
    }
    if (!mounted) return;
    store.saveBalanceCheck(_date, [
      for (final a in _accounts)
        BalanceAccountEntry(
          accountId: a.id,
          date: _date,
          accountType: a.accountType,
          accountName: a.name,
          accountKind: a.accountKind,
          amountCents: a.isLiability
              ? -_parse(a).minorUnits!
              : _parse(a).minorUnits!,
        ),
    ]);
    final differences = [
      for (final a in _accounts)
        if (_difference(a) case final int cents when cents.abs() >= 100)
          (account: a, cents: cents),
    ];
    if (differences.isEmpty) {
      _say(context, 'Balances saved');
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        moneyPageRoute<void>(
          settings: const RouteSettings(name: 'accounts/differences'),
          builder: (_) =>
              _DifferencesPage(hub: widget.hub, differences: differences),
        ),
      );
    }
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accounts;
    if (accounts.isEmpty) {
      return _Page(
        title: 'Update balances',
        bottom: _BigButton(
          'Add an account',
          () => Navigator.of(context).pushReplacement(
            moneyPageRoute<void>(
              settings: const RouteSettings(name: 'accounts/add'),
              builder: (_) => _AccountForm(hub: widget.hub),
            ),
          ),
        ),
        children: const [
          _BlocksCard(
            child: _Note(
              'Add your bank account first. Then you can enter what is in it.',
            ),
          ),
        ],
      );
    }
    final anchor = _anchorOn(store, _date);
    final total = anchor != null && store.accountEntriesForDate(_date).isEmpty
        ? anchor.totalCents
        : null;
    return _Page(
      title: 'Update balances',
      unsaved: _signature != _original,
      bottom: _BigButton('Save balances', _save),
      children: [
        Text(
          total != null
              ? 'This day has one saved total of ${_money(total)}. Enter each '
                    'account to replace it.'
              : _filledIn
              ? 'We’ve filled in what we expect. Only change what’s different.'
              : 'Enter what your bank shows for each account.',
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            color: _BlocksPalette.of(context).ink,
          ),
        ),
        _RowsCard([for (final a in accounts) _row(a)]),
        _RowsCard([_ChoiceRow('Date', _dayName(_date), () => _pickDate())]),
      ],
    );
  }

  Widget _row(FinanceAccount a) {
    final palette = _BlocksPalette.of(context);
    final large = _largeText(context);
    final error = _errors[a.id];
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          a.label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
        Text(
          a.isLiability ? 'You owe' : 'You have',
          style: TextStyle(fontSize: 14, color: palette.soft),
        ),
      ],
    );
    final box = Semantics(
      label: '${a.label}, ${a.isLiability ? 'you owe' : 'you have'}',
      child: TextField(
        key: ValueKey('balance-${a.id}'),
        controller: _controller(a),
        focusNode: _focus.putIfAbsent(a.id!, FocusNode.new),
        textAlign: TextAlign.end,
        keyboardType: TextInputType.numberWithOptions(
          decimal: true,
          signed: !a.isLiability,
        ),
        style: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        decoration: InputDecoration(
          prefixText: _currencySymbol,
          hintText: '0.00',
          filled: false,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 14,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: palette.edge, width: 2),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large) ...[
            name,
            const SizedBox(height: 8),
            box,
          ] else
            Row(
              children: [
                Expanded(child: name),
                const SizedBox(width: 12),
                SizedBox(width: 152, child: box),
              ],
            ),
          if (error != null) ...[const SizedBox(height: 8), _ErrorLine(error)],
          if (_difference(a) case final int cents
              when error == null && cents != 0) ...[
            const SizedBox(height: 8),
            Text(
              _differenceText(cents),
              textAlign: large ? TextAlign.start : TextAlign.end,
              style: TextStyle(fontSize: 14, color: palette.soft),
            ),
          ],
        ],
      ),
    );
  }
}
