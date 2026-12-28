part of '../../main.dart';

/// The first screen: what is safe to spend, what is due, and whether each
/// account is all right.
class _BlocksHome extends StatelessWidget {
  final ForecastProjection forecast;
  final int keepBackCents;
  final List<BillItem> bills;
  final int duplicates;
  final bool remindersOff;
  final _AccountsView accounts;
  final ValueChanged<BillItem> onTick;
  final VoidCallback onAdd;
  final VoidCallback onCalendar;
  final VoidCallback onForecast;
  final VoidCallback onBalanceCheck;
  final VoidCallback onDuplicates;
  final VoidCallback onReminders;
  const _BlocksHome({
    required this.forecast,
    required this.keepBackCents,
    required this.bills,
    required this.duplicates,
    required this.remindersOff,
    required this.accounts,
    required this.onTick,
    required this.onAdd,
    required this.onCalendar,
    required this.onForecast,
    required this.onBalanceCheck,
    required this.onDuplicates,
    required this.onReminders,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final safe = safeToSpend(forecast, keepBack: keepBackCents);
    final balance = forecast.days.isEmpty
        ? null
        : forecast.days.first.closingBalanceCents;
    return ListView(
      key: const Key('blocks-home'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _BlocksHeader(_shortDay(today), action: 'Add', onAction: onAdd),
        const SizedBox(height: 8),
        if (accounts.chips != null) ...[
          accounts.chips!,
          const SizedBox(height: 8),
        ],
        for (final banner in accounts.banners) ...[
          banner,
          const SizedBox(height: 8),
        ],
        if (safe == null)
          _BlocksCard(
            color: palette.hero,
            onTap: onBalanceCheck,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add your balance',
                  style: _blocksDisplay(26, Colors.white),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Then you can see what is safe to spend.',
                  style: TextStyle(fontSize: 15, color: Colors.white),
                ),
              ],
            ),
          )
        else ...[
          _BlocksCard(
            color: palette.hero,
            onTap: onForecast,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Safe to spend',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                _FitText(
                  _shortMoney(safe.cents),
                  _blocksDisplay(54, Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    safe.untilPayday
                        ? 'Until money comes in on ${_shortDay(safe.until)}, '
                              'after bills'
                        : 'Up to ${_shortDay(safe.until)}, after bills',
                    if (keepBackCents > 0)
                      'keeping ${_shortMoney(keepBackCents)} back',
                  ].join(', '),
                  style: const TextStyle(fontSize: 15, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _BlocksPair([
            _BlocksFact(
              label: 'Balance today',
              value: _shortMoney(balance),
              onTap: onBalanceCheck,
            ),
            _BlocksFact(label: 'Month', value: 'Calendar', onTap: onCalendar),
          ]),
        ],
        const SizedBox(height: 8),
        _bills(palette, today),
        const SizedBox(height: 8),
        accounts.card,
        if (duplicates > 0) ...[
          const SizedBox(height: 8),
          _BlocksCard(
            onTap: onDuplicates,
            child: _prompt(
              palette,
              Icons.copy_all_rounded,
              duplicates == 1
                  ? '1 possible duplicate'
                  : '$duplicates possible duplicates',
              'The same money may be counted twice.',
            ),
          ),
        ],
        if (remindersOff) ...[
          const SizedBox(height: 8),
          _BlocksCard(
            onTap: onReminders,
            child: _prompt(
              palette,
              Icons.notifications_active_rounded,
              'Turn on bill reminders',
              'You can also show bills in your phone calendar.',
            ),
          ),
        ],
      ],
    );
  }

  Widget _prompt(
    _BlocksPalette palette,
    IconData icon,
    String title,
    String detail,
  ) => Row(
    children: [
      Icon(icon, color: palette.ink),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            Text(detail, style: TextStyle(fontSize: 14, color: palette.soft)),
          ],
        ),
      ),
      Icon(Icons.chevron_right_rounded, color: palette.soft),
    ],
  );

  Widget _bills(_BlocksPalette palette, DateTime today) {
    // Earlier bills only matter here while they are still unticked.
    final shown = [
      for (final b in bills)
        if (!b.paid || !b.date.isBefore(today)) b,
    ];
    final left = [
      for (final b in shown)
        if (!b.paid) b,
    ];
    final total = left.fold<int>(0, (sum, b) => sum + b.amountCents.abs());
    return _BlocksCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Column(
        key: const Key('home-bills'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 12,
              children: [
                Text(
                  'Bills to pay',
                  style: _blocksDisplay(
                    20,
                    palette.ink,
                    weight: FontWeight.w700,
                  ),
                ),
                if (left.isNotEmpty)
                  Text(
                    '${_shortMoney(total)} to go',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: palette.soft,
                    ),
                  ),
              ],
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Nothing due in the next two weeks.',
                style: TextStyle(fontSize: 15, color: palette.soft),
              ),
            ),
          for (final b in shown)
            _BlocksPaymentRow(
              leading: _CategoryChip(
                category: b.category,
                icon: _paymentIcon(b.iconKey),
              ),
              title: b.name,
              detail: b.paid
                  ? 'Paid'
                  : b.date.isBefore(today)
                  ? 'Was due ${_shortDay(b.date)}'
                  : sameDay(b.date, today)
                  ? 'Due today'
                  : 'Due ${_shortDay(b.date)}',
              amount: _shortMoney(b.amountCents.abs()),
              struck: b.paid,
              trailing: Checkbox(
                key: ValueKey('tick-${b.key}'),
                semanticLabel: '${b.name} paid',
                value: b.paid,
                onChanged: (_) => onTick(b),
              ),
            ),
        ],
      ),
    );
  }
}
