part of '../../main.dart';

List<MoneyPlan> _plans(LocalDatabase store) =>
    [for (final e in store.plans().entries) ?MoneyPlan.decode(e.key, e.value)]
      ..sort((a, b) {
        final byDate = a.start.compareTo(b.start);
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });

int _newPlanId(LocalDatabase store) =>
    store.plans().keys.fold(0, (a, b) => math.max(a, b)) + 1;

/// What is left of the money that comes in, in words.
String _planLeft(int cents) => cents < 0
    ? '${_shortMoney(-cents)} short each month'
    : '${_shortMoney(cents)} left each month';

/// Pence make an average look more exact than it is.
int _wholePounds(int cents) => (cents / 100).round() * 100;

/// Futures to try out, such as having a house.
class _PlansPage extends StatelessWidget {
  final _Hub hub;
  const _PlansPage({required this.hub});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final store = hub.store;
      final plans = _plans(store);
      final today = day(DateTime.now());
      final inputs = _allInputs(store);
      int left(MoneyPlan p) => _wholePounds(
        averageMonth(
          applyPlan(inputs, p, today),
          planAverageFrom(p, today),
          today,
        ).leftCents,
      );
      return _Page(
        title: 'Plans',
        action: 'Add',
        onAction: () =>
            _openPage<void>(context, 'plans/new', _PlanForm(hub: hub)),
        children: [
          if (plans.isEmpty)
            const _BlocksCard(
              child: _Note(
                'Getting a house, a baby or a new job? Make a plan for it. '
                'Choose the payments you will still have, add the new ones, '
                'and see what you would have left.',
              ),
            ),
          if (plans.isNotEmpty)
            _RowsCard([
              for (final p in plans)
                _LinkRow(
                  p.name,
                  detail: 'From ${_onDay(p.start)}\n${_planLeft(left(p))}',
                  onTap: () => _openPage<void>(
                    context,
                    'plans/plan',
                    _PlanPage(hub: hub, id: p.id!),
                  ),
                ),
            ]),
          const _Note(_planPromise),
        ],
      );
    },
  );
}

const _planPromise =
    'Plans are only for trying things out. They never change your payments, '
    'balances or reminders.';

/// Names a plan and says when it starts.
class _PlanForm extends StatefulWidget {
  final _Hub hub;
  final MoneyPlan? existing;
  const _PlanForm({required this.hub, this.existing});

  @override
  State<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<_PlanForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  final _nameFocus = FocusNode();
  late DateTime? _start = widget.existing?.start;

  /// A new plan starts from nothing unless the user's own balance is chosen.
  late bool _own = widget.existing != null && widget.existing!.opening == null;
  late final _opening = TextEditingController(
    text: formatFinancialAmount(widget.existing?.opening?.cents ?? 0),
  );
  final _openingFocus = FocusNode();
  late int _before = widget.existing?.opening?.daysBefore ?? 0;
  String? _nameError, _startError, _openingError;
  late final String _original = _signature;

  String get _signature =>
      [_name.text, _start, _own, _opening.text, _before].join('|');

  DateTime? get _countsFrom =>
      _start == null ? null : addCalendarDays(_start!, -_before);

