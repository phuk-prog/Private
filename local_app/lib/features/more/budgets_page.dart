part of '../../main.dart';

/// The payday period, or null when no regular income says when payday is.
BudgetPeriod? _paydayPeriod(LocalDatabase store) {
  final today = day(DateTime.now());
  RecurringPayment? main;
  for (final r in store.recurringPayments()) {
    if (r.active &&
        r.amountCents > 0 &&
        (main == null || r.amountOn(today) > main.amountOn(today))) {
      main = r;
    }
  }
  if (main == null) return null;
  final from = addCalendarDays(today, -70), to = addCalendarDays(today, 70);
  final events = generateEvents(
    recurring: [main],
    oneOffs: const [],
    debts: const [],
    paymentOccurrences: [
      for (final o in store.paymentOccurrences())
        if (o.recurringPaymentId == main.id) o,
    ],
    holidays: _holidays(store, from, to),
    start: from,
    end: to,
    debtAsOf: today,
  );
  return paydayPeriod([for (final e in events) e.date], today);
}

/// The days budgets run over now, and whether that is payday to payday.
({BudgetPeriod period, bool payday}) _budgetPeriod(LocalDatabase store) {
  final payday = store.budgetsByPayday ? _paydayPeriod(store) : null;
  return (
    period: payday ?? monthPeriod(DateTime.now()),
    payday: payday != null,
  );
}

List<BudgetStatus> _budgets(LocalDatabase store) {
  final limits = store.budgets();
  if (limits.isEmpty) return const [];
  return budgetStatuses(
    limits: limits,
    oneOffs: store.oneOffs(),
    period: _budgetPeriod(store).period,
    today: DateTime.now(),
    categoryOf: normalisedCategory,
  );
}

/// Held back from safe to spend. Budgets are not split between accounts, so
/// looking at only some of them leaves this out.
int _budgetsHeld(LocalDatabase store, AccountScope? scope) => scope != null
    ? 0
    : _budgets(store).fold<int>(0, (sum, b) => sum + b.heldCents);

void _setBudget(BuildContext context, _Hub hub, String category) {
  final store = hub.store;
  final now = store.budgets()[category];
  _openPage<void>(
    context,
    'budgets/limit',
    _LimitForm(
      title: '$category budget',
      label: _budgetPeriod(store).payday
          ? 'How much between paydays?'
          : 'How much a month?',
      note:
          'What is left is kept out of safe to spend. You get a warning on '
          'Home when most of it has gone.',
      cents: now ?? 0,
      allowZero: false,
      onSave: (cents) {
        store.setBudget(category, cents);
        hub.changed();
      },
      onRemove: now == null
          ? null
          : () {
              store.setBudget(category, null);
              hub.changed();
            },
    ),
  );
}

Widget _budgetBar(_BlocksPalette palette, BudgetStatus b) => ExcludeSemantics(
  child: ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: LinearProgressIndicator(
      value: (b.spentCents / b.limitCents).clamp(0, 1).toDouble(),
      minHeight: 12,
      color: b.isOver ? palette.negative : palette.good,
      backgroundColor: palette.track,
    ),
  ),
);

/// Limits for everyday spending.
class _BudgetsPage extends StatelessWidget {
  final _Hub hub;
  const _BudgetsPage({required this.hub});

  LocalDatabase get store => hub.store;

  Future<void> _add(BuildContext context) async {
    final used = store.budgets();
    final picked = await _choose<String>(
      context,
      title: 'Budget for',
      options: {
        for (final name in _paymentCategories)
          if (name != 'Income' && !used.containsKey(name)) name: name,
      },
      selected: '',
    );
    if (picked != null && context.mounted) {
      _setBudget(context, hub, picked.value);
    }
  }

