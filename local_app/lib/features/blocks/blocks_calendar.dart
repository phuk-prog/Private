part of '../../main.dart';

class _BlocksCalendar extends StatelessWidget {
  final MonthProjection projection;
  final DateTime selectedMonth;
  final DayProjection? selected;
  final IconData Function(MoneyEvent) eventIcon;
  final String Function(MoneyEvent) eventStatus;
  final VoidCallback onChooseMonth;
  final ValueChanged<int> onMoveMonth;
  final VoidCallback onToday;
  final ValueChanged<DateTime?> onAdd;
  final ValueChanged<DayProjection> onSelectDay;
  final ValueChanged<DayProjection> onDayMenu;
  final ValueChanged<DayProjection> onOpenDay;
  final ValueChanged<MoneyEvent> onOpenEvent;
  final ValueChanged<DateTime> onBalanceCheck;
  final VoidCallback onForecast;
  final _AccountsView accounts;

  const _BlocksCalendar({
    required this.projection,
    required this.selectedMonth,
    required this.selected,
    required this.eventIcon,
    required this.eventStatus,
    required this.onChooseMonth,
    required this.onMoveMonth,
    required this.onToday,
    required this.onAdd,
    required this.onSelectDay,
    required this.onDayMenu,
    required this.onOpenDay,
    required this.onOpenEvent,
    required this.onBalanceCheck,
    required this.onForecast,
    required this.accounts,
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
    return ListView(
      key: const Key('calendar-page-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (accounts.chips != null) ...[
          accounts.chips!,
          const SizedBox(height: 8),
        ],
        for (final banner in accounts.banners) ...[
          banner,
          const SizedBox(height: 8),
        ],
        _headline(palette, today, currentMonth),
        const SizedBox(height: 12),
        _monthRow(context, palette, currentMonth),
        const SizedBox(height: 4),
        _weekdays(palette),
        const SizedBox(height: 4),
        _grid(context, palette, today),
        const SizedBox(height: 12),
        _legend(palette),
        const SizedBox(height: 12),
        if (selected != null) _dayPanel(context, palette, selected!),
        const SizedBox(height: 8),
        accounts.card,
        const SizedBox(height: 8),
        _BlocksPair([
          _BlocksFact(
            label: 'Month opens at',
            value: _shortMoney(projection.openingBalanceCents),
          ),
          _BlocksFact(
            label: 'Month ends at',
            value: _shortMoney(projection.closingBalanceCents),
          ),
        ]),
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
        onTap: () => onBalanceCheck(currentMonth ? today : selectedMonth),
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
        size: 36,
      ),
      _BlocksFact(
        label:
            'Lowest, ${_shortWeekdays[lowestDate!.weekday - 1]} ${lowestDate.day}',
        value: _shortMoney(lowest),
        color: low ? palette.warning : palette.good,
        size: 36,
        onTap: currentMonth ? onForecast : null,
      ),
    ]);
  }

  Widget _monthRow(
    BuildContext context,
    _BlocksPalette palette,
    bool currentMonth,
  ) {
    final showYear = selectedMonth.year != DateTime.now().year;
    Widget arrow(IconData icon, String tooltip, int step) => IconButton(
      onPressed: () => onMoveMonth(step),
      icon: Icon(icon, size: 28, color: palette.ink),
      tooltip: tooltip,
    );
    return Row(
      key: const Key('calendar-month-selector'),
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: 'Choose month',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: onChooseMonth,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: _FitText(
                    showYear
                        ? _monthName(selectedMonth)
                        : _monthOnly(selectedMonth),
                    _blocksDisplay(30, palette.ink),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (!currentMonth)
          IconButton(
            onPressed: onToday,
            icon: Icon(Icons.today_rounded, color: palette.ink),
            tooltip: 'Today',
          ),
        arrow(Icons.chevron_left_rounded, 'Previous month', -1),
        arrow(Icons.chevron_right_rounded, 'Next month', 1),
        IconButton(
          style: IconButton.styleFrom(
            backgroundColor: palette.action,
            foregroundColor: Colors.white,
          ),
          onPressed: () => onAdd(null),
          icon: const Icon(Icons.add_rounded, color: Colors.white),
          tooltip: 'Add',
        ),
      ],
    );
  }

  Widget _weekdays(_BlocksPalette palette) => Row(
    key: const Key('calendar-weekday-header'),
    children: [
      for (final (i, name) in _shortWeekdays.indexed) ...[
        if (i > 0) const SizedBox(width: 4),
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
    final height = 24 + 44 * scale;
    return Column(
      children: [
        for (var row = 0; row * 7 < count; row++)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 4),
            child: Row(
              children: [
                for (var column = 0; column < 7; column++) ...[
                  if (column > 0) const SizedBox(width: 4),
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
    final net = dayAdjustmentCents(d);
    final isToday = sameDay(d.date, today);
    final isSelected = selected != null && sameDay(selected!.date, d.date);
    final hasAnchor = d.events.any((e) => e.kind == 'balance_anchor');
    final categories = <String>{
      for (final e in payments) normalisedCategory(e.category),
    }.toList();
    final background = categories.isEmpty
        ? palette.card
        : palette.category(categories.first);
    final foreground = categories.isEmpty
        ? palette.ink
        : moneyReadableForeground(background);
    final id = '${d.date.year}-${d.date.month}-${d.date.day}';
    final warn = d.lowBalance && !d.date.isBefore(today);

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
      hint: 'Tap to show this day. Long press for quick actions.',
      onTap: () => onSelectDay(d),
      onLongPress: () => onDayMenu(d),
      excludeSemantics: true,
      child: Container(
        key: ValueKey('calendar-day-surface-$id'),
        foregroundDecoration: isSelected || isToday
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: palette.ink,
                  width: isSelected ? 3 : 2,
                ),
              )
            : null,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('calendar-day-$id'),
            onTap: () => onSelectDay(d),
            onLongPress: () => onDayMenu(d),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 8, 3, 0),
                    child: Column(
                      children: [
                        Text(
                          '${d.date.day}',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                        if (payments.isNotEmpty || isToday)
                          _FitText(
                            payments.isEmpty
                                ? 'Today'
                                : _shortMoney(net, signed: true),
                            TextStyle(
                              fontSize: 12,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: foreground,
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
                      color: foreground,
                    ),
                  ),
                if (categories.length > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 11,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final name in categories.skip(1).take(3))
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

  Widget _dayPanel(
    BuildContext context,
    _BlocksPalette palette,
    DayProjection d,
  ) {
    final hasAnchor = d.events.any((e) => e.kind == 'balance_anchor');
    final payments = _payments(d);
    return _BlocksCard(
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
                '${_shortWeekdays[d.date.weekday - 1]} ${d.date.day} ${_monthOnly(d.date)}',
                style: _blocksDisplay(20, palette.ink, weight: FontWeight.w700),
              ),
              Text(
                d.closingBalanceCents == null
                    ? 'Balance not set'
                    : 'Ends at ${_shortMoney(d.closingBalanceCents)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: d.lowBalance ? palette.negative : palette.soft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (payments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Nothing going in or out',
                style: TextStyle(fontSize: 15, color: palette.soft),
              ),
            )
          else
            for (final e in payments)
              _BlocksPaymentRow(
                leading: _CategoryChip(
                  category: e.category,
                  icon: eventIcon(e),
                ),
                title: e.name,
                detail: eventStatus(e),
                amount: _shortMoney(e.amountCents, signed: true),
                onTap: () => onOpenEvent(e),
              ),
          if (hasAnchor)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'A balance check sets the balance for this day.',
                style: TextStyle(fontSize: 13, color: palette.soft),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => onAdd(d.date),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add to this day'),
              ),
              OutlinedButton(
                onPressed: () => onOpenDay(d),
                child: const Text('Day details'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