  @override
  void initState() {
    super.initState();
    _original;
    for (final c in [_name, _opening]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _opening.dispose();
    _openingFocus.dispose();
    super.dispose();
  }

  Future<void> _pickCountsFrom() async {
    final start = _start!;
    final picked = await _pickPlanDay(context, _countsFrom, until: start);
    if (picked == null || !mounted) return;
    setState(() => _before = calendarDaysBetween(picked, start));
  }

  void _save() {
    if (!_stillOpen(this)) return;
    final opening = parseFinancialAmount(_opening.text);
    final name = _name.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name.' : null;
      _startError = _start == null ? 'Choose when it starts.' : null;
      _openingError = _own || opening.isValid
          ? null
          : financialInputErrorText(opening.error, fieldName: 'Amount');
    });
    if (_nameError != null) return _nameFocus.requestFocus();
    if (_startError != null) return;
    if (_openingError != null) return _openingFocus.requestFocus();
    final store = widget.hub.store;
    final old = widget.existing;
    final id = old?.id ?? _newPlanId(store);
    final plan = MoneyPlan(
      name: name,
      start: _start!,
      opening: _own
          ? null
          : PlanOpening(cents: opening.minorUnits!, daysBefore: _before),
      changes: old?.changes ?? const {},
      added: old?.added ?? const [],
    );
    store.setPlan(id, plan.encode());
    if (old == null) {
      Navigator.of(context).pushReplacement<void, void>(
        moneyPageRoute<void>(
          settings: const RouteSettings(name: 'plans/plan'),
          builder: (_) => _PlanPage(hub: widget.hub, id: id),
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: widget.existing == null ? 'New plan' : 'Edit plan',
    unsaved: _signature != _original,
    bottom: _BigButton(
      widget.existing == null ? 'Make plan' : 'Save plan',
      _save,
    ),
    children: [
      _RowsCard([
        _TypeRow(
          'Name',
          _name,
          focus: _nameFocus,
          hint: 'When I have a house',
          error: _nameError,
        ),
        _ChoiceRow(
          'Starts',
          _start == null ? 'Choose' : _dayName(_start!),
          () async {
            final picked = await _pickPlanDay(context, _start);
            if (picked == null || !mounted) return;
            setState(() {
              _start = picked;
              _startError = null;
            });
          },
          error: _startError,
        ),
      ]),
      const _Heading('Balance to start from'),
      _Segments<bool>(
        options: const {false: 'A set amount', true: 'My real balance'},
        selected: _own,
        onChanged: (v) => setState(() => _own = v),
      ),
      if (_own)
        const _Note(
          'Carries on from the balance you have now, with everything that goes '
          'in and out before the plan starts.',
        )
      else ...[
        _RowsCard([
          _TypeRow(
            'Start with',
            _opening,
            focus: _openingFocus,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            error: _openingError,
          ),
          _ChoiceRow(
            'Count from',
            _countsFrom == null ? 'The day it starts' : _dayName(_countsFrom!),
            _start == null ? null : _pickCountsFrom,
          ),
        ]),
        _Note(
          _before == 0
              ? 'Count from a few days earlier if you get paid just before the '
                    'first bills.'
              : 'That is ${_daysBefore(_before)} the plan starts. Everything '
                    'in and out from then on counts.',
        ),
      ],
      const _Note(
        'A rough date is fine. You can move it later, and the payments that '
        'start or stop with the plan move too.',
      ),
    ],
  );
}

String _daysBefore(int n) => '$n ${n == 1 ? 'day' : 'days'} before';

Future<DateTime?> _pickPlanDay(
  BuildContext context,
  DateTime? current, {
  DateTime? until,
}) {
  final today = day(DateTime.now());
  final last = until ?? DateTime(today.year + 30, 12, 31);
  final initial = current == null || current.isBefore(today) ? today : current;
  return showDatePicker(
    context: context,
    firstDate: today,
    lastDate: last,
    initialDate: initial.isAfter(last) ? last : initial,
  );
}

/// Asks for the day the plan starts or another day. [none] is offered as well
/// when it is given, and comes back as a null value.
Future<_Picked<PlanDate?>?> _pickPlanDate(
  BuildContext context, {
  required String title,
  required MoneyPlan plan,
  required PlanDate? current,
  String? none,
}) async {
  final picked = await _choose<int>(
    context,
    title: title,
    options: {
      0: ?none,
      1: 'When the plan starts, ${_onDay(plan.start)}',
      2: 'Another date',
    },
    selected: current == null
        ? 0
        : current.isStart
        ? 1
        : 2,
  );
  if (picked == null || !context.mounted) return null;
  if (picked.value == 0) return const _Picked(null);
  if (picked.value == 1) return const _Picked(PlanDate.start());
  final date = await _pickPlanDay(
    context,
    current?.resolve(plan.start) ?? plan.start,
  );
  return date == null ? null : _Picked(PlanDate.on(day(date)));
}

String _planDateText(PlanDate date) =>
    date.isStart ? 'when the plan starts' : 'on ${_onDay(date.date!)}';

String _planDateValue(PlanDate date) =>
    date.isStart ? 'When the plan starts' : _dayName(date.date!);

/// One plan: what it would leave, and everything it is made of.
class _PlanPage extends StatefulWidget {
  final _Hub hub;
  final int id;
  const _PlanPage({required this.hub, required this.id});

  @override
  State<_PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<_PlanPage> {
  int _months = 12;
  String _tab = 'month';

  /// The month on screen. Null is the one the plan starts in.
  DateTime? _month;
  DateTime? _day;

  LocalDatabase get store => widget.hub.store;

  void _save(MoneyPlan plan) {
    store.setPlan(widget.id, plan.encode());
    widget.hub.changed();
  }

  /// Switches several payments at once. One that already has its own end date
  /// keeps it.
  void _keepAll(MoneyPlan plan, Iterable<String> keys, bool keep) {
    var next = plan;
    for (final key in keys) {
      final change = next.changes[key] ?? const PlanChange();
      if (!keep && change.stops != null) continue;
      next = next.withChange(
        key,
        change.withStop(keep ? null : const PlanDate.start()),
      );
    }
    _save(next);
  }

  void _keep(MoneyPlan plan, String key, bool keep) => _save(
    plan.withChange(
      key,
      (plan.changes[key] ?? const PlanChange()).withStop(
        keep ? null : const PlanDate.start(),
      ),
    ),
  );

  void _copy(MoneyPlan plan) {
    final id = _newPlanId(store);
    store.setPlan(id, plan.copyWith(name: '${plan.name} copy').encode());
    Navigator.of(context).pushReplacement<void, void>(
      moneyPageRoute<void>(
        settings: const RouteSettings(name: 'plans/plan'),
        builder: (_) => _PlanPage(hub: widget.hub, id: id),
      ),
    );
    widget.hub.changed();
  }

  void _delete(MoneyPlan plan) {
    final hub = widget.hub, id = widget.id;
    hub.store.setPlan(id, null);
    _say(
      context,
      '${plan.name} deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          hub.store.setPlan(id, plan.encode());
          hub.changed();
        },
      ),
    );
    Navigator.of(context).pop();
    hub.changed();
  }

  void _edit(MoneyPlan plan) => _openPage<void>(
    context,
    'plans/edit',
    _PlanForm(hub: widget.hub, existing: plan),
  );

  void _openPayment(MoneyPlan plan, {int? index, DateTime? date}) =>
      _openPage<void>(
        context,
        'plans/payment',
        _PlanPaymentForm(hub: widget.hub, plan: plan, index: index, date: date),
      );

  void _changeRecurring(MoneyPlan plan, RecurringPayment r) => _openPage<void>(
    context,
    'plans/change',
    _PlanChangeForm(
      hub: widget.hub,
      plan: plan,
      changeKey: planRecurringKey(r.id!),
      name: r.name,
      usualCents: r.amountOn(plan.start).abs(),
      moneyIn: r.amountCents > 0,
    ),
  );

  void _changeDebt(MoneyPlan plan, Debt d) => _openPage<void>(
    context,
    'plans/change',
    _PlanChangeForm(
      hub: widget.hub,
      plan: plan,
      changeKey: planDebtKey(d.id!),
      name: d.name,
      usualCents: d.defaultPaymentCents,
      debt: true,
    ),
  );

  /// Opens a payment from the calendar to change it inside the plan.
  void _openPlanned(MoneyPlan plan, MoneyEvent e) {
    final index = plannedPaymentIndex(e.sourceId);
    if (index != null) return _openPayment(plan, index: index);
    final recurring = _recurringById(store, e.sourceId ?? 0);
    if (e.kind == 'recurring' && recurring != null) {
      return _changeRecurring(plan, recurring);
    }
    final debt = _debtById(store, e.sourceId);
    if (e.kind == 'debt_repayment' && debt != null) {
      return _changeDebt(plan, debt);
    }
    setState(() => _tab = 'payments');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.hub,
    builder: (context, _) {
      final saved = store.plans()[widget.id];
      final plan = saved == null ? null : MoneyPlan.decode(widget.id, saved);
      if (plan == null) {
        return const _Page(
          title: 'Plan',
          children: [_Note('This plan has been deleted.')],
        );
      }
      return _page(plan);
    },
  );

  Widget _page(MoneyPlan plan) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final inputs = _allInputs(store);
    final planned = applyPlan(inputs, plan, today);

    final regular = [
      for (final r in inputs.recurring)
        if (r.active &&
            r.id != null &&
            (r.endDate == null || !r.endDate!.isBefore(today)))
          r,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final income = regular.where((r) => r.amountCents > 0).toList();
    final bills = regular.where((r) => r.amountCents < 0).toList();
    final debts = [
      for (final d in inputs.debts)
        if (d.active && d.id != null && debtOutstandingAt(d, today) > 0) d,
    ];
    final oneOffs = [
      for (final t in inputs.oneOffs)
        if (t.id != null && t.date.isAfter(today)) t,
    ]..sort((a, b) => a.date.compareTo(b.date));

    return _Page(
      title: plan.name,
      children: [
        _RowsCard([
          _ChoiceRow('Starts', _dayName(plan.start), () async {
            final picked = await _pickPlanDay(context, plan.start);
            if (picked == null || !mounted) return;
            _month = _day = null;
            _save(plan.copyWith(start: picked));
          }),
          _ChoiceRow('Balance', switch (plan.opening) {
            null => 'My real balance',
            final own =>
              '${_shortMoney(own.cents)} on ${_onDay(plan.countsFrom(today))}',
          }, () => _edit(plan)),
        ]),
        _Segments<String>(
          options: const {
            'month': 'Month',
            'payments': 'Payments',
            'overview': 'Overview',
          },
          selected: _tab,
          onChanged: (v) => setState(() => _tab = v),
        ),
        ...switch (_tab) {
          'month' => _monthTab(palette, plan, planned, today),
          'payments' => _paymentsTab(
            plan,
            planned,
            today,
            income: income,
            bills: bills,
            debts: debts,
            oneOffs: oneOffs,
          ),
          _ => _overviewTab(palette, plan, inputs, planned, today),
        },
      ],
    );
  }

  List<Widget> _overviewTab(
    _BlocksPalette palette,
    MoneyPlan plan,
    FinanceInputs inputs,
    FinanceInputs planned,
    DateTime today,
  ) {
    final from = planAverageFrom(plan, today);
    final month = averageMonth(planned, from, today);
    return [
      _answer(palette, plan, month, averageMonth(inputs, from, today), from),
      _BlocksPair([
        _BlocksFact(
          label: 'In',
          value: _shortMoney(_wholePounds(month.incomeCents)),
        ),
        _BlocksFact(
          label: 'Bills',
          value: _shortMoney(_wholePounds(month.billsCents)),
        ),
        _BlocksFact(
          label: 'Debts',
          value: _shortMoney(_wholePounds(month.debtsCents)),
        ),
      ]),
      for (final note in _averageNotes(plan, from)) _Note(note),
      const _Heading('Your balance over time'),
      ..._balance(palette, plan, planned, today),
      const _Note(_planPromise),
      _ButtonRow([
        _SoftButton('Edit', () => _edit(plan)),
        _SoftButton('Copy', () => _copy(plan)),
        _SoftButton('Delete', () => _delete(plan), danger: true),
      ]),
    ];
  }

  /// The month day by day, and what could be spent from the chosen day on.
  List<Widget> _monthTab(
    _BlocksPalette palette,
    MoneyPlan plan,
    FinanceInputs planned,
    DateTime today,
  ) {
    DateTime monthOf(DateTime d) => DateTime(d.year, d.month, 1);
    final counts = plan.countsFrom(today);
    final firstMonth = monthOf(counts);
    var month =
        _month ?? monthOf(plan.start.isBefore(counts) ? counts : plan.start);
    if (month.isBefore(firstMonth)) month = firstMonth;
    final view = planMonthView(
      planned,
      plan,
      month: month,
      today: today,
      thresholdCents: store.lowBalanceThresholdCents,
      holidays: _holidays(
        store,
        counts,
        addCalendarDays(lastDayOfMonth(month.year, month.month), 35),
      ),
    );
    final days = view.projection.days;
    final counted = days.where((d) => d.closingBalanceCents != null);
    if (counted.isEmpty) {
      return const [
        _Note(
          'Add your balance under Accounts to see this, or tap Balance above '
          'to start from a set amount.',
        ),
      ];
    }
    final wanted = _day;
    final chosen = wanted == null
        ? null
        : counted.where((d) => sameDay(d.date, wanted)).firstOrNull;
    final selected = chosen ?? counted.first;
    final spend = view.spendableFrom(selected.date);
    final short = spend != null && spend.cents < 0;
    final end = days.last;
    void move(DateTime to) => setState(() {
      _month = monthOf(to).isBefore(firstMonth) ? firstMonth : monthOf(to);
      _day = null;
    });
    return [
      _BlocksCalendar(
        projection: view.projection,
        selectedMonth: month,
        selected: selected,
        firstMonth: firstMonth,
        everyBalance: true,
        describe: (e) => e.kind == 'one_off' ? 'Just once' : e.category,
        onChooseMonth: () async {
          final picked = await _pickMonth(context, month);
          if (picked != null && mounted) move(picked);
        },
        onMoveMonth: (step) => move(DateTime(month.year, month.month + step)),
        onSelectDay: (d) => setState(() => _day = d.date),
        onOpenEvent: (e) => _openPlanned(plan, e),
        headline: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BlocksPair([
              _BlocksFact(
                label: short ? 'Short by' : 'You can spend',
                value: _shortMoney(spend?.cents.abs()),
                detail: 'From ${_shortDay(selected.date)}',
                color: short ? palette.warning : palette.good,
                size: 30,
              ),
              _BlocksFact(
                label: 'Left at the end',
                value: _shortMoney(end.closingBalanceCents),
                detail: 'On ${_shortDay(end.date)}',
                color: palette.hero,
                size: 30,
              ),
            ]),
            if (spend != null) ...[
              const SizedBox(height: 8),
              _Note(_spendText(spend, view.projection.thresholdCents)),
            ],
          ],
        ),
      ),
      _SoftButton(
        'Add a payment on ${selected.date.day} ${_monthOnly(selected.date)}',
        () => _openPayment(plan, date: selected.date),
      ),
      _BlocksPair([
        _BlocksFact(
          label: 'In this month',
          value: _shortMoney(view.moneyInCents),
        ),
        _BlocksFact(
          label: 'Out this month',
          value: _shortMoney(view.moneyOutCents),
        ),
      ]),
      const _Note(
        'Payments that fall on a weekend or bank holiday move to a working '
        'day, as they do in your real calendar. Anything you don’t spend is '
        'carried into the next month.',
      ),
    ];
  }

  String _spendText(PlanSpend spend, int keep) {
    final on = _onDay(spend.lowestDate);
    if (spend.cents < 0) {
      return 'The payments take you too low on $on, before you spend anything.';
    }
    final kept = keep > 0 ? ' and your ${_shortMoney(keep)} limit' : '';
    return 'That is after every payment up to $on$kept, when your balance is '
        'at its lowest.';
  }

  List<Widget> _paymentsTab(
    MoneyPlan plan,
    FinanceInputs planned,
    DateTime today, {
    required List<RecurringPayment> income,
    required List<RecurringPayment> bills,
    required List<Debt> debts,
    required List<OneOffTransaction> oneOffs,
  }) {
    final owed = {
      for (final d in planned.debts)
        if (plan.changes[planDebtKey(d.id ?? -1)]?.stops case final stop?)
          d.id!: debtOwedOn(d, stop.resolve(plan.start), today),
    };
    final stillOwed = debts.fold<int>(0, (sum, d) => sum + (owed[d.id] ?? 0));
    final anyDebtKept = debts.any((d) => !owed.containsKey(d.id));
    final debtKeys = [for (final d in debts) planDebtKey(d.id!)];
    final keys = [
      for (final r in [...income, ...bills]) planRecurringKey(r.id!),
      ...debtKeys,
      for (final t in oneOffs) planOneOffKey(t.id!),
    ];
    final anyKept = keys.any((k) => plan.changes[k]?.stops == null);
    return [
      const _Heading('New in this plan'),
      if (plan.added.isNotEmpty)
        _RowsCard([
          for (final (i, p) in plan.added.indexed)
            _BlocksPaymentRow(
              leading: _CategoryChip(
                category: p.category,
                icon: _paymentIcon(
                  p.iconKey,
                  category: p.category,
                  name: p.name,
                ),
              ),
              title: p.name,
              detail: _addedDetail(p),
              amount: _shortMoney(p.amountCents, signed: true),
              positive: p.amountCents > 0,
              onTap: () => _openPayment(plan, index: i),
            ),
        ]),
      _SoftButton('Add a payment to this plan', () => _openPayment(plan)),
      if (keys.isNotEmpty) ...[
        const _Heading('What you have now'),
        const _Note(
          'Switch off anything that stops when the plan starts. Tap one to '
          'change its amount or dates.',
        ),
        _SoftButton(
          anyKept ? 'Switch everything off' : 'Switch everything on',
          () => _keepAll(plan, keys, !anyKept),
        ),
      ],
      if (income.isNotEmpty) _existing('Money in', plan, income),
      if (bills.isNotEmpty) _existing('Bills', plan, bills),
      if (debts.isNotEmpty) ...[
        _group('Debts', [
          for (final d in debts)
            _PlanSwitchRow(
              name: d.name,
              detail: _debtDetail(
                plan,
                d,
                planned.debts.firstWhere((p) => p.id == d.id),
                owed[d.id],
                today,
              ),
              leading: const _CategoryChip(
                category: 'Debt',
                icon: Icons.credit_card_rounded,
              ),
              value: !owed.containsKey(d.id),
              onChanged: (v) => _keep(plan, planDebtKey(d.id!), v),
              onTap: () => _changeDebt(plan, d),
            ),
        ]),
        if (stillOwed > 0)
          _Note(
            '${_shortMoney(stillOwed)} would still be owed when the payments '
            'stop. If you will pay it off yourself, add it to this plan as a '
            'payment that goes just once.',
          ),
        if (debts.length > 1)
          _SoftButton(
            anyDebtKept ? 'Take out all debts' : 'Put all debts back',
            () => _keepAll(plan, debtKeys, !anyDebtKept),
          ),
      ],
      if (oneOffs.isNotEmpty)
        _group('Planned one-offs', [
          for (final t in oneOffs)
            _PlanSwitchRow(
              name: t.name,
              detail:
                  '${_shortMoney(t.amountCents, signed: true)}, '
                  '${_onDay(t.date)}',
              leading: _CategoryChip(
                category: t.category,
                icon: _paymentIcon(
                  t.iconKey,
                  category: t.category,
                  name: t.name,
                ),
              ),
              value: plan.changes[planOneOffKey(t.id!)]?.stops == null,
              onChanged: (v) => _keep(plan, planOneOffKey(t.id!), v),
            ),
        ]),
    ];
  }

  Widget _answer(
    _BlocksPalette palette,
    MoneyPlan plan,
    PlanMonth month,
    PlanMonth usual,
    DateTime from,
  ) {
    final left = _wholePounds(month.leftCents);
    final change = left - _wholePounds(usual.leftCents);
    final color = left < 0 ? palette.warning : palette.good;
    final ink = moneyReadableForeground(color);
    return _BlocksCard(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FitText(_planLeft(left), _blocksDisplay(28, ink)),
          const SizedBox(height: 4),
          Text(
            'An average month in the year from ${_onDay(from)}. '
            '${change == 0 ? 'The same as if nothing changed.' : 'That is ${_shortMoney(change.abs())} ${change > 0 ? 'more' : 'less'} than if nothing changed.'}',
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }

  /// What an average month does not show.
  List<String> _averageNotes(MoneyPlan plan, DateTime from) {
    final soon = addMonths(from, 1);
    final late = [
      for (final p in plan.added)
        if (p.frequency != planOnce &&
            !p.from.resolve(plan.start).isBefore(soon))
          '${p.name} starts later, ${_planDateText(p.from)}, so the average '
              'does not count it in full.',
    ];
    final budgets = store.budgets().values.fold<int>(0, (a, b) => a + b);
    return [
      ...late,
      if (budgets > 0)
        'Your budgets of ${_shortMoney(budgets)} a month still have to come '
            'out of what is left.'
      else
        'Food and other spending that you have not added as a payment still '
            'has to come out of what is left.',
    ];
  }

  String _addedDetail(PlanPayment p) {
    final until = p.until;
    if (p.frequency == planOnce) {
      return 'Just once, ${_planDateText(p.from)}';
    }
    final due = p.frequency == 'monthly' ? p.dueDay : null;
    return '${_frequencies[p.frequency]}'
        '${due == null
            ? ''
            : due == 31
            ? ' on the last day'
            : ' on the ${_ordinal(due)}'}'
        '${p.from.isStart ? (due == null ? ', from when the plan starts' : '') : ', from ${_onDay(p.from.date!)}'}'
        '${until == null ? '' : ' until ${_onDay(until)}'}';
  }

  Widget _group(String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _BlocksPalette.of(context).soft,
            ),
          ),
        ),
      ),
      _RowsCard(rows),
    ],
  );

  Widget _existing(
    String title,
    MoneyPlan plan,
    List<RecurringPayment> payments,
  ) => _group(title, [
    for (final r in payments)
      if (planRecurringKey(r.id!) case final key)
        _PlanSwitchRow(
          name: r.name,
          detail: _recurringDetail(r, plan),
          leading: _CategoryChip(
            category: r.category,
            icon: _paymentIcon(r.iconKey, category: r.category, name: r.name),
          ),
          value: plan.changes[key]?.stops == null,
          onChanged: (v) => _keep(plan, key, v),
          onTap: () => _changeRecurring(plan, r),
        ),
  ]);

  List<String> _changeParts(PlanChange? change) => [
    if (change?.cents case final int cents)
      '${_shortMoney(cents)} ${change!.centsFrom.isStart ? 'from when the plan starts' : 'from ${_onDay(change.centsFrom.date!)}'}',
    if (change?.starts case final starts?) 'Starts ${_planDateText(starts)}',
    if (change?.stops case final stops?) 'Stops ${_planDateText(stops)}',
  ];

  String _recurringDetail(RecurringPayment r, MoneyPlan plan) {
    final end = r.endDate;
    final change = plan.changes[planRecurringKey(r.id!)];
    return [
      '${_shortMoney(r.amountOn(day(DateTime.now())), signed: true)}, '
          '${_repeatText(r).replaceFirst('E', 'e')}',
      ..._changeParts(change),
      if (end != null && change?.stops == null) 'Ends ${_onDay(end)}',
    ].join('\n');
  }

  String _debtDetail(
    MoneyPlan plan,
    Debt debt,
    Debt planned,
    int? owed,
    DateTime today,
  ) {
    final payoff = projectDebt(planned, today).payoffDate;
    return [
      '${_shortMoney(-debt.defaultPaymentCents)}, '
          '${_debtFrequencies[debt.paymentFrequency]?.toLowerCase() ?? 'regularly'}',
      ..._changeParts(plan.changes[planDebtKey(debt.id!)]),
      if (owed != null)
        owed == 0
            ? 'Paid off by then'
            : '${_shortMoney(owed)} still owed by then'
      else if (payoff == null)
        'Not paid off'
      else
        'Paid off ${_monthYear(payoff)}',
    ].join('\n');
  }

  String _lowText(MoneyPlan plan, ForecastProjection f) {
    final lowest = _shortMoney(f.lowestBalanceCents);
    final on = _onDay(f.lowestBalanceDate!);
    final low = f.firstLowBalanceDate;
    if (low == null) return 'The lowest point is $lowest on $on.';
    if (plan.opening == null) {
      return 'It first drops below your ${_shortMoney(f.thresholdCents)} '
          'low-balance limit on ${_onDay(low)}.';
    }
    return 'It goes below ${_shortMoney(0)} on ${_onDay(low)}, and is lowest '
        'at $lowest on $on.';
  }

  List<Widget> _balance(
    _BlocksPalette palette,
    MoneyPlan plan,
    FinanceInputs planned,
    DateTime today,
  ) {
    final start = plan.start.isBefore(today) ? today : plan.start;
    final end = forecastEndForMonths(start, _months);
    final counts = plan.countsFrom(today);
    final holidays = _holidays(store, counts, end);
    final forecast = forecastPlan(
      planned,
      plan,
      end: end,
      today: today,
      thresholdCents: store.lowBalanceThresholdCents,
      holidays: holidays,
    );
    if (forecast.closingBalanceCents == null) {
      return const [
        _Note(
          'Add your balance under Accounts to see this, or tap Balance at the '
          'top to start from a set amount.',
        ),
      ];
    }
    final atStart =
        forecast.days[calendarDaysBetween(counts, start)].closingBalanceCents;
    return [
      _Segments<int>(
        options: const {6: '6 months', 12: '1 year', 24: '2 years'},
        selected: _months,
        onChanged: (v) => setState(() => _months = v),
      ),
      _BlocksCard(
        child: SizedBox(
          height: 180,
          width: double.infinity,
          child: _BlocksBalanceChart(
            forecast: forecast,
            mark: start.isAfter(counts) ? start : null,
          ),
        ),
      ),
      _BlocksPair([
        _BlocksFact(
          label: 'The day it starts',
          value: _shortMoney(atStart),
          detail: _shortDayWithYear(start),
        ),
        _BlocksFact(
          label: 'At the end',
          value: _shortMoney(forecast.closingBalanceCents),
          detail: _shortDayWithYear(end),
        ),
      ]),
      _Note(
        '${_lowText(plan, forecast)} '
        'This assumes you spend nothing except the payments listed here, so '
        'your real balance will be lower.',
      ),
    ];
  }
}

