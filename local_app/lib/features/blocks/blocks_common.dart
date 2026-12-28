part of '../../main.dart';

/// Shared building blocks for the Colour Blocks look.
class _BlocksPalette {
  final Brightness brightness;
  final Color ground;
  final Color card;
  final Color cardAlt;
  final Color ink;
  final Color soft;
  final Color primary;
  final Color negative;
  final Color positive;

  const _BlocksPalette({
    required this.brightness,
    required this.ground,
    required this.card,
    required this.cardAlt,
    required this.ink,
    required this.soft,
    required this.primary,
    required this.negative,
    required this.positive,
  });

  factory _BlocksPalette.of(BuildContext context) {
    final colors = moneyLayoutColors(context, colourBlocks);
    return _BlocksPalette(
      brightness: Theme.of(context).brightness,
      ground: colors.canvas,
      card: colors.surface,
      cardAlt: colors.surfaceAlt,
      ink: colors.onSurface,
      soft: colors.muted,
      primary: colors.primary,
      negative: colors.negative,
      positive: colors.positive,
    );
  }

  Color get hero => brightness == Brightness.dark
      ? const Color(0xFF3A45D6)
      : const Color(0xFF10183A);
  Color get action => const Color(0xFF3A45D6);
  Color get warning => const Color(0xFFF5C022);
  Color get good => const Color(0xFF0B7A5B);

  Color get selected => brightness == Brightness.dark
      ? const Color(0xFFF5C022)
      : const Color(0xFF10183A);

  Color get edge => brightness == Brightness.dark
      ? const Color(0xFF7F8BB8)
      : const Color(0xFF7D88AE);

  /// Thin lines between rows.
  Color get line => brightness == Brightness.dark
      ? const Color(0xFF38427A)
      : const Color(0xFFE1E6F3);

  /// Behind switches and folded sections.
  Color get track => brightness == Brightness.dark
      ? const Color(0xFF2C376B)
      : const Color(0xFFD3DAEC);

  Color category(String name) => categoryColour(name, brightness);
}

TextStyle _blocksDisplay(
  double size,
  Color color, {
  FontWeight weight = FontWeight.w800,
}) => TextStyle(
  fontFamily: 'Bricolage Grotesque',
  fontSize: size,
  fontWeight: weight,
  height: 1.12,
  letterSpacing: -0.3,
  color: color,
);

/// Whole pounds when there are no pennies, so amounts stay readable in small
/// calendar squares. Pennies are never rounded away.
String _shortMoney(int? cents, {bool signed = false}) {
  if (cents == null) return 'Not set';
  var text = _money(cents.abs());
  if (text.endsWith('.00')) text = text.substring(0, text.length - 3);
  if (cents < 0) return '−$text';
  return signed && cents > 0 ? '+$text' : text;
}

const _shortWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _monthOnly(DateTime d) => _monthName(d).split(' ').first;

String _shortDay(DateTime d) =>
    '${_shortWeekdays[d.weekday - 1]} ${d.day} ${_monthOnly(d).substring(0, 3)}';

String _shortDayWithYear(DateTime d) => d.year == DateTime.now().year
    ? '${d.day} ${_monthOnly(d)}'
    : '${d.day} ${_monthOnly(d)} ${d.year}';

class _FitText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Alignment alignment;
  const _FitText(
    this.text,
    this.style, {
    this.alignment = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, maxLines: 1, style: style),
  );
}

class _BlocksCard extends StatelessWidget {
  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const _BlocksCard({
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? _BlocksPalette.of(context).card,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: onTap == null
        ? Padding(padding: padding, child: child)
        : InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
  );
}

class _BlocksHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const _BlocksHeader(this.title, {this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: _blocksDisplay(30, palette.ink)),
        ),
        if (action != null) _AddButton(action!, onAction),
      ],
    );
  }
}

class _AddButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _AddButton(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: _BlocksPalette.of(context).action,
      foregroundColor: Colors.white,
    ),
    onPressed: onPressed,
    icon: const Icon(Icons.add_rounded),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

class _CategoryChip extends StatelessWidget {
  final String category;
  final IconData icon;
  const _CategoryChip({required this.category, required this.icon});

  @override
  Widget build(BuildContext context) {
    final color = _BlocksPalette.of(context).category(category);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, size: 23, color: moneyReadableForeground(color)),
    );
  }
}

/// A payment line: colour chip, name, detail and amount. The amount moves
/// below the name when large text leaves too little room beside it.
class _BlocksPaymentRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String detail;
  final String amount;
  final String? amountDetail;
  final VoidCallback? onTap;
  final bool struck;

  /// Money coming in is shown in green.
  final bool positive;
  final Widget? trailing;
  const _BlocksPaymentRow({
    required this.leading,
    required this.title,
    required this.detail,
    required this.amount,
    this.amountDetail,
    this.onTap,
    this.struck = false,
    this.positive = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final value = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: large
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          amount,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: positive ? palette.positive : palette.ink,
          ),
        ),
        if (amountDetail != null)
          Text(
            amountDetail!,
            style: TextStyle(fontSize: 13, color: palette.soft),
          ),
      ],
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                    decoration: struck ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: TextStyle(fontSize: 13, color: palette.soft),
                  ),
                if (large) value,
              ],
            ),
          ),
          if (!large) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: FittedBox(fit: BoxFit.scaleDown, child: value),
            ),
          ],
          ?trailing,
        ],
      ),
    );
    return onTap == null
        ? row
        : InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: row,
          );
  }
}

class _BlocksFact extends StatelessWidget {
  final String label;
  final String value;
  final String? detail;
  final Color? color;
  final VoidCallback? onTap;
  final double size;
  const _BlocksFact({
    required this.label,
    required this.value,
    this.detail,
    this.color,
    this.onTap,
    this.size = 23,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final foreground = color == null
        ? palette.ink
        : moneyReadableForeground(color!);
    final soft = color == null ? palette.soft : foreground;
    return _BlocksCard(
      color: color,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: soft,
            ),
          ),
          const SizedBox(height: 2),
          _FitText(value, _blocksDisplay(size, foreground)),
          if (detail != null)
            Text(detail!, style: TextStyle(fontSize: 13, color: soft)),
        ],
      ),
    );
  }
}

/// Places cards side by side at equal height.
class _BlocksPair extends StatelessWidget {
  final List<Widget> children;
  const _BlocksPair(this.children);

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: children[i]),
        ],
      ],
    ),
  );
}
