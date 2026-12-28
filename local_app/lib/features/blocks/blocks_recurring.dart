part of '../../main.dart';

/// This month's recurring payments, totalled by category.
class _BlocksRecurringSummary extends StatelessWidget {
  final List<RecurringPayment> rules;
  final Set<DateTime> holidays;
  const _BlocksRecurringSummary({required this.rules, required this.holidays});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final end = lastDayOfMonth(now.year, now.month);
    var income = 0;
    var out = 0;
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
    final ordered = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final month = _monthOnly(now);
    final incomeForeground = moneyReadableForeground(palette.good);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (income > 0) ...[
          _BlocksCard(
            color: palette.good,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  'Coming in during $month',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: incomeForeground,
                  ),
                ),
                Text(
                  _shortMoney(income, signed: true),
                  style: _blocksDisplay(26, incomeForeground),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (out > 0)
          _BlocksCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      'Going out in $month',
                      style: _blocksDisplay(
                        18,
                        palette.ink,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _shortMoney(out),
                      style: _blocksDisplay(22, palette.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      height: 28,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, entry) in ordered.indexed) ...[
                            if (i > 0) const SizedBox(width: 2),
                            Expanded(
                              flex: (entry.value * 1000 ~/ out).clamp(8, 1000),
                              child: ColoredBox(
                                color: palette.category(entry.key),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    for (final entry in ordered)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: palette.category(entry.key),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${entry.key} ${_shortMoney(entry.value)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
