part of '../../main.dart';

/// The same debt with every planned payment raised. This is a what-if only
/// and is never saved.
DebtPayoffProjection _withExtra(Debt d, int extra) {
  return projectDebt(
    Debt(
      id: d.id,
      name: d.name,
      type: d.type,
      originalBalanceCents: d.originalBalanceCents,
      defaultPaymentCents: d.defaultPaymentCents + extra,
      paymentFrequency: d.paymentFrequency,
      paymentStartDate: d.paymentStartDate,
      customEvery: d.customEvery,
      customUnit: d.customUnit,
      active: d.active,
      repayments: d.repayments,
      paymentChanges: [
        for (final c in d.paymentChanges)
          DebtPaymentChange(
            id: c.id,
            effectiveDate: c.effectiveDate,
            paymentCents: c.paymentCents + extra,
          ),
      ],
      balanceAnchors: d.balanceAnchors,
      paymentAccountId: d.paymentAccountId,
      movedDates: d.movedDates,
      aprBasisPoints: d.aprBasisPoints,
      interestFrom: d.interestFrom,
    ),
    DateTime.now(),
  );
}

String _sooner(DateTime before, DateTime after) {
  final days = calendarDaysBetween(after, before);
  var months = (before.year - after.year) * 12 + before.month - after.month;
  if (before.day < after.day) months--;
  if (months >= 1) return '$months ${months == 1 ? 'month' : 'months'} sooner';
  return '$days ${days == 1 ? 'day' : 'days'} sooner';
}

/// What is left on a debt, with a block for each payment.
class _BlocksDebtCard extends StatelessWidget {
  final Debt debt;
  final DebtPayoffProjection projection;
  final VoidCallback onTap;
  final String? footer;
  const _BlocksDebtCard({
    required this.debt,
    required this.projection,
    required this.onTap,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final d = debt;
    final p = projection;
    const background = Color(0xFF8A1C3A);
    const foreground = Colors.white;
    final original = d.originalBalanceCents;
    final paid = (original - p.outstandingCents).clamp(0, original).toInt();

    // One block per payment while that stays readable, otherwise 30 equal
    // shares of the original amount.
    final payments = d.defaultPaymentCents <= 0
        ? 0
        : (original / d.defaultPaymentCents).ceil();
    final perPayment = payments >= 2 && payments <= 40;
    final count = perPayment ? payments : 30;
    final filled = original <= 0
        ? 0
        : p.outstandingCents <= 0
        ? count
        : (perPayment
                  ? paid ~/ d.defaultPaymentCents
                  : paid * count ~/ original)
              .clamp(0, count - 1)
              .toInt();

    return _BlocksCard(
      color: background,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _paymentIcon('debt', category: 'Debt', name: d.name),
                color: foreground,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  d.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: foreground),
            ],
          ),
          _FitText(
            p.outstandingCents == 0
                ? 'Paid off'
                : _shortMoney(p.outstandingCents),
            _blocksDisplay(48, foreground),
          ),
          Text(
            p.outstandingCents == 0
                ? '${_shortMoney(original)} cleared'
                : 'left of ${_shortMoney(original)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: foreground,
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            image: true,
            label: '${_money(paid)} paid of ${_money(original)}',
            child: Column(
              children: [
                for (var row = 0; row * 10 < count; row++)
                  Padding(
                    padding: EdgeInsets.only(top: row == 0 ? 0 : 5),
                    child: Row(
                      children: [
                        for (var i = row * 10; i < row * 10 + 10; i++) ...[
                          if (i % 10 > 0) const SizedBox(width: 5),
                          Expanded(
                            child: i >= count
                                ? const SizedBox(height: 24)
                                : Container(
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: i < filled
                                          ? palette.warning
                                          : null,
                                      borderRadius: BorderRadius.circular(7),
                                      border: i < filled
                                          ? null
                                          : Border.all(
                                              color: const Color(0xFFD79AAA),
                                              width: 2,
                                            ),
                                    ),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            perPayment
                ? '$filled of $count payments made'
                : '${_shortMoney(paid)} paid off',
            style: const TextStyle(fontSize: 14, color: foreground),
          ),
          if (footer != null) ...[
            const SizedBox(height: 6),
            Text(
              footer!,
              style: const TextStyle(fontSize: 14, color: foreground),
            ),
          ],
        ],
      ),
    );
  }
}
