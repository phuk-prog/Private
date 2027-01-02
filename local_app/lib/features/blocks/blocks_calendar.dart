part of '../../main.dart';

class _BlocksCalendar extends StatelessWidget {
  final MonthProjection projection;
  final DateTime selectedMonth;
  final DayProjection? selected;
  final VoidCallback onChooseMonth;
  final ValueChanged<int> onMoveMonth;
  final VoidCallback? onToday;
  final ValueChanged<DayProjection> onSelectDay;
  final ValueChanged<MoneyEvent> onOpenEvent;
  final VoidCallback? onBalanceCheck;
  final VoidCallback? onAhead;

  /// Shown instead of the usual figures at the top.
  final Widget? headline;

  /// Shows the balance on every day, not only the ones where it changes.
  final bool everyBalance;

  /// The first month that can be opened.
  final DateTime? firstMonth;

  /// Shown under a payment. The usual text says whether it has been made.
  final String Function(MoneyEvent)? describe;

  const _BlocksCalendar({
    required this.projection,
    required this.selectedMonth,
    required this.selected,
    required this.onChooseMonth,
    required this.onMoveMonth,
    this.onToday,
    required this.onSelectDay,
    required this.onOpenEvent,
    this.onBalanceCheck,
    this.onAhead,
    this.headline,
    this.everyBalance = false,
    this.firstMonth,
    this.describe,
  });

