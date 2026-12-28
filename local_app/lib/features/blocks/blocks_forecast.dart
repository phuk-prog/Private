part of '../../main.dart';

class _BlocksForecast extends StatelessWidget {
  final ForecastProjection forecast;
  final int months;
  final int visibleCount;
  final IconData Function(MoneyEvent) eventIcon;
  final ValueChanged<int> onMonths;
  final VoidCallback onShowMore;
  final ValueChanged<MoneyEvent> onOpenEvent;
  final VoidCallback onBalanceCheck;
  final _AccountsView accounts;

  const _BlocksForecast({
    required this.forecast,
    required this.months,
    required this.visibleCount,
    required this.eventIcon,
    required this.onMonths,
    required this.onShowMore,
    required this.onOpenEvent,
    required this.onBalanceCheck,
    required this.accounts,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final closing = <DateTime, int?>{
      for (final d in forecast.days) day(d.date): d.closingBalanceCents,
    };
    final upcoming = forecast.upcoming
        .where((e) => e.kind != 'balance_anchor')
        .toList();
    final visible = upcoming.take(visibleCount).toList();
    final remaining = upcoming.length - visible.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const _BlocksHeader('Forecast'),
        const SizedBox(height: 8),
        if (accounts.chips != null) accounts.chips!,
        Wrap(
          spacing: 8,
          children: [
            for (final m in const [1, 3, 6, 12])
              ChoiceChip(
                label: Text(m == 1 ? '1 month' : '$m months'),
                selected: months == m,
                onSelected: (_) => onMonths(m),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _message(palette),
        const SizedBox(height: 8),
        accounts.card,
        const SizedBox(height: 8),
        _BlocksCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your balance',
                style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 210,
                width: double.infinity,
                child: _BlocksBalanceChart(forecast: forecast),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _BlocksPair([
          _BlocksFact(
            label: 'Money in',
            value: _shortMoney(forecast.moneyInCents),
          ),
          _BlocksFact(
            label: 'Money out',
            value: _shortMoney(forecast.moneyOutCents),
          ),
          _BlocksFact(
            label: 'Ends at',
            value: _shortMoney(forecast.closingBalanceCents),
          ),
        ]),
        const SizedBox(height: 8),
        _BlocksCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Coming up',
                style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Nothing is scheduled in this period.',
                    style: TextStyle(fontSize: 15, color: palette.soft),
                  ),
                ),
              for (final e in visible)
                _BlocksPaymentRow(
                  leading: _CategoryChip(
                    category: e.category,
                    icon: eventIcon(e),
                  ),
                  title: e.name,
                  detail: _shortDay(e.date),
                  amount: _shortMoney(e.amountCents, signed: true),
                  amountDetail: closing[day(e.date)] == null
                      ? null
                      : '${_shortMoney(closing[day(e.date)])} left',
                  onTap: () => onOpenEvent(e),
                ),
              if (remaining > 0)
                TextButton.icon(
                  onPressed: onShowMore,
                  icon: const Icon(Icons.expand_more),
                  label: Text(
                    'Show ${remaining > 80 ? 80 : remaining} more payments',
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _message(_BlocksPalette palette) {
    final lowest = forecast.lowestBalanceCents;
    final lowestDate = forecast.lowestBalanceDate;
    final limit = _shortMoney(forecast.thresholdCents);
    String title, detail;
    var color = palette.good;
    VoidCallback? onTap;
    if (lowest == null || lowestDate == null) {
      title = 'Add your balance';
      detail =
          'Money Calendar needs a starting balance before it can forecast.';
      color = palette.hero;
      onTap = onBalanceCheck;
    } else if (forecast.firstLowBalanceDate != null) {
      color = palette.warning;
      title = 'Down to ${_shortMoney(lowest)} on ${_shortDay(lowestDate)}';
      detail =
          'That is ${_shortMoney(forecast.thresholdCents - lowest)} under your '
          '$limit low-balance limit.';
      for (final e in forecast.upcoming) {
        if (e.amountCents > 0 &&
            e.kind != 'balance_anchor' &&
            e.date.isAfter(lowestDate)) {
          detail += ' ${e.name} is due on ${_shortDay(e.date)}.';
          break;
        }
      }
    } else {
      title = 'You stay above $limit';
      detail =
          'Your lowest point is ${_shortMoney(lowest)} on ${_shortDay(lowestDate)}.';
    }
    final foreground = moneyReadableForeground(color);
    return _BlocksCard(
      color: color,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _blocksDisplay(24, foreground)),
          const SizedBox(height: 4),
          Text(
            detail,
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _BlocksBalanceChart extends StatelessWidget {
  final ForecastProjection forecast;
  const _BlocksBalanceChart({required this.forecast});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final values = [
      for (final d in forecast.days)
        if (d.closingBalanceCents != null) d,
    ];
    if (values.isEmpty) {
      return Center(
        child: Text(
          'Add a balance check to start forecasting.',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.soft),
        ),
      );
    }
    return Semantics(
      container: true,
      image: true,
      label:
          'Balance from ${_dateText(forecast.start)} to ${_dateText(forecast.end)}. '
          'Starts at ${_money(values.first.closingBalanceCents)}, lowest '
          '${_money(forecast.lowestBalanceCents)}, ends at '
          '${_money(forecast.closingBalanceCents)}.',
      child: ExcludeSemantics(
        child: CustomPaint(
          size: Size.infinite,
          painter: _BlocksBalancePainter(
            days: values,
            threshold: forecast.thresholdCents,
            line: palette.primary,
            limit: palette.negative,
            ink: palette.ink,
            soft: palette.soft,
            marker: palette.warning,
          ),
        ),
      ),
    );
  }
}

class _BlocksBalancePainter extends CustomPainter {
  final List<DayProjection> days;
  final int threshold;
  final Color line, limit, ink, soft, marker;

  const _BlocksBalancePainter({
    required this.days,
    required this.threshold,
    required this.line,
    required this.limit,
    required this.ink,
    required this.soft,
    required this.marker,
  });

  TextPainter _text(String text, Color color, double size) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Figtree',
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final balances = [for (final d in days) d.closingBalanceCents!];
    var low = threshold < 0 ? threshold : 0;
    var high = threshold;
    var lowestIndex = 0;
    for (var i = 0; i < balances.length; i++) {
      if (balances[i] < low) low = balances[i];
      if (balances[i] > high) high = balances[i];
      if (balances[i] < balances[lowestIndex]) lowestIndex = i;
    }
    if (high == low) high = low + 10000;
    const top = 26.0, bottom = 30.0;
    final height = size.height - top - bottom;
    final step = size.width / days.length;
    double y(num value) => top + height - (value - low) / (high - low) * height;

    final path = Path()..moveTo(0, y(balances.first));
    for (var i = 0; i < balances.length; i++) {
      path
        ..lineTo(i * step, y(balances[i]))
        ..lineTo((i + 1) * step, y(balances[i]));
    }
    final area = Path.from(path)
      ..lineTo(size.width, top + height)
      ..lineTo(0, top + height)
      ..close();
    canvas.drawPath(area, Paint()..color = line.withValues(alpha: 0.16));

    final dash = Paint()
      ..color = limit
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, y(threshold)),
        Offset(x + 5, y(threshold)),
        dash,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeJoin = StrokeJoin.round,
    );

    final point = Offset((lowestIndex + 0.5) * step, y(balances[lowestIndex]));
    canvas
      ..drawCircle(point, 8, Paint()..color = ink)
      ..drawCircle(point, 5.5, Paint()..color = marker);
    final label = _text(_shortMoney(balances[lowestIndex]), ink, 14);
    label.paint(
      canvas,
      Offset(
        (point.dx - label.width / 2)
            .clamp(0.0, (size.width - label.width).clamp(0.0, size.width))
            .toDouble(),
        point.dy - 12 - label.height,
      ),
    );

    final first = _text(_shortDay(days.first.date), soft, 13);
    first.paint(canvas, Offset(0, size.height - first.height));
    final last = _text(_shortDay(days.last.date), soft, 13);
    last.paint(
      canvas,
      Offset(size.width - last.width, size.height - last.height),
    );
  }

  @override
  bool shouldRepaint(covariant _BlocksBalancePainter old) =>
      old.days != days ||
      old.threshold != threshold ||
      old.line != line ||
      old.ink != ink;
}
