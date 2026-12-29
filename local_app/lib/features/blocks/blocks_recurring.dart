part of '../../main.dart';

/// This month's recurring and debt payments, with a bar showing where the money goes.
class _BlocksRecurringSummary extends StatelessWidget {
  final List<RecurringPayment> rules;
  final LocalDatabase store;
  const _BlocksRecurringSummary({required this.rules, required this.store});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final end = lastDayOfMonth(now.year, now.month);
    final holidays = _holidays(store, start, end);
    var income = 0, out = 0;
    final totals = <String, int>{};
    for (final rule in rules) {
      // Ignore the frozen-history marker: this is the whole month's plan.
      for (final e in recurringOccurrences(
        rule.copyWith(clearFrozenThrough: true),
        start,
        end,
        holidays,
      )) {
        if (e.amountCents >= 0) {
          income += e.amountCents;
          continue;
        }
        final name = normalisedCategory(e.category);
        out += e.amountCents.abs();
        totals[name] = (totals[name] ?? 0) + e.amountCents.abs();
      }
    }
    for (final e in debtRepaymentEvents(store.debts(), start, end, asOf: now)) {
      if (e.kind == 'debt_extra') continue;
      out += e.amountCents.abs();
      totals['Debt'] = (totals['Debt'] ?? 0) + e.amountCents.abs();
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
              Expanded(child: figure('Out in $month', out)),
              const SizedBox(width: 12),
              Expanded(child: figure('In', income)),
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
