part of '../../main.dart';

List<SavingsGoal> _goals(LocalDatabase store) =>
    [for (final e in store.goals().entries) ?SavingsGoal.decode(e.key, e.value)]
      ..sort((a, b) {
        final x = a.by, y = b.by;
        if (x == null || y == null) {
          return x == y
              ? a.name.compareTo(b.name)
              : x == null
              ? 1
              : -1;
        }
        return x.compareTo(y);
      });

/// What is saved so far, or null when the account's balance is not known.
int? _goalSaved(LocalDatabase store, SavingsGoal g) {
  final account = g.accountId;
  if (account == null) return g.savedCents;
  for (final o in _accountOutlooks(store)) {
    if (o.account.id == account) {
      final cents = o.balanceTodayCents;
      return cents == null ? null : math.max(0, cents);
    }
  }
  return g.savedCents;
}

/// What the user is saving up for.
class _GoalsPage extends StatelessWidget {
  final _Hub hub;
  const _GoalsPage({required this.hub});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final palette = _BlocksPalette.of(context);
      final store = hub.store;
      final goals = _goals(store);
      void open([SavingsGoal? goal]) => _openPage<void>(
        context,
        'goals/goal',
        _GoalForm(hub: hub, existing: goal),
      );
      return _Page(
        title: 'Savings goals',
        action: 'Add',
        onAction: open,
        children: [
          if (goals.isEmpty)
            const _BlocksCard(
              child: _Note(
                'Saving for a holiday or a new car? Add it to see how much to '
                'put away each month.',
              ),
            ),
          for (final g in goals) _card(palette, store, g, () => open(g)),
          if (goals.isNotEmpty)
            const _Note(
              'Goals do not change safe to spend. To set the money aside, move '
              'it to a savings account.',
            ),
        ],
      );
    },
  );

  Widget _card(
    _BlocksPalette palette,
    LocalDatabase store,
    SavingsGoal g,
    VoidCallback onTap,
  ) {
    final today = day(DateTime.now());
    final saved = _goalSaved(store, g);
    final done = saved != null && saved >= g.targetCents;
    final monthly = saved == null ? null : g.monthlyCents(saved, today);
    final by = g.by;
    return _BlocksCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            g.name,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: palette.ink,
            ),
          ),
          _FitText(_shortMoney(saved), _blocksDisplay(34, palette.ink)),
          Text(
            'saved of ${_shortMoney(g.targetCents)}',
            style: TextStyle(fontSize: 14, color: palette.soft),
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: ((saved ?? 0) / g.targetCents).clamp(0, 1).toDouble(),
                minHeight: 12,
                color: palette.good,
                backgroundColor: palette.track,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            saved == null
                ? 'Update your balances to see how you are doing.'
                : done
                ? 'You’ve done it.'
                : by == null
                ? '${_shortMoney(g.targetCents - saved)} to go.'
                : monthly == null
                ? 'The date has passed, with '
                      '${_shortMoney(g.targetCents - saved)} to go.'
                : 'Save ${_shortMoney(monthly)} a month to get there by '
                      '${_onDay(by)}.',
            style: TextStyle(fontSize: 15, color: palette.ink),
          ),
        ],
      ),
    );
  }
}

class _GoalForm extends StatefulWidget {
  final _Hub hub;
  final SavingsGoal? existing;
  const _GoalForm({required this.hub, this.existing});

  @override
  State<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<_GoalForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _target = TextEditingController(
    text: widget.existing == null
        ? ''
        : formatFinancialAmount(widget.existing!.targetCents),
  );
  late final _saved = TextEditingController(
    text: formatFinancialAmount(widget.existing?.savedCents ?? 0),
  );
  final _nameFocus = FocusNode(),
      _targetFocus = FocusNode(),
      _savedFocus = FocusNode();
  String? _nameError, _targetError, _savedError;
  late DateTime? _by = widget.existing?.by;
  late int? _account = widget.existing?.accountId;
  late final String _original = _signature;

  LocalDatabase get store => widget.hub.store;
  String get _signature =>
      [_name.text, _target.text, _saved.text, _by, _account].join('|');

