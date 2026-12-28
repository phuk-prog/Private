part of '../../main.dart';

/// The first screen: what is safe to spend, what is due, and whether each
/// account is all right.
class _BlocksHome extends StatefulWidget {
  final ForecastProjection forecast;
  final ForecastProjection? savings;
  final int keepBackCents;
  final List<BillItem> bills;
  final int duplicates;
  final bool remindersOff;
  final _AccountsView accounts;
  final String? Function(int? id) accountLabel;
  final ValueChanged<BillItem> onTick;
  final ValueChanged<BillItem> onOpen;
  final VoidCallback onAdd;
  final VoidCallback onCalendar;
  final VoidCallback onForecast;
  final VoidCallback onBalanceCheck;
  final VoidCallback onDuplicates;
  final VoidCallback onReminders;
  const _BlocksHome({
    required this.forecast,
    required this.savings,
    required this.keepBackCents,
    required this.bills,
    required this.duplicates,
    required this.remindersOff,
    required this.accounts,
    required this.accountLabel,
    required this.onTick,
    required this.onOpen,
    required this.onAdd,
    required this.onCalendar,
    required this.onForecast,
    required this.onBalanceCheck,
    required this.onDuplicates,
    required this.onReminders,
  });

  @override
  State<_BlocksHome> createState() => _BlocksHomeState();
}

class _BlocksHomeState extends State<_BlocksHome> {
  bool showAll = false;

  bool showRecent = false;

