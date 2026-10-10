part of '../../main.dart';

/// Month grid: header, weekday row, day cells and monthly balances.
extension _CalendarGrid on _CalendarTabState {
  Widget _calendar(BuildContext context, {required bool wide}) {
    final projection = widget.projection;
    final selectedMonth = widget.selectedMonth;
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final panelRadius = (layout.radius + 2).clamp(3.0, 32.0).toDouble();
    var cellRadius = (layout.radius * 0.72).clamp(1.0, 20.0).toDouble();
    if (layout.calendarStructure == MoneyCalendarStructure.ledger) {
      cellRadius = 1;
    }
    if (layout.calendarStructure == MoneyCalendarStructure.planner) {
      cellRadius = 5;
    }
    if (layout.calendarStructure == MoneyCalendarStructure.minimal) {
      cellRadius = 7;
    }
    final totalRadius = (layout.buttonRadius * 0.5).clamp(1.0, 15.0).toDouble();
    final panelColor = layout.glassSurface
        ? colors.surface.withValues(alpha: 0.86)
        : colors.surface;
    final lowWarning = moneyReadableHighlight(
      const Color(0xFFF2C94C),
      panelColor,
      alternateBackground: colors.surfaceAlt,
      minimumRatio: 3,
    );
    const todayFill = Color(0xFFDDF3E1);
    final todayBorder = moneyReadableHighlight(
      const Color(0xFF4A9B5B),
      panelColor,
      alternateBackground: colors.surfaceAlt,
      minimumRatio: 3,
    );
    final firstWeekday = DateTime(
      selectedMonth.year,
      selectedMonth.month,
      1,
    ).weekday;
    final now = DateTime.now();
    final todayDate = day(now);
    final currentMonth =
        selectedMonth.year == now.year && selectedMonth.month == now.month;
    final gridItemCount = (firstWeekday - 1) + projection.days.length;
    final gridRows = (gridItemCount / 7).ceil();
    final showMonthBarAdd =
        layout.addPlacement == MoneyAddPlacement.monthBar ||
        layout.addPlacement == MoneyAddPlacement.openingCard ||
        layout.addPlacement == MoneyAddPlacement.closingCard;

    final monthSelector = Container(
      key: const Key('calendar-month-selector'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: panelColor,
        borderRadius: BorderRadius.circular(
          layout.radius.clamp(3.0, 30.0).toDouble(),
        ),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => widget.onMonthChanged(
              DateTime(selectedMonth.year, selectedMonth.month - 1, 1),
            ),
            icon: Icon(Icons.chevron_left, color: colors.muted),
            tooltip: 'Previous month',
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Choose month',
                  child: TextButton(
                    onPressed: _showMonthPicker,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _monthName(selectedMonth),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  color: colors.onSurface,
                                ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          color: colors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (currentMonth)
                  Text(
                    'CURRENT MONTH',
                    style: TextStyle(
                      fontSize: 8,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: colors.secondary,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => widget.onMonthChanged(
              DateTime(selectedMonth.year, selectedMonth.month + 1, 1),
            ),
            icon: Icon(Icons.chevron_right, color: colors.muted),
            tooltip: 'Next month',
          ),
          IconButton(
            onPressed: _goToToday,
            icon: Icon(Icons.my_location_rounded, color: colors.secondary),
            tooltip: 'Today',
          ),
          if (showMonthBarAdd)
            IconButton.filledTonal(
              onPressed: () => _showAddMenu(_defaultAddDate()),
              icon: const Icon(Icons.add_rounded),
              tooltip: 'Add',
            ),
        ],
      ),
    );

    Widget monthlyBalance(String label, int? amount, {bool opening = false}) {
      return Container(
        padding: EdgeInsets.all(wide ? 14 : 10),
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(panelRadius),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: colors.muted,
                fontSize: wide ? 12 : 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _money(amount),
                  style: TextStyle(
                    color:
                        amount != null &&
                            amount < (opening ? 0 : projection.thresholdCents)
                        ? colors.negative
                        : opening
                        ? colors.onSurface
                        : colors.positive,
                    fontSize: wide ? 24 : 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            if (opening && amount == null) ...[
              Text(
                'No balance entered yet',
                style: TextStyle(color: colors.muted, fontSize: 10.5),
              ),
              TextButton(
                onPressed: () =>
                    widget.onBalanceCheckRequested(_defaultAddDate()),
                child: const Text('Add balance check'),
              ),
            ],
          ],
        ),
      );
    }

    final textScaler = MediaQuery.textScalerOf(context);
    Size measureCellText(String text, double fontSize, {double? height}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(
            TextStyle(
              fontSize: fontSize,
              height: height,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: textScaler,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final dateSize = measureCellText('31', wide ? 13 : 11);
    final balanceSize = measureCellText('Balance', wide ? 9.5 : 9, height: 1);
    final amountSize = measureCellText('£0.00', wide ? 11 : 10, height: 1);
    final badgeHeight = wide ? 24.0 : 20.0;
    final outerWidth = (wide ? 14.0 : 10.0) + 4.4;
    final headerWidth = dateSize.width + badgeHeight + 4 + 11;
    final balanceWidth = balanceSize.width + (wide ? 12 : 8);
    final readableWidth =
        (headerWidth > balanceWidth ? headerWidth : balanceWidth) + outerWidth;
    final scaledCellText = textScaler.scale(10);
    final largeCalendarText = scaledCellText > 13.5;
    final presetMinDayWidth = largeCalendarText
        ? 84.0
        : wide
        ? 76.0
        : 72.0;
    final minDayWidth = readableWidth > presetMinDayWidth
        ? readableWidth
        : presetMinDayWidth;
    const spacing = 4.0;

    final content = ListView(
      key: const Key('calendar-page-scroll'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 86),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final naturalWidth = (minDayWidth * 7) + (spacing * 6);
            final calendarWidth = constraints.maxWidth < naturalWidth
                ? naturalWidth
                : constraints.maxWidth;
            final cellWidth = (calendarWidth - (spacing * 6)) / 7;
            final compactAspectRatio =
                layout.calendarStructure == MoneyCalendarStructure.bento
                ? 0.72
                : layout.calendarStructure == MoneyCalendarStructure.planner
                ? 0.74
                : layout.calendarStructure == MoneyCalendarStructure.minimal
                ? 0.80
                : 0.76;
            final baseAspectRatio = wide ? 0.94 : compactAspectRatio;
            // Size the summary from rendered font metrics and text scaling.
            // Long amounts fit horizontally; date and Balance stay readable.
            final headerHeight = dateSize.height > badgeHeight
                ? dateSize.height
                : badgeHeight;
            final summaryHeight =
                headerHeight +
                amountSize.height * 2 +
                balanceSize.height +
                (wide ? 32 : 28);
            final presetHeight = cellWidth / baseAspectRatio;
            final preferredHeight = largeCalendarText
                ? presetHeight
                : presetHeight.clamp(48.0, 119.0).toDouble();
            final cellHeight = summaryHeight > preferredHeight
                ? summaryHeight
                : preferredHeight;
            final effectiveGridAspectRatio = cellWidth / cellHeight;
            final gridHeight =
                (gridRows * (cellWidth / effectiveGridAspectRatio)) +
                ((gridRows - 1) * spacing);
            final viewportHeight = gridHeight;

            return Semantics(
              container: true,
              label:
                  'Calendar grid. Swipe left or right to see more weekdays when needed.',
              child: SingleChildScrollView(
                key: const Key('calendar-horizontal-scroll'),
                controller: _calendarHorizontalController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: calendarWidth,
                  height: viewportHeight,
                  child: GridView.builder(
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      childAspectRatio: effectiveGridAspectRatio,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                    ),
                    itemCount: gridItemCount,
                    itemBuilder: (context, index) {
                      if (index < firstWeekday - 1) {
                        return const SizedBox.shrink();
                      }
                      final d = projection.days[index - (firstWeekday - 1)];
                      final today = sameDay(d.date, todayDate);
                      final future = d.date.isAfter(todayDate);
                      final selected =
                          selectedDayDate != null &&
                          sameDay(d.date, selectedDayDate!);
                      final low = d.lowBalance;
                      final movement = dayAdjustmentCents(d);
                      final hasAnchor = _anchorFor(d.date) != null;
                      final events = d.events
                          .where((e) => e.kind != 'balance_anchor')
                          .toList();
                      var plannedCount = 0;
                      var recordedCount = 0;
                      var scheduledCount = 0;
                      for (final event in events) {
                        final status = _eventStatus(event);
                        if (status.startsWith('Recorded')) {
                          recordedCount++;
                        } else if (status.startsWith('Planned')) {
                          plannedCount++;
                        } else {
                          scheduledCount++;
                        }
                      }
                      final semantics = StringBuffer()
                        ..write('${_dateText(d.date)}. ')
                        ..write(
                          d.closingBalanceCents == null
                              ? 'End-of-day balance unknown.'
                              : 'End-of-day balance ${_money(d.closingBalanceCents)}.',
                        )
                        ..write(
                          ' Total adjustment ${movement >= 0 ? '+' : ''}${_money(movement)}.',
                        )
                        ..write(
                          ' ${events.length} ${events.length == 1 ? 'payment' : 'payments'}.',
                        );
                      if (recordedCount > 0) {
                        semantics.write(' $recordedCount recorded.');
                      }
                      if (plannedCount > 0) {
                        semantics.write(' $plannedCount planned.');
                      }
                      if (scheduledCount > 0) {
                        semantics.write(' $scheduledCount scheduled.');
                      }
                      if (hasAnchor) {
                        semantics.write(
                          ' Balance check recorded; running balance resets here.',
                        );
                      } else {
                        semantics.write(
                          ' Net movement ${movement >= 0 ? '+' : ''}${_money(movement)}.',
                        );
                      }
                      if (low) {
                        semantics.write(' Low balance: below threshold.');
                      }

                      final cellBackground = today
                          ? todayFill
                          : future
                          ? colors.surfaceAlt.withValues(alpha: 0.78)
                          : panelColor;
                      final cellForeground = today
                          ? moneyReadableForeground(todayFill)
                          : (future ? colors.muted : colors.onSurface);
                      final borderColor = low
                          ? lowWarning
                          : today
                          ? todayBorder
                          : colors.border;

                      return Semantics(
                        container: true,
                        button: true,
                        selected: wide && selected,
                        label: semantics.toString(),
                        hint:
                            'Tap to open day details. Long press for quick actions.',
                        child: InkWell(
                          key: ValueKey(
                            'calendar-day-${d.date.year}-${d.date.month}-${d.date.day}',
                          ),
                          borderRadius: BorderRadius.circular(cellRadius),
                          onTap: () {
                            _update(() => selectedDayDate = d.date);
                            if (!wide) _showDayDialog(d);
                          },
                          onLongPress: () => _showDayQuickMenu(d, wide: wide),
                          child: Container(
                            key: ValueKey(
                              'calendar-day-surface-${d.date.year}-${d.date.month}-${d.date.day}',
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: wide ? 7 : 5,
                              vertical: wide ? 5 : 4,
                            ),
                            decoration: BoxDecoration(
                              color: cellBackground,
                              borderRadius: BorderRadius.circular(cellRadius),
                              border: Border.all(
                                color: borderColor,
                                width: low ? 2.2 : (today ? 1.6 : 1),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '${d.date.day}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: wide ? 13 : 11,
                                        fontWeight: FontWeight.w900,
                                        color: cellForeground,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    ExcludeSemantics(
                                      child: Container(
                                        key: ValueKey(
                                          'calendar-payment-count-${d.date.year}-${d.date.month}-${d.date.day}',
                                        ),
                                        width: wide ? 24 : 20,
                                        height: wide ? 24 : 20,
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: colors.dayTotal,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            '${events.length}',
                                            style: TextStyle(
                                              color: colors.onDayTotal,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    if (hasAnchor)
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 11,
                                        color: today
                                            ? cellForeground
                                            : colors.secondary,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                SizedBox(
                                  width: double.infinity,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Adj ${movement >= 0 ? '+' : ''}${_money(movement)}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: wide ? 11 : 10,
                                        height: 1,
                                        color: movement > 0
                                            ? colors.positive
                                            : movement < 0
                                            ? colors.negative
                                            : cellForeground,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  width: double.infinity,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: wide ? 6 : 4,
                                    vertical: wide ? 4 : 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.dayTotal,
                                    borderRadius: BorderRadius.circular(
                                      totalRadius,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Balance',
                                        style: TextStyle(
                                          fontSize: wide ? 9.5 : 9,
                                          height: 1,
                                          color: colors.onDayTotal,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          _money(d.closingBalanceCents),
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: wide ? 11 : 10,
                                            height: 1,
                                            fontWeight: FontWeight.w900,
                                            color: colors.onDayTotal,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: monthlyBalance(
                'Monthly opening balance',
                projection.openingBalanceCents,
                opening: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: monthlyBalance(
                'Monthly closing balance',
                projection.closingBalanceCents,
              ),
            ),
          ],
        ),
      ],
    );

    final floating =
        layout.addPlacement == MoneyAddPlacement.floatingRight ||
        layout.addPlacement == MoneyAddPlacement.floatingCenter;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = (constraints.maxWidth - 20)
            .clamp(0.0, double.infinity)
            .toDouble();
        final naturalWidth = (minDayWidth * 7) + (spacing * 6);
        final calendarWidth = availableWidth < naturalWidth
            ? naturalWidth
            : availableWidth;
        final weekdayHeight = largeCalendarText ? 42.0 : 34.0;

        final weekdayHeader = Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(cellRadius.clamp(1.0, 10.0)),
            child: SingleChildScrollView(
              key: const Key('calendar-weekday-scroll'),
              controller: _calendarWeekdayController,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: calendarWidth,
                height: weekdayHeight,
                child: Container(
                  key: const Key('calendar-weekday-header'),
                  decoration: BoxDecoration(
                    color: colors.dayTotal,
                    borderRadius: BorderRadius.circular(
                      cellRadius.clamp(1.0, 10.0),
                    ),
                  ),
                  child: Row(
                    children: [
                      for (final weekday in const [
                        'Mon',
                        'Tue',
                        'Wed',
                        'Thu',
                        'Fri',
                        'Sat',
                        'Sun',
                      ]) ...[
                        if (weekday != 'Mon') const SizedBox(width: spacing),
                        SizedBox(
                          width: (calendarWidth - (spacing * 6)) / 7,
                          child: Center(
                            child: Text(
                              weekday,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.onDayTotal,
                                fontSize: largeCalendarText ? 11 : 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: monthSelector,
            ),
            weekdayHeader,
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: content),
                  if (floating)
                    Positioned(
                      left:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? 0
                          : null,
                      right:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? 0
                          : 18,
                      bottom: 18,
                      child:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? Center(
                              child: FloatingActionButton(
                                heroTag: wide
                                    ? 'calendar_add_wide'
                                    : 'calendar_add',
                                tooltip: 'Add',
                                onPressed: () =>
                                    _showAddMenu(_defaultAddDate()),
                                child: const Icon(Icons.add_rounded),
                              ),
                            )
                          : FloatingActionButton(
                              heroTag: wide
                                  ? 'calendar_add_wide'
                                  : 'calendar_add',
                              tooltip: 'Add',
                              onPressed: () => _showAddMenu(_defaultAddDate()),
                              child: const Icon(Icons.add_rounded),
                            ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
