part of '../../main.dart';

List<BudgetStatus> _budgets(LocalDatabase store) => budgetStatuses(
  limits: store.budgets(),
  oneOffs: store.oneOffs(),
  today: DateTime.now(),
  categoryOf: normalisedCategory,
);

/// Monthly limits for everyday spending.
class _BudgetsPage extends StatelessWidget {
  final _Hub hub;
  const _BudgetsPage({required this.hub});

  LocalDatabase get store => hub.store;

  void _set(BuildContext context, String category) {
    final now = store.budgets()[category];
    _openPage<void>(
      context,
      'budgets/budget',
      _LimitForm(
        title: '$category budget',
        label: 'How much a month?',
        note: 'You get a warning on Home when most of it has gone.',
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
    if (picked != null && context.mounted) _set(context, picked.value);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final palette = _BlocksPalette.of(context);
      final now = DateTime.now();
      final budgets = _budgets(store);
      final limit = budgets.fold<int>(0, (sum, b) => sum + b.limitCents);
      final spent = budgets.fold<int>(0, (sum, b) => sum + b.spentCents);
      final days = lastDayOfMonth(now.year, now.month).day - now.day;
      return _Page(
        title: 'Budgets',
        action: 'Add',
        onAction: () => _add(context),
        children: [
          if (budgets.isEmpty)
            const _BlocksCard(
              child: _Note(
                'Set a monthly limit for something like food, and see how much '
                'of it is left.',
              ),
            )
          else ...[
            _BlocksFact(
              label: spent > limit
                  ? 'Over in ${_monthOnly(now)}'
                  : 'Left in ${_monthOnly(now)}',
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
          const _Note(
            'Only one-off spending counts here. Recurring bills are already '
            'taken off what is safe to spend.',
          ),
        ],
      );
    },
  );

  Widget _row(BuildContext context, _BlocksPalette palette, BudgetStatus b) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BlocksPaymentRow(
            leading: _CategoryChip(
              category: b.category,
              icon: _paymentIcon(iconForCategory(b.category)),
            ),
            title: b.category,
            detail:
                '${_shortMoney(b.spentCents)} of ${_shortMoney(b.limitCents)}',
            amount: b.isOver
                ? '${_shortMoney(-b.leftCents)} over'
                : '${_shortMoney(b.leftCents)} left',
            onTap: () => _set(context, b.category),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (b.spentCents / b.limitCents).clamp(0, 1).toDouble(),
                  minHeight: 12,
                  color: b.isOver ? palette.negative : palette.good,
                  backgroundColor: palette.track,
                ),
              ),
            ),
          ),
        ],
      );
}
