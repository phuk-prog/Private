part of '../../main.dart';

/// Forecast view and the Calendar/Forecast/Activity switch.
extension _CalendarForecastView on _CalendarTabState {
  Widget _forecast(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final forecast = _forecastProjection();
    final upcoming = forecast.upcoming;
    final visible = upcoming.take(_forecastVisibleUpcomingCount).toList();
    final todayBalance = forecast.days.isEmpty
        ? forecast.openingBalanceCents
        : forecast.days.first.closingBalanceCents;
    final firstLow = forecast.firstLowBalanceDate;
    final projectedBalances = <int>[
      for (final d in forecast.days)
        if (d.closingBalanceCents != null) d.closingBalanceCents!,
    ];
    int? projectedMin;
    int? projectedMax;
    for (final value in projectedBalances) {
      projectedMin = projectedMin == null || value < projectedMin
          ? value
          : projectedMin;
      projectedMax = projectedMax == null || value > projectedMax
          ? value
          : projectedMax;
    }
    final resetCount = forecast.days
        .where((d) => d.events.any((e) => e.kind == 'balance_anchor'))
        .length;
    final hasProjection = projectedBalances.isNotEmpty;
    return ListView(
      padding: EdgeInsets.fromLTRB(10, 10, 10, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _forecastRangeLabel(),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
            Wrap(
              spacing: 5,
              children: [
                for (final m in [1, 3, 6, 12])
                  ChoiceChip(
                    label: Text(m == 1 ? '1M' : '${m}M'),
                    selected: forecastMonths == m,
                    onSelected: (_) => _update(() {
                      forecastMonths = m;
                      _forecastVisibleUpcomingCount = 80;
                    }),
                  ),
              ],
            ),
          ],
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Today's projected closing balance",
                  style: TextStyle(
                    color: colors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  _money(todayBalance),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Projected close ${_dateText(forecast.end)}: ${_money(forecast.closingBalanceCents)}',
                  style: TextStyle(color: colors.muted),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ForecastMetricCard(
              label: 'Money in',
              value: _money(forecast.moneyInCents),
              icon: Icons.south_west_rounded,
              positive: true,
            ),
            _ForecastMetricCard(
              label: 'Money out',
              value: _money(forecast.moneyOutCents),
              icon: Icons.north_east_rounded,
              positive: false,
            ),
            _ForecastMetricCard(
              label: 'Net movement',
              value:
                  '${forecast.netMovementCents >= 0 ? '+' : ''}${_money(forecast.netMovementCents)}',
              icon: Icons.swap_vert_rounded,
              positive: forecast.netMovementCents >= 0,
            ),
            _ForecastMetricCard(
              label: 'Lowest balance',
              value: _money(forecast.lowestBalanceCents),
              icon: Icons.south_rounded,
              positive:
                  forecast.lowestBalanceCents == null ||
                  forecast.lowestBalanceCents! >= forecast.thresholdCents,
              caption: forecast.lowestBalanceDate == null
                  ? null
                  : _dateText(forecast.lowestBalanceDate!),
            ),
          ],
        ),
        SizedBox(height: 10),
        Container(
          padding: EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: !hasProjection
                ? colors.secondary.withValues(alpha: 0.09)
                : (firstLow == null
                      ? colors.positive.withValues(alpha: 0.09)
                      : colors.negative.withValues(alpha: 0.11)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: !hasProjection
                  ? colors.secondary
                  : (firstLow == null ? colors.positive : colors.negative),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                !hasProjection
                    ? Icons.account_balance_wallet_outlined
                    : (firstLow == null
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded),
                color: !hasProjection
                    ? colors.secondary
                    : (firstLow == null ? colors.positive : colors.negative),
              ),
              SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !hasProjection
                          ? 'Balance check needed'
                          : (firstLow == null
                                ? 'No projected low-balance date'
                                : 'Projected low balance'),
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 2),
                    Text(
                      !hasProjection
                          ? 'Add a balance check so Money Calendar has a trusted starting point for the forecast.'
                          : (firstLow == null
                                ? 'Balance stays at or above ${_money(forecast.thresholdCents)} through ${_dateText(forecast.end)}.'
                                : 'First below ${_money(forecast.thresholdCents)}: ${_dateText(firstLow)}.'),
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 14, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance forecast',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 2),
                Text(
                  hasProjection
                      ? 'Projected range ${_money(projectedMin)} to ${_money(projectedMax)} • '
                            'low-balance threshold ${_money(forecast.thresholdCents)} • '
                            '$resetCount balance-check ${resetCount == 1 ? 'reset' : 'resets'}.'
                      : 'Add a balance check to start forecasting.',
                  style: TextStyle(color: colors.muted),
                ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    const Chip(
                      avatar: Icon(Icons.show_chart_rounded, size: 17),
                      label: Text('Projected closing balance'),
                    ),
                    Chip(
                      avatar: const Icon(
                        Icons.horizontal_rule_rounded,
                        size: 17,
                      ),
                      label: Text(
                        'Threshold ${_money(forecast.thresholdCents)}',
                      ),
                    ),
                    const Chip(
                      avatar: Icon(Icons.tune_rounded, size: 17),
                      label: Text('Balance-check reset marker'),
                    ),
                  ],
                ),
                SizedBox(height: 12),
                SizedBox(
                  height: 220,
                  child: _ForecastBalanceChart(projection: forecast),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Upcoming',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      '${upcoming.length}',
                      style: TextStyle(
                        color: colors.muted,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 3),
                Text(
                  'Tap an item to open its source.',
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No scheduled movements in this period.',
                        style: TextStyle(color: colors.muted),
                      ),
                    ),
                  )
                else
                  for (final e in visible)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () => _openForecastSource(e),
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color:
                              (e.kind == 'balance_anchor'
                                      ? colors.secondary
                                      : (e.amountCents >= 0
                                            ? colors.positive
                                            : colors.negative))
                                  .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          e.kind == 'balance_anchor'
                              ? Icons.tune_rounded
                              : _eventIcon(e),
                          size: 20,
                          color: e.kind == 'balance_anchor'
                              ? colors.secondary
                              : (e.amountCents >= 0
                                    ? colors.positive
                                    : colors.negative),
                        ),
                      ),
                      title: Text(
                        e.name,
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${_dateText(e.date)} • ${_eventStatus(e)}',
                        style: TextStyle(color: colors.muted, fontSize: 11),
                      ),
                      trailing: e.kind == 'balance_anchor'
                          ? Text(
                              'RESET',
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            )
                          : Text(
                              '${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}',
                              style: TextStyle(
                                color: e.amountCents >= 0
                                    ? colors.positive
                                    : colors.negative,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                    ),
                if (upcoming.length > visible.length)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _update(() {
                        _forecastVisibleUpcomingCount += 80;
                      }),
                      icon: const Icon(Icons.expand_more),
                      label: Text(
                        'Show next ${(upcoming.length - visible.length) > 80 ? 80 : (upcoming.length - visible.length)} '
                        'of ${upcoming.length - visible.length} remaining',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _forecastModeSwitch() {
    final selected = showingActivity
        ? 'activity'
        : showingForecast
        ? 'forecast'
        : 'calendar';
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: SegmentedButton<String>(
              key: const Key('calendar-mode-switch'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'calendar', label: Text('Calendar')),
                ButtonSegment(value: 'forecast', label: Text('Forecast')),
                ButtonSegment(value: 'activity', label: Text('Activity')),
              ],
              selected: {selected},
              onSelectionChanged: (selection) {
                final next = selection.first;
                _update(() {
                  showingForecast = next == 'forecast';
                  showingActivity = next == 'activity';
                });
              },
            ),
          ),
        ),
      ),
    );
  }
}