  Future<void> _pickPeriod(BuildContext context) async {
    final picked = await _choose<bool>(
      context,
      title: 'Budgets run',
      options: const {false: 'Each month', true: 'Payday to payday'},
      selected: store.budgetsByPayday,
    );
    if (picked == null || !context.mounted) return;
    if (picked.value && _paydayPeriod(store) == null) {
      _say(context, 'Add your wages as a regular payment first.');
      return;
    }
    store.budgetsByPayday = picked.value;
    hub.changed();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final palette = _BlocksPalette.of(context);
      final today = day(DateTime.now());
      final budgets = _budgets(store);
      final now = _budgetPeriod(store);
      final limit = budgets.fold<int>(0, (sum, b) => sum + b.limitCents);
      final spent = budgets.fold<int>(0, (sum, b) => sum + b.spentCents);
      final days = calendarDaysBetween(today, now.period.end);
      final when = now.payday ? 'until payday' : 'in ${_monthOnly(today)}';
      return _Page(
        title: 'Budgets',
        action: 'Add',
        onAction: () => _add(context),
        children: [
          if (budgets.isEmpty)
            const _BlocksCard(
              child: _Note(
                'Set a limit for something like food, and see how much of it '
                'is left.',
              ),
            )
          else ...[
            _BlocksFact(
              label: spent > limit ? 'Over $when' : 'Left $when',
              value: _shortMoney((limit - spent).abs()),
              detail:
                  '${_shortMoney(spent)} spent of ${_shortMoney(limit)}, '
                  '${days == 0
                      ? 'last day'
                      : days == 1
                      ? '1 day to go'
                      : '$days days to go'}',
              color: palette.hero,
              size: 44,
            ),
            _RowsCard([for (final b in budgets) _row(context, palette, b)]),
          ],
          _RowsCard([
            _ChoiceRow(
              'Budgets run',
              now.payday ? 'Payday to payday' : 'Each month',
              () => _pickPeriod(context),
            ),
          ]),
          const _Note(
            'Only one-off spending counts here. What is left is kept out of '
            'safe to spend, and so are your regular bills.',
          ),
        ],
      );
    },
  );

  Widget _row(
    BuildContext context,
    _BlocksPalette palette,
    BudgetStatus b,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _BlocksPaymentRow(
        leading: _CategoryChip(
          category: b.category,
          icon: _paymentIcon(iconForCategory(b.category), category: b.category),
        ),
        title: b.category,
        detail: '${_shortMoney(b.spentCents)} of ${_shortMoney(b.limitCents)}',
        amount: b.isOver
            ? '${_shortMoney(-b.leftCents)} over'
            : '${_shortMoney(b.leftCents)} left',
        onTap: () => _openPage<void>(
          context,
          'budgets/budget',
          _BudgetPage(hub: hub, category: b.category),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _budgetBar(palette, b),
      ),
    ],
  );
}

/// One budget, with everything spent from it.
class _BudgetPage extends StatelessWidget {
  final _Hub hub;
  final String category;
  const _BudgetPage({required this.hub, required this.category});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final store = hub.store;
      final b = _budgets(
        store,
      ).where((b) => b.category == category).firstOrNull;
      if (b == null) {
        return _Page(
          title: category,
          children: const [_Note('This budget has been removed.')],
        );
      }
      final palette = _BlocksPalette.of(context);
      final now = _budgetPeriod(store);
      final today = day(DateTime.now());
      final items = [
        for (final t in store.oneOffs())
          if (countsInBudget(t) &&
              normalisedCategory(t.category) == category &&
              !day(t.date).isBefore(now.period.start) &&
              !day(t.date).isAfter(now.period.end))
            t,
      ]..sort((a, b) => b.date.compareTo(a.date));
      return _Page(
        title: category,
        bottom: _ButtonRow([
          _SoftButton('Change limit', () => _setBudget(context, hub, category)),
          _BigButton(
            'Add spending',
            () => _openPage<void>(
              context,
              'one-off/add',
              _OneOffForm(hub: hub, date: today, category: category),
            ),
          ),
        ]),
        children: [
          _BlocksFact(
            label: b.isOver ? 'Over' : 'Left',
            value: _shortMoney(b.leftCents.abs()),
            detail:
                '${_shortMoney(b.spentCents)} spent of '
                '${_shortMoney(b.limitCents)}, up to '
                '${_onDay(now.period.end)}',
            color: b.isOver ? palette.warning : palette.hero,
            size: 44,
          ),
          _budgetBar(palette, b),
          if (items.isEmpty)
            const _Note('Nothing spent yet.')
          else
            _RowsCard([
              for (final t in items)
                _BlocksPaymentRow(
                  leading: _CategoryChip(
                    category: t.category,
                    icon: _paymentIcon(
                      t.iconKey,
                      category: t.category,
                      name: t.name,
                    ),
                  ),
                  title: t.name,
                  detail: t.date.isAfter(today)
                      ? '${_dayName(t.date)}, planned'
                      : _dayName(t.date),
                  amount: _shortMoney(t.amountCents, signed: true),
                  onTap: () => _openEvent(
                    context,
                    hub,
                    MoneyEvent(
                      t.date,
                      t.name,
                      t.amountCents,
                      'one_off',
                      sourceId: t.id,
                    ),
                  ),
                ),
            ]),
        ],
      );
    },
  );
}