  static List<MoneyEvent> _payments(DayProjection d) =>
      d.events.where((e) => e.kind != 'balance_anchor').toList()
        ..sort((a, b) => b.amountCents.abs().compareTo(a.amountCents.abs()));

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final currentMonth =
        selectedMonth.year == today.year && selectedMonth.month == today.month;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        headline ?? _headline(palette, today, currentMonth),
        const SizedBox(height: 8),
        _monthRow(palette, currentMonth),
        _weekdays(palette),
        const SizedBox(height: 4),
        _grid(context, palette, today),
        const SizedBox(height: 12),
        if (selected != null) _dayPanel(palette, selected!, today),
        const SizedBox(height: 14),
        _legend(palette),
      ],
    );
  }

  Widget _headline(_BlocksPalette palette, DateTime today, bool currentMonth) {
    int? balance = projection.closingBalanceCents;
    if (currentMonth) {
      for (final d in projection.days) {
        if (sameDay(d.date, today)) balance = d.closingBalanceCents;
      }
    }
    int? lowest;
    DateTime? lowestDate;
    for (final d in projection.days) {
      if (currentMonth && d.date.isBefore(today)) continue;
      final value = d.closingBalanceCents;
      if (value != null && (lowest == null || value < lowest)) {
        lowest = value;
        lowestDate = d.date;
      }
    }
    if (balance == null || lowest == null) {
      return _BlocksCard(
        color: palette.hero,
        onTap: onBalanceCheck,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add your balance',
                    style: _blocksDisplay(24, Colors.white),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Then you can see what you have left each day.',
                    style: TextStyle(fontSize: 15, color: Colors.white),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      );
    }
    final low = lowest < projection.thresholdCents;
    return _BlocksPair([
      _BlocksFact(
        label: currentMonth
            ? 'Balance today'
            : '${_monthOnly(selectedMonth)} ends at',
        value: _shortMoney(balance),
        color: palette.hero,
        size: 30,
      ),
      _BlocksFact(
        label:
            'Lowest, ${_shortWeekdays[lowestDate!.weekday - 1]} ${lowestDate.day}',
        value: _shortMoney(lowest),
        color: low ? palette.warning : palette.good,
        size: 30,
        onTap: currentMonth ? onAhead : null,
      ),
    ]);
  }

  Widget _monthRow(_BlocksPalette palette, bool currentMonth) {
    final earliest = firstMonth;
    final atFirst = earliest != null && !selectedMonth.isAfter(earliest);
    final showToday = !currentMonth && onToday != null;
    Widget arrow(IconData icon, String tooltip, int step) => IconButton(
      onPressed: step < 0 && atFirst ? null : () => onMoveMonth(step),
      color: palette.ink,
      icon: Icon(icon, size: 28),
      tooltip: tooltip,
    );
    return Row(
      key: const Key('calendar-month-selector'),
      children: [
        arrow(Icons.chevron_left_rounded, 'Previous month', -1),
        // Balances the Today button so the month stays centred.
        if (showToday) const SizedBox(width: 48),
        Expanded(
          child: Tooltip(
            message: 'Choose month',
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onChooseMonth,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: _FitText(
                  _monthName(selectedMonth),
                  _blocksDisplay(20, palette.ink),
                  alignment: Alignment.center,
                ),
              ),
            ),
          ),
        ),
        if (showToday)
          IconButton(
            onPressed: onToday,
            icon: Icon(Icons.today_rounded, color: palette.ink),
            tooltip: 'Today',
          ),
        arrow(Icons.chevron_right_rounded, 'Next month', 1),
      ],
    );
  }

  Widget _weekdays(_BlocksPalette palette) => Row(
    key: const Key('calendar-weekday-header'),
    children: [
      for (final (i, name) in _shortWeekdays.indexed) ...[
        if (i > 0) const SizedBox(width: 3),
        Expanded(
          child: _FitText(
            name,
            TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.soft,
            ),
            alignment: Alignment.center,
          ),
        ),
      ],
    ],
  );

  Widget _grid(BuildContext context, _BlocksPalette palette, DateTime today) {
    final lead = projection.days.isEmpty
        ? 0
        : projection.days.first.date.weekday - 1;
    final count = lead + projection.days.length;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final height = 16 + 46 * scale;
    return Column(
      children: [
        for (var row = 0; row * 7 < count; row++)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 4),
            child: Row(
              children: [
                for (var column = 0; column < 7; column++) ...[
                  if (column > 0) const SizedBox(width: 3),
                  Expanded(
                    child: SizedBox(
                      height: height,
                      child:
                          row * 7 + column < lead || row * 7 + column >= count
                          ? null
                          : _cell(
                              palette,
                              projection.days[row * 7 + column - lead],
                              today,
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(_BlocksPalette palette, DayProjection d, DateTime today) {
    final payments = _payments(d);
    final isToday = sameDay(d.date, today);
    final isSelected = selected != null && sameDay(selected!.date, d.date);
    final hasAnchor = d.events.any((e) => e.kind == 'balance_anchor');
    final categories = <String>{
      for (final e in payments) normalisedCategory(e.category),
    }.toList();
    final background = isSelected ? palette.selected : palette.card;
    final foreground = isSelected
        ? moneyReadableForeground(background)
        : palette.ink;
    final id = '${d.date.year}-${d.date.month}-${d.date.day}';
    final warn = d.lowBalance && !d.date.isBefore(today);
    // The same number on every quiet day hides the days that matter.
    final showBalance =
        d.closingBalanceCents != null &&
        (everyBalance ||
            payments.isNotEmpty ||
            hasAnchor ||
            isToday ||
            isSelected ||
            d.date.day == 1);

    final label = StringBuffer('${_dateText(d.date)}. ');
    if (payments.isEmpty) {
      label.write('No payments. ');
    } else {
      label.write(
        '${payments.length} ${payments.length == 1 ? 'payment' : 'payments'}: ',
      );
      for (final e in payments) {
        label.write('${e.name}, ${e.category}, ${_money(e.amountCents)}. ');
      }
    }
    label.write(
      d.closingBalanceCents == null
          ? 'End-of-day balance unknown.'
          : 'End-of-day balance ${_money(d.closingBalanceCents)}.',
    );
    if (hasAnchor) label.write(' Balance check recorded.');
    if (d.lowBalance) label.write(' Low balance: below threshold.');

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: label.toString(),
      hint: 'Tap to show this day.',
      onTap: () => onSelectDay(d),
      excludeSemantics: true,
      child: Container(
        key: ValueKey('calendar-day-surface-$id'),
        foregroundDecoration: isToday && !isSelected
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.primary, width: 2),
              )
            : null,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('calendar-day-$id'),
            onTap: () => onSelectDay(d),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 6, 3, 0),
                    child: Column(
                      children: [
                        _FitText(
                          '${d.date.day}',
                          alignment: Alignment.center,
                          TextStyle(
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                        if (showBalance)
                          _FitText(
                            _plainMoney(d.closingBalanceCents!),
                            TextStyle(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: warn && !isSelected
                                  ? palette.negative
                                  : foreground,
                            ),
                            alignment: Alignment.center,
                          ),
                      ],
                    ),
                  ),
                ),
                if (warn || hasAnchor)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(
                      warn ? Icons.warning_rounded : Icons.tune_rounded,
                      size: 11,
                      color: warn && !isSelected
                          ? palette.negative
                          : foreground,
                    ),
                  ),
                if (categories.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 8,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final name in categories.take(4))
                          Expanded(
                            child: ColoredBox(color: palette.category(name)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _legend(_BlocksPalette palette) {
    final used = <String>{
      for (final d in projection.days)
        for (final e in d.events)
          if (e.kind != 'balance_anchor') normalisedCategory(e.category),
    };
    if (used.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 14,
      runSpacing: 8,
      children: [
        for (final name in categoryColours.keys)
          if (used.contains(name))
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: palette.category(name),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: moneyReadableHighlight(palette.ink, palette.ground),
                  ),
                ),
              ],
            ),
      ],
    );
  }

  Widget _dayPanel(_BlocksPalette palette, DayProjection d, DateTime today) {
    final anchor = balanceAnchorAdjustmentCents(d);
    final payments = _payments(d);
    final small = TextStyle(fontSize: 15, color: palette.soft);
    return _BlocksCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        key: const Key('blocks-day-panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                sameDay(d.date, today) ? 'Today' : _shortDay(d.date),
                style: _blocksDisplay(18, palette.ink),
              ),
              Text(
                d.closingBalanceCents == null
                    ? 'No balance yet'
                    : 'Ends with ${_shortMoney(d.closingBalanceCents)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: d.lowBalance ? palette.negative : palette.soft,
                ),
              ),
            ],
          ),
          if (d.lowBalance && !d.date.isBefore(today))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_rounded,
                    size: 18,
                    color: palette.negative,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      projection.thresholdCents == 0
                          ? 'Below ${_shortMoney(0)}'
                          : 'Under your ${_shortMoney(projection.thresholdCents)} limit',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.negative,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (payments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nothing going in or out', style: small),
            )
          else
            for (final e in payments)
              _BlocksPaymentRow(
                leading: _CategoryChip(
                  category: e.category,
                  icon: _eventIcon(e),
                ),
                title: e.name,
                detail: (describe ?? _eventStatus)(e),
                amount: _shortMoney(e.amountCents, signed: true),
                positive: e.amountCents > 0,
                onTap: () => onOpenEvent(e),
              ),
          if (anchor != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                anchor == 0
                    ? 'You checked your balance on this day.'
                    : 'You checked your balance on this day. It was '
                          '${_shortMoney(anchor.abs())} '
                          '${anchor > 0 ? 'more' : 'less'} than expected.',
                style: small,
              ),
            ),
        ],
      ),
    );
  }
}

/// An amount without the currency sign, for the small calendar squares.
String _plainMoney(int cents) =>
    _shortMoney(cents).replaceFirst(_currencySymbol, '');