/// A payment that can be switched in or out, and opened to change it.
class _PlanSwitchRow extends StatelessWidget {
  final Widget leading;
  final String name;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onTap;
  const _PlanSwitchRow({
    required this.leading,
    required this.name,
    required this.detail,
    required this.value,
    required this.onChanged,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: onTap != null,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      if (!_largeText(context)) ...[
                        leading,
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                            Text(
                              detail,
                              style: TextStyle(
                                fontSize: 14,
                                color: palette.soft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        MergeSemantics(
          child: Semantics(
            label: 'Keep $name',
            child: Switch(value: value, onChanged: onChanged),
          ),
        ),
      ],
    );
  }
}

/// Changes one of the user's own payments, only inside a plan.
class _PlanChangeForm extends StatefulWidget {
  final _Hub hub;
  final MoneyPlan plan;
  final String changeKey;
  final String name;
  final int usualCents;
  final bool moneyIn;
  final bool debt;
  const _PlanChangeForm({
    required this.hub,
    required this.plan,
    required this.changeKey,
    required this.name,
    required this.usualCents,
    this.moneyIn = false,
    this.debt = false,
  });

  @override
  State<_PlanChangeForm> createState() => _PlanChangeFormState();
}

class _PlanChangeFormState extends State<_PlanChangeForm> {
  late final PlanChange _old =
      widget.plan.changes[widget.changeKey] ?? const PlanChange();
  late final _amount = TextEditingController(
    text: formatFinancialAmount(_old.cents ?? widget.usualCents),
  );
  final _amountFocus = FocusNode();
  late PlanDate _amountFrom = _old.centsFrom;
  late PlanDate? _starts = _old.starts, _stops = _old.stops;
  String? _amountError, _stopsError;
  late final String _original = _signature;

  String get _signature => [
    _amount.text,
    _amountFrom.encode(),
    _starts?.encode(),
    _stops?.encode(),
  ].join('|');

  bool get _newAmount {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    return amount.isValid && amount.minorUnits != widget.usualCents;
  }

  @override
  void initState() {
    super.initState();
    _original;
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  void _save() {
    if (!_stillOpen(this)) return;
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    final start = widget.plan.start;
    final starts = _starts, stops = _stops;
    setState(() {
      _amountError = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount');
      _stopsError =
          starts != null &&
              stops != null &&
              !stops.resolve(start).isAfter(starts.resolve(start))
          ? 'This is not after it starts.'
          : null;
    });
    if (_amountError != null) return _amountFocus.requestFocus();
    if (_stopsError != null) return;
    final store = widget.hub.store;
    store.setPlan(
      widget.plan.id!,
      widget.plan
          .withChange(
            widget.changeKey,
            PlanChange(
              starts: starts,
              stops: stops,
              cents: _newAmount ? amount.minorUnits : null,
              centsFrom: _newAmount ? _amountFrom : const PlanDate.start(),
            ),
          )
          .encode(),
    );
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  Future<void> _pick(
    String title,
    PlanDate? current,
    ValueChanged<PlanDate?> apply, {
    String? none,
  }) async {
    final picked = await _pickPlanDate(
      context,
      title: title,
      plan: widget.plan,
      current: current,
      none: none,
    );
    if (picked != null && mounted) {
      setState(() {
        apply(picked.value);
        _stopsError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: widget.name,
    unsaved: _signature != _original,
    bottom: _BigButton('Save in this plan', _save),
    children: [
      _AmountCard(
        widget.moneyIn ? 'How much comes in?' : 'How much is each payment?',
        _amount,
        focus: _amountFocus,
        error: _amountError,
        note: 'Usually ${_shortMoney(widget.usualCents)}',
      ),
      _RowsCard([
        if (_newAmount)
          _ChoiceRow(
            'New amount from',
            _planDateValue(_amountFrom),
            () => _pick(
              'New amount from',
              _amountFrom,
              (v) => _amountFrom = v ?? const PlanDate.start(),
            ),
          ),
        if (!widget.debt)
          _ChoiceRow(
            'Starts',
            _starts == null ? 'As it does now' : _planDateValue(_starts!),
            () => _pick(
              'Starts',
              _starts,
              (v) => _starts = v,
              none: 'As it does now',
            ),
          ),
        _ChoiceRow(
          'Stops',
          _stops == null
              ? (widget.debt ? 'When it is paid off' : 'As it does now')
              : _planDateValue(_stops!),
          () => _pick(
            'Stops',
            _stops,
            (v) => _stops = v,
            none: widget.debt ? 'When it is paid off' : 'As it does now',
          ),
          error: _stopsError,
        ),
      ]),
      _Note(
        'This only changes “${widget.plan.name}”. Your real '
        '${widget.debt ? 'debt' : 'payment'} stays as it is.',
      ),
    ],
  );
}

/// Adds or edits a payment that only exists in a plan.
class _PlanPaymentForm extends StatefulWidget {
  final _Hub hub;
  final MoneyPlan plan;
  final int? index;

  /// The day it was added from in the calendar.
  final DateTime? date;
  const _PlanPaymentForm({
    required this.hub,
    required this.plan,
    this.index,
    this.date,
  });

  @override
  State<_PlanPaymentForm> createState() => _PlanPaymentFormState();
}

class _PlanPaymentFormState extends State<_PlanPaymentForm> {
  late final PlanPayment? _existing = widget.index == null
      ? null
      : widget.plan.added[widget.index!];
  late final _name = TextEditingController(text: _existing?.name ?? '');
  late final _amount = TextEditingController(
    text: _existing == null
        ? ''
        : formatFinancialAmount(_existing.amountCents.abs()),
  );
  final _nameFocus = FocusNode(), _amountFocus = FocusNode();
  late String _direction = _existing?.direction ?? 'out';
  late String _category = _existing?.category ?? 'Other';
  late String _icon = _existing?.iconKey ?? iconForCategory('Other');
  late String _frequency = _existing?.frequency ?? 'monthly';
  late PlanDate _from = _existing?.from ?? _suggestedFrom;
  bool _fromPicked = false;
  late int _dueDay =
      _existing?.dueDay ??
      (_existing == null
              ? widget.date ?? widget.plan.start
              : widget.plan.firstDayOf(_existing))
          .day;
  late DateTime? _until = _existing?.until;
  late bool _picked = _existing != null;
  String? _nameError, _amountError, _untilError;
  late final String _original = _signature;

  static final _every = {
    for (final e in _frequencies.entries)
      if (e.key != 'custom') e.key: e.value,
    planOnce: 'Just once',
  };

  /// A monthly payment starts with the plan and keeps to its day, unless it
  /// was added further on. Others start on the day that was tapped.
  PlanDate get _suggestedFrom {
    final date = widget.date, plan = widget.plan;
    if (date == null || sameDay(date, plan.start)) {
      return const PlanDate.start();
    }
    return _frequency == 'monthly' && date.isBefore(addMonths(plan.start, 1))
        ? const PlanDate.start()
        : PlanDate.on(day(date));
  }

  String get _signature => [
    _name.text,
    _amount.text,
    _direction,
    _category,
    _frequency,
    _dueDay,
    _from.encode(),
    _until,
  ].join('|');

  @override
  void initState() {
    super.initState();
    _original;
    for (final c in [_name, _amount]) {
      c.addListener(() => setState(_guess));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  void _guess() {
    if (_picked) return;
    final guess = guessCategory(_name.text, moneyIn: _direction == 'in');
    _category = guess.$1;
    _icon = guess.$2;
  }

  void _setDirection(String value) => setState(() {
    _direction = value;
    if (!_picked) return _guess();
    if (value == 'in' && _category == 'Other') _setCategory('Income');
    if (value == 'out' && _category == 'Income') _setCategory('Other');
  });

  void _setCategory(String value) {
    _picked = true;
    _category = value;
    _icon = iconForCategory(value);
  }

  String get _fromLabel => switch (_frequency) {
    planOnce => 'Date',
    'monthly' => 'Starts',
    _ => 'First payment',
  };

  String _dueText(int d) => d == 31 ? 'Last day' : _ordinal(d);

  void _write(List<PlanPayment> added) {
    widget.hub.store.setPlan(
      widget.plan.id!,
      widget.plan.copyWith(added: added).encode(),
    );
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  void _save() {
    if (!_stillOpen(this)) return;
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    final until = _frequency == planOnce ? null : _until;
    setState(() {
      _amountError = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount');
      _nameError = _name.text.trim().isEmpty ? 'Enter a name.' : null;
      _untilError =
          until != null && until.isBefore(_from.resolve(widget.plan.start))
          ? 'This is before the first payment.'
          : null;
    });
    if (_amountError != null) return _amountFocus.requestFocus();
    if (_nameError != null) return _nameFocus.requestFocus();
    if (_untilError != null) return;
    final payment = PlanPayment(
      name: _name.text.trim(),
      amountCents: signedPaymentAmount(amount.minorUnits!, _direction),
      category: _category,
      iconKey: _icon,
      frequency: _frequency,
      dueDay: _frequency == 'monthly' ? _dueDay : null,
      from: _from,
      until: until,
    );
    final added = [...widget.plan.added];
    if (widget.index case final int i) {
      added[i] = payment;
    } else {
      added.add(payment);
    }
    _write(added);
  }

  Future<void> _pickUntil() async {
    final current = _until;
    if (current != null) {
      final keep = await _choose<bool>(
        context,
        title: 'Stops on',
        options: const {true: 'Choose another date', false: 'Never'},
        selected: true,
      );
      if (keep == null || !mounted) return;
      if (!keep.value) return setState(() => _until = _untilError = null);
    }
    final picked = await _pickPlanDay(
      context,
      current ?? _from.resolve(widget.plan.start),
    );
    if (picked != null && mounted) {
      setState(() {
        _until = picked;
        _untilError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: _existing == null ? 'New planned payment' : 'Edit planned payment',
    unsaved: _signature != _original,
    bottom: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BigButton('Save in this plan', _save),
        if (widget.index case final int i) ...[
          const SizedBox(height: 8),
          _SoftButton(
            'Remove',
            () => _write([...widget.plan.added]..removeAt(i)),
            danger: true,
          ),
        ],
      ],
    ),
    children: [
      _Segments<String>(
        options: _directions,
        selected: _direction,
        onChanged: _setDirection,
      ),
      _AmountCard(
        'How much?',
        _amount,
        focus: _amountFocus,
        error: _amountError,
      ),
      _RowsCard([
        _TypeRow(
          'Name',
          _name,
          focus: _nameFocus,
          hint: _direction == 'in' ? 'New wages' : 'Mortgage, deposit…',
          error: _nameError,
        ),
        _ChoiceRow('Category', _category, () async {
          final picked = await _choose(
            context,
            title: 'Category',
            options: _namesOf(_paymentCategories),
            selected: _category,
          );
          if (picked != null && mounted) {
            setState(() => _setCategory(picked.value));
          }
        }),
        _ChoiceRow('How often', _every[_frequency]!, () async {
          final picked = await _choose(
            context,
            title: 'How often',
            options: _every,
            selected: _frequency,
          );
          if (picked != null && mounted) {
            setState(() {
              _frequency = picked.value;
              if (_existing == null && !_fromPicked) _from = _suggestedFrom;
            });
          }
        }),
        if (_frequency == 'monthly')
          _ChoiceRow('Day of the month', _dueText(_dueDay), () async {
            final picked = await _choose(
              context,
              title: 'Day of the month',
              options: {for (var d = 1; d <= 31; d++) d: _dueText(d)},
              selected: _dueDay,
            );
            if (picked != null && mounted) {
              setState(() => _dueDay = picked.value);
            }
          }),
        _ChoiceRow(
          _fromLabel,
          _frequency == 'monthly' && _from.isStart
              ? 'With the plan'
              : _planDateValue(_from),
          () async {
            final picked = await _pickPlanDate(
              context,
              title: _fromLabel,
              plan: widget.plan,
              current: _from,
            );
            if (picked?.value case final date? when mounted) {
              setState(() {
                _from = date;
                _fromPicked = true;
                _untilError = null;
              });
            }
          },
        ),
        if (_frequency != planOnce)
          _ChoiceRow(
            'Stops on',
            _until == null ? 'Never' : _dayName(_until!),
            _pickUntil,
            error: _untilError,
          ),
      ]),
      const _Note(
        'This payment is only in the plan. It is never taken off '
        'your real balance.',
      ),
    ],
  );
}