  /// 'all', 'out' or 'in'.
  String show = 'all';

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final safe = safeToSpend(
      widget.forecast,
      keepBack: widget.keepBackCents,
      savings: widget.savings,
    );
    final balance = widget.forecast.days.isEmpty
        ? null
        : widget.forecast.days.first.closingBalanceCents;
    return ListView(
      key: const Key('blocks-home'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _BlocksHeader(_shortDay(today), action: 'Add', onAction: widget.onAdd),
        const SizedBox(height: 8),
        if (widget.accounts.chips != null) ...[
          widget.accounts.chips!,
          const SizedBox(height: 8),
        ],
        for (final banner in widget.accounts.banners) ...[
          banner,
          const SizedBox(height: 8),
        ],
        if (safe == null)
          _BlocksCard(
            color: palette.hero,
            onTap: widget.onBalanceCheck,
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
            onTap: widget.onForecast,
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
                for (final line in _safeLines(safe))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      line,
                      style: const TextStyle(fontSize: 15, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (safe.payday != null) ...[
            _BlocksPair([
              _BlocksFact(
                label: 'Spare before payday',
                value: _shortMoney(safe.beforeCents),
                onTap: widget.onForecast,
              ),
              _BlocksFact(
                label: 'Spare after payday',
                value: _shortMoney(safe.afterCents),
                onTap: widget.onForecast,
              ),
            ]),
            const SizedBox(height: 8),
          ],
          _BlocksPair([
            _BlocksFact(
              label: 'Balance today',
              value: _shortMoney(balance),
              onTap: widget.onBalanceCheck,
            ),
            _BlocksFact(
              label: 'Month',
              value: 'Calendar',
              onTap: widget.onCalendar,
            ),
          ]),
        ],
        const SizedBox(height: 8),
        _bills(palette, today, safe?.payday),
        const SizedBox(height: 8),
        widget.accounts.card,
        if (widget.duplicates > 0) ...[
          const SizedBox(height: 8),
          _BlocksCard(
            onTap: widget.onDuplicates,
            child: _prompt(
              palette,
              Icons.copy_all_rounded,
              widget.duplicates == 1
                  ? '1 possible duplicate'
                  : '${widget.duplicates} possible widget.duplicates',
              'The same money may be counted twice.',
            ),
          ),
        ],
        if (widget.remindersOff) ...[
          const SizedBox(height: 8),
          _BlocksCard(
            onTap: widget.onReminders,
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

  List<String> _safeLines(SafeToSpend safe) {
    final keep = widget.keepBackCents;
    return [
      if (safe.lowestCents < 0)
        'The bills need ${_shortMoney(-safe.lowestCents)} more than you have '
            'by ${_shortDay(safe.lowestDate)}.'
      else if (safe.cents == 0)
        'The bills take you down to ${_shortMoney(safe.lowestCents)} on '
            '${_shortDay(safe.lowestDate)}.'
      else if (safe.heldForLater > 0)
        'You have ${_shortMoney(safe.beforeCents)} spare before payday, but '
            '${_shortMoney(safe.heldForLater)} of it is needed for bills up to '
            '${_shortDay(safe.lowestDate)}.'
      else if (safe.payday != null)
        'Until money comes in on ${_shortDay(safe.payday!)}, after bills.',
      'Counts every bill up to ${_shortDay(safe.through)}'
          '${keep > 0 ? ', keeping ${_shortMoney(keep)} back' : ''}.',
      if (safe.savingsCents > 0)
        'Your ${_shortMoney(safe.savingsCents)} in savings is not included.',
    ];
  }

  Widget _bills(_BlocksPalette palette, DateTime today, DateTime? payday) {
    bool wanted(BillItem b) => show == 'all' || (show == 'in') == b.isIncome;
    final earlier = [
      for (final b in widget.bills)
        if (b.listDate.isBefore(today) && wanted(b)) b,
    ];
    final weekAgo = addCalendarDays(today, -7);
    final recent = [
      for (final b in earlier)
        if (b.done && !b.listDate.isBefore(weekAgo)) b,
    ];
    // Manual payments, and debt payments from before the app recorded them.
    final late = [
      for (final b in earlier)
        if (!b.done && (b.manual || !b.listDate.isBefore(weekAgo))) b,
    ];
    final coming = [
      for (final b in widget.bills)
        if (!b.listDate.isBefore(today)) b,
    ];
    // Up to payday, and never less than two weeks.
    var limit = addCalendarDays(today, 14);
    if (payday != null && payday.isAfter(limit)) limit = payday;
    final near = [
      for (final b in coming)
        if (showAll || !b.listDate.isAfter(limit)) b,
    ];
    final shown = [
      for (final b in near)
        if (wanted(b)) b,
    ];
    int total({required bool income}) => near
        .where((b) => !b.done && b.isIncome == income)
        .fold<int>(0, (sum, b) => sum + b.amountCents.abs());
    final saved = <DateTime, int?>{
      for (final d in widget.savings?.days ?? const <DayProjection>[])
        d.date: d.closingBalanceCents,
    };
    final closing = <DateTime, int?>{
      for (final d in widget.forecast.days)
        d.date: d.closingBalanceCents == null
            ? null
            : d.closingBalanceCents! - (saved[d.date] ?? 0),
    };
    final through = widget.forecast.days.isEmpty
        ? limit
        : widget.forecast.days.last.date;
    final end = _shortDay(showAll ? through : limit);
    final rows = <Widget>[];
    if (recent.isNotEmpty) {
      rows.add(
        TextButton.icon(
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.zero,
          ),
          onPressed: () => setState(() => showRecent = !showRecent),
          icon: Icon(showRecent ? Icons.expand_less : Icons.expand_more),
          label: Text('Last 7 days, ${recent.length} done'),
        ),
      );
      if (showRecent) rows.addAll([for (final b in recent) _billRow(b, today)]);
    }
    if (late.isNotEmpty) {
      rows
        ..add(_dayHeading(palette, 'Waiting for you to tick', null))
        ..add(
          Text(
            'Tick these once the money has gone.',
            style: TextStyle(fontSize: 13, color: palette.soft),
          ),
        )
        ..addAll([for (final b in late) _billRow(b, today)]);
    }
    DateTime? last;
    for (final b in shown) {
      if (last == null || !sameDay(b.listDate, last)) {
        last = b.listDate;
        rows.add(
          _dayHeading(
            palette,
            sameDay(last, today) ? 'Today' : _shortDay(last),
            closing[day(last)],
          ),
        );
      }
      rows.add(_billRow(b, today));
    }
    return _BlocksCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Column(
        key: const Key('home-bills'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Money in and out',
            style: _blocksDisplay(20, palette.ink, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            '${_shortMoney(total(income: false))} out and '
            '${_shortMoney(total(income: true))} in to come, up to $end',
            style: TextStyle(fontSize: 14, color: palette.soft),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in const [
                ('all', 'All'),
                ('out', 'Going out'),
                ('in', 'Coming in'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: show == value,
                  onSelected: (_) => setState(() => show = value),
                ),
            ],
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Nothing here up to $end.',
                style: TextStyle(fontSize: 15, color: palette.soft),
              ),
            ),
          ...rows,
          if (showAll || near.length < coming.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => showAll = !showAll),
                child: Text(
                  showAll
                      ? 'Show less'
                      : 'Show everything up to ${_shortDay(through)}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayHeading(_BlocksPalette palette, String text, int? balance) =>
      Padding(
        padding: const EdgeInsets.only(top: 12, right: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            if (balance != null)
              Text(
                '${_shortMoney(balance)} left',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: balance < 0 ? palette.negative : palette.soft,
                ),
              ),
          ],
        ),
      );

  Widget _billRow(BillItem b, DateTime today) => _BlocksPaymentRow(
    leading: _CategoryChip(category: b.category, icon: _paymentIcon(b.iconKey)),
    title: b.name,
    detail: [
      if (b.done)
        '${b.isIncome ? 'Received' : 'Paid'}'
            '${sameDay(b.date, today) ? '' : ' ${_shortDay(b.date)}'}'
      else if (b.date.isBefore(today))
        'Was due ${_shortDay(b.date)}'
      else if (b.isMoved)
        'Moved from ${_shortDay(b.dueDate)}',
      if (b.manual && !b.done) 'Manual',
      ?widget.accountLabel(b.accountId),
    ].join(', '),
    amount: b.isIncome
        ? _shortMoney(b.amountCents, signed: true)
        : _shortMoney(b.amountCents.abs()),
    struck: b.done,
    onTap: () => widget.onOpen(b),
    trailing: Checkbox(
      key: ValueKey('tick-${b.key}'),
      semanticLabel: '${b.name} ${b.isIncome ? 'received' : 'paid'}',
      value: b.done,
      // Something ticked early can be unticked. Once its day has come it is
      // done, so the choices are a different date or, for a debt, not paid.
      onChanged: (_) => b.done && !b.manual && !b.dueDate.isAfter(today)
          ? widget.onOpen(b)
          : widget.onTick(b),
    ),
  );
}