  /// An account can only be behind one goal, or its money would count twice.
  Map<int?, String> get _accounts {
    final used = {
      for (final g in _goals(store))
        if (g.id != widget.existing?.id) g.accountId,
    };
    return {
      null: 'I’ll type it in',
      for (final a in spendingAccounts(store.balanceAccounts()))
        if (!used.contains(a.id)) a.id: a.label,
    };
  }

  @override
  void initState() {
    super.initState();
    if (!_accounts.containsKey(_account)) _account = null;
    _original;
    for (final c in [_name, _target, _saved]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _target, _saved]) {
      c.dispose();
    }
    for (final f in [_nameFocus, _targetFocus, _savedFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  void _save() {
    final target = parseFinancialAmount(_target.text, allowZero: false);
    final saved = parseFinancialAmount(_saved.text);
    setState(() {
      _targetError = target.isValid
          ? null
          : financialInputErrorText(target.error, fieldName: 'Amount');
      _nameError = _name.text.trim().isEmpty ? 'Enter a name.' : null;
      _savedError = _account != null || saved.isValid
          ? null
          : financialInputErrorText(saved.error, fieldName: 'Saved so far');
    });
    if (_targetError != null) return _targetFocus.requestFocus();
    if (_nameError != null) return _nameFocus.requestFocus();
    if (_savedError != null) return _savedFocus.requestFocus();
    final ids = store.goals().keys;
    final id =
        widget.existing?.id ?? (ids.isEmpty ? 1 : ids.reduce(math.max) + 1);
    final goal = SavingsGoal(
      name: _name.text.trim(),
      targetCents: target.minorUnits!,
      by: _by,
      accountId: _account,
      savedCents: saved.isValid ? saved.minorUnits! : 0,
    );
    store.setGoal(id, goal.encode());
    _say(context, '${goal.name} saved');
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  void _delete() {
    final goal = widget.existing!;
    final hub = widget.hub;
    hub.store.setGoal(goal.id!, null);
    _say(
      context,
      '${goal.name} deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          hub.store.setGoal(goal.id!, goal.encode());
          hub.changed();
        },
      ),
    );
    Navigator.of(context).pop();
    hub.changed();
  }

  Future<void> _pickBy() async {
    if (_by != null) {
      final keep = await _choose<bool>(
        context,
        title: 'Save it by',
        options: const {true: 'Choose another date', false: 'No date'},
        selected: true,
      );
      if (keep == null || !mounted) return;
      if (!keep.value) return setState(() => _by = null);
    }
    final first = addCalendarDays(day(DateTime.now()), 1);
    final current = _by;
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(2100),
      initialDate: current == null || current.isBefore(first) ? first : current,
    );
    if (picked != null && mounted) setState(() => _by = picked);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accounts;
    return _Page(
      title: widget.existing == null ? 'New goal' : 'Edit goal',
      unsaved: _signature != _original,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BigButton('Save goal', _save),
          if (widget.existing != null) ...[
            const SizedBox(height: 8),
            _SoftButton('Delete', _delete, danger: true),
          ],
        ],
      ),
      children: [
        _AmountCard(
          'How much do you need?',
          _target,
          focus: _targetFocus,
          error: _targetError,
        ),
        _RowsCard([
          _TypeRow(
            'Name',
            _name,
            focus: _nameFocus,
            hint: 'Holiday, new car…',
            error: _nameError,
          ),
          _ChoiceRow(
            'Save it by',
            _by == null ? 'No date' : _dayName(_by!),
            _pickBy,
          ),
          if (accounts.length > 1)
            _ChoiceRow('Where it’s saved', accounts[_account]!, () async {
              final picked = await _choose<int?>(
                context,
                title: 'Where it’s saved',
                options: accounts,
                selected: _account,
              );
              if (picked != null && mounted) {
                setState(() => _account = picked.value);
              }
            }),
          if (_account == null)
            _TypeRow(
              'Saved so far',
              _saved,
              focus: _savedFocus,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              error: _savedError,
            ),
        ]),
        if (_account != null)
          const _Note('Everything in that account counts towards this goal.'),
      ],
    );
  }
}
