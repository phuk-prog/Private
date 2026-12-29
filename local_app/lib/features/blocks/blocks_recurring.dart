part of '../../main.dart';

/// Everything in and out between two dates, whether it has happened or not.
/// Bills waiting to be ticked off count when they are still expected.
List<MoneyEvent> _moneyEvents(
  LocalDatabase store,
  DateTime start,
  DateTime end,
) {
  final inputs = _allInputs(store);
  return generateEvents(
    recurring: inputs.recurring,
    oneOffs: inputs.oneOffs,
    debts: inputs.debts,
    paymentOccurrences: inputs.occurrences,
    holidays: _holidays(store, start, end),
    start: start,
    end: end,
    debtAsOf: DateTime.now(),
  );
}

/// This month's recurring and debt payments, with a bar showing where the money goes.
class _BlocksRecurringSummary extends StatelessWidget {
  final LocalDatabase store;
  const _BlocksRecurringSummary({required this.store});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final end = lastDayOfMonth(now.year, now.month);
    // The same events as Activity, so the two pages always agree.
    final events = [
      for (final e in _moneyEvents(store, start, end))
        if (e.kind != 'one_off') e,
    ];
    final sums = moneyTotals(events);
    final income = sums.incomeCents, out = sums.outCents;
    final totals = <String, int>{};
    for (final e in events) {
      if (e.amountCents >= 0) continue;
      final name = normalisedCategory(e.category);
      totals[name] = (totals[name] ?? 0) + e.amountCents.abs();
    }
    final ordered = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    const white = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
    Widget figure(String label, int cents) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: white),
        _FitText(_shortMoney(cents), _blocksDisplay(30, Colors.white)),
      ],
    );
    final month = _monthOnly(now);
    return _BlocksCard(
      color: palette.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: figure('Bills and debts in $month', out)),
              const SizedBox(width: 12),
              Expanded(child: figure('Regular income', income)),
            ],
          ),
          if (out > 0) ...[
            const SizedBox(height: 14),
            Semantics(
              image: true,
              label: [
                for (final e in ordered) '${e.key} ${_money(e.value)}',
              ].join(', '),
              child: SizedBox(
                height: 16,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, e) in ordered.indexed) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        flex: (e.value * 1000 ~/ out).clamp(14, 1000).toInt(),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            // The hero stays dark, so use the lighter colours.
                            color: categoryColour(e.key, Brightness.dark),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
