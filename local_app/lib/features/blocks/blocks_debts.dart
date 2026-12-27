part of '../../main.dart';

class _BlocksDebtSummary extends StatefulWidget {
  final Debt debt;
  final DebtPayoffProjection projection;
  const _BlocksDebtSummary({required this.debt, required this.projection});

  @override
  State<_BlocksDebtSummary> createState() => _BlocksDebtSummaryState();
}

class _BlocksDebtSummaryState extends State<_BlocksDebtSummary> {
  int? _extraCents;

  /// The same debt with every planned payment raised. This is a what-if only
  /// and is never saved.
  DebtPayoffProjection _withExtra(int extra) {
    final d = widget.debt;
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
      ),
      DateTime.now(),
    );
  }

  String _sooner(DateTime before, DateTime after) {
    final days = calendarDaysBetween(after, before);
    if (days <= 0) return 'at about the same time';
    var months = (before.year - after.year) * 12 + before.month - after.month;
    if (before.day < after.day) months--;
    if (months >= 1)
      return '$months ${months == 1 ? 'month' : 'months'} sooner';
    return '$days ${days == 1 ? 'day' : 'days'} sooner';
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final d = widget.debt;
    final p = widget.projection;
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

    final next = p.futurePayments.isEmpty ? null : p.futurePayments.first;
    final payoff = p.payoffDate;
    final showWhatIf = d.active && p.futurePayments.length > 1;
    final extra = _extraCents;
    final whatIf = extra == null || !showWhatIf ? null : _withExtra(extra);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BlocksCard(
          color: background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
              _FitText(
                p.outstandingCents == 0
                    ? 'Paid off'
                    : _shortMoney(p.outstandingCents),
                _blocksDisplay(50, foreground),
              ),
              Text(
                p.outstandingCents == 0
                    ? '${_shortMoney(original)} cleared'
                    : 'left to pay of ${_shortMoney(original)}',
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
                                    ? const SizedBox(height: 32)
                                    : Container(
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: i < filled
                                              ? palette.warning
                                              : null,
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                          border: i < filled
                                              ? null
                                              : Border.all(
                                                  color: const Color(
                                                    0xFFD79AAA,
                                                  ),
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
                    ? '${_shortMoney(paid)} paid. Each block is one payment.'
                    : '${_shortMoney(paid)} paid',
                style: const TextStyle(fontSize: 14, color: foreground),
              ),
            ],
          ),
        ),
        if (d.active && next != null) ...[
          const SizedBox(height: 8),
          _BlocksPair([
            _BlocksFact(
              label: 'Next payment',
              value: _shortDay(next.date),
              detail: _shortMoney(next.amountCents),
              color: palette.cardAlt,
            ),
            _BlocksFact(
              label: 'Paid off',
              value: payoff == null
                  ? 'Not known'
                  : '${_monthOnly(payoff)} ${payoff.year}',
              detail:
                  '${p.futurePayments.length} ${p.futurePayments.length == 1 ? 'payment' : 'payments'} to go',
              color: palette.cardAlt,
            ),
          ]),
        ],
        if (showWhatIf) ...[
          const SizedBox(height: 14),
          Text(
            'What if you paid a bit more?',
            style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final value in const [2500, 5000, 10000])
                ChoiceChip(
                  label: Text(_shortMoney(value, signed: true)),
                  selected: extra == value,
                  onSelected: (on) =>
                      setState(() => _extraCents = on ? value : null),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            whatIf?.payoffDate == null || payoff == null
                ? 'Choose an amount to add to each payment. Nothing is saved.'
                : 'Add ${_shortMoney(extra)} to each payment and you finish on '
                      '${_shortDayWithYear(whatIf!.payoffDate!)}, '
                      '${_sooner(payoff, whatIf.payoffDate!)}. Nothing is saved.',
            style: TextStyle(fontSize: 15, height: 1.35, color: palette.ink),
          ),
        ],
      ],
    );
  }
}
