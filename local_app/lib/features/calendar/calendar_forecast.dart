part of '../../main.dart';

class _ForecastMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final bool positive;
  final String? caption;

  const _ForecastMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.positive,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = positive ? scheme.tertiary : scheme.error;
    final muted = scheme.onSurfaceVariant;
    return SizedBox(
      width: 170,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 17, color: accent),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 6),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: accent,
                ),
              ),
              if (caption != null) ...[
                SizedBox(height: 2),
                Text(caption!, style: TextStyle(color: muted, fontSize: 9.5)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ForecastBalanceChart extends StatelessWidget {
  final ForecastProjection projection;
  const _ForecastBalanceChart({required this.projection});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final valid = projection.days
        .where((d) => d.closingBalanceCents != null)
        .toList();
    if (valid.isEmpty) {
      return Center(
        child: Text(
          'Add a balance check to start forecasting.',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    }
    var minBalance = valid.first.closingBalanceCents!;
    var maxBalance = minBalance;
    var resetCount = 0;
    for (final d in valid) {
      final value = d.closingBalanceCents!;
      if (value < minBalance) minBalance = value;
      if (value > maxBalance) maxBalance = value;
      if (d.events.any((e) => e.kind == 'balance_anchor')) resetCount++;
    }
    final semanticsLabel =
        'Balance forecast from ${_dateText(projection.start)} to '
        '${_dateText(projection.end)}. Projected closing balances range '
        'from ${_money(minBalance)} to ${_money(maxBalance)}. '
        'Low-balance threshold ${_money(projection.thresholdCents)}. '
        '$resetCount balance-check ${resetCount == 1 ? 'reset' : 'resets'} marked.';

    return Semantics(
      container: true,
      image: true,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: _ForecastBalancePainter(
            projection,
            border: theme.dividerColor,
            negative: scheme.error,
            secondary: scheme.secondary,
            positive: scheme.tertiary,
            muted: scheme.onSurfaceVariant,
          ),
          child: SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ForecastBalancePainter extends CustomPainter {
  final ForecastProjection projection;
  final Color border;
  final Color negative;
  final Color secondary;
  final Color positive;
  final Color muted;

  _ForecastBalancePainter(
    this.projection, {
    required this.border,
    required this.negative,
    required this.secondary,
    required this.positive,
    required this.muted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final valid = projection.days
        .where((d) => d.closingBalanceCents != null)
        .toList();
    if (valid.isEmpty) return;

    var minValue = valid.first.closingBalanceCents!.toDouble();
    var maxValue = minValue;
    for (final d in valid.skip(1)) {
      final v = d.closingBalanceCents!.toDouble();
      if (v < minValue) minValue = v;
      if (v > maxValue) maxValue = v;
    }
    final threshold = projection.thresholdCents.toDouble();
    if (threshold < minValue) minValue = threshold;
    if (threshold > maxValue) maxValue = threshold;
    if (maxValue == minValue) {
      maxValue += 10000;
      minValue -= 10000;
    }

    const left = 8.0, right = 8.0, top = 10.0, bottom = 18.0;
    final w = (size.width - left - right)
        .clamp(1.0, double.infinity)
        .toDouble();
    final h = (size.height - top - bottom)
        .clamp(1.0, double.infinity)
        .toDouble();
    double xFor(int index) =>
        left + (valid.length == 1 ? 0 : w * index / (valid.length - 1));
    double yFor(double value) =>
        top + h - (value - minValue) / (maxValue - minValue) * h;

    final grid = Paint()
      ..color = border.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = top + h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), grid);
    }

    final thresholdPaint = Paint()
      ..color = negative.withValues(alpha: 0.65)
      ..strokeWidth = 1.2;
    final thresholdY = yFor(threshold);
    canvas.drawLine(
      Offset(left, thresholdY),
      Offset(left + w, thresholdY),
      thresholdPaint,
    );

    final resetPaint = Paint()
      ..color = secondary.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (var i = 0; i < valid.length; i++) {
      if (valid[i].events.any((e) => e.kind == 'balance_anchor')) {
        final x = xFor(i);
        canvas.drawLine(Offset(x, top), Offset(x, top + h), resetPaint);
        canvas.drawCircle(
          Offset(x, yFor(valid[i].closingBalanceCents!.toDouble())),
          3.5,
          Paint()..color = secondary,
        );
      }
    }

    final path = Path();
    for (var i = 0; i < valid.length; i++) {
      final point = Offset(
        xFor(i),
        yFor(valid[i].closingBalanceCents!.toDouble()),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = positive
        ..strokeWidth = 2.3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final labelStyle = TextStyle(
      color: muted,
      fontSize: 9,
      fontWeight: FontWeight.w600,
    );
    final startPainter = TextPainter(
      text: TextSpan(text: _dateText(projection.start), style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    startPainter.paint(canvas, Offset(left, size.height - startPainter.height));

    final endPainter = TextPainter(
      text: TextSpan(text: _dateText(projection.end), style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    endPainter.paint(
      canvas,
      Offset(
        size.width - right - endPainter.width,
        size.height - endPainter.height,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _ForecastBalancePainter oldDelegate) {
    return oldDelegate.projection != projection;
  }
}

const _paymentCategories = [
  'Income',
  'Housing',
  'Utilities',
  'Food',
  'Transport',
  'Insurance',
  'Subscriptions',
  'Savings',
  'Debt',
  'Health',
  'Education',
  'Other',
];
const _paymentIconLabels = <String, String>{
  'repeat': 'General',
  'salary': 'Salary / work',
  'home': 'Home',
  'electricity': 'Electricity',
  'wifi': 'Internet / Wi-Fi',
  'phone': 'Phone',
  'car': 'Car / transport',
  'groceries': 'Groceries',
  'streaming': 'Streaming',
  'insurance': 'Insurance',
  'savings': 'Savings',
  'health': 'Health',
  'education': 'Education',
  'subscription': 'Subscription',
  'debt': 'Debt / credit',
};

IconData _paymentIcon(String key) {
  switch (key) {
    case 'salary':
      return Icons.work_rounded;
    case 'home':
      return Icons.home_rounded;
    case 'electricity':
      return Icons.bolt_rounded;
    case 'wifi':
      return Icons.wifi_rounded;
    case 'phone':
      return Icons.phone_android_rounded;
    case 'car':
      return Icons.directions_car_rounded;
    case 'groceries':
      return Icons.shopping_basket_rounded;
    case 'streaming':
      return Icons.play_circle_fill_rounded;
    case 'insurance':
      return Icons.shield_rounded;
    case 'savings':
      return Icons.savings_rounded;
    case 'health':
      return Icons.health_and_safety_rounded;
    case 'education':
      return Icons.school_rounded;
    case 'subscription':
      return Icons.subscriptions_rounded;
    case 'debt':
      return Icons.credit_card_rounded;
    default:
      return Icons.repeat_rounded;
  }
}
