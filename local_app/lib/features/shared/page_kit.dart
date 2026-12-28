part of '../../main.dart';

/// Shared by every screen. Pages save through [store], then call [changed] so
/// each open screen redraws from the same data.
class _Hub extends ChangeNotifier {
  final LocalDatabase store;
  _Hub({required this.store});

  void changed() => notifyListeners();
}

Future<T?> _openPage<T>(BuildContext context, String name, Widget page) {
  // A message left on screen would cover the button at the bottom of the page.
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  return Navigator.of(context).push<T>(
    moneyPageRoute<T>(
      settings: RouteSettings(name: name),
      builder: (_) => page,
    ),
  );
}

/// False once a form has closed, so a second tap cannot save it again.
bool _stillOpen(State state) =>
    state.mounted && (ModalRoute.of(state.context)?.isCurrent ?? false);

void _say(BuildContext context, String message, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        persist: false,
        duration: Duration(seconds: action == null ? 3 : 8),
      ),
    );
}

bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

/// Keeps phone-sized content readable on tablets and in landscape.
class _Centered extends StatelessWidget {
  final Widget child;
  const _Centered({required this.child});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: child,
    ),
  );
}

/// The body of a main tab: a big title with at most one button beside it.
class _TabPage extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final List<Widget> children;
  final Key? scrollKey;
  const _TabPage({
    required this.title,
    this.action,
    this.onAction,
    required this.children,
    this.scrollKey,
  });

  @override
  Widget build(BuildContext context) => _Centered(
    child: SingleChildScrollView(
      key: scrollKey,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          _BlocksHeader(title, action: action, onAction: onAction),
          ...children,
        ]),
      ),
    ),
  );
}

List<Widget> _spaced(List<Widget> children, {double gap = 12}) => [
  for (final (i, child) in children.indexed) ...[
    if (i > 0) SizedBox(height: gap),
    child,
  ],
];

/// A full page with a back arrow and, for forms, one save button that stays
/// at the bottom of the screen.
class _Page extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final String? action;
  final VoidCallback? onAction;

  /// True while a form holds changes that would be lost by going back.
  final bool unsaved;
  const _Page({
    required this.title,
    required this.children,
    this.bottom,
    this.unsaved = false,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return PopScope<Object?>(
      canPop: !unsaved,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirm(
          context,
          title: 'Discard unsaved changes?',
          message: 'What you entered has not been saved.',
          action: 'Discard',
          cancel: 'Keep editing',
        );
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: _Centered(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: _blocksDisplay(25, palette.ink),
                          ),
                        ),
                      ),
                      if (action != null) ...[
                        const SizedBox(width: 8),
                        _AddButton(action!, onAction),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _spaced(children),
                    ),
                  ),
                ),
                if (bottom != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: bottom,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _BigButton(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: _BlocksPalette.of(context).action,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
    ),
    onPressed: onPressed,
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    ),
  );
}

/// A quieter button for less common actions.
class _SoftButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool danger;
  const _SoftButton(this.label, this.onPressed, {this.danger = false});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: palette.card,
        foregroundColor: danger ? palette.negative : palette.ink,
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      onPressed: onPressed,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// A white card whose rows are separated by thin lines.
class _RowsCard extends StatelessWidget {
  final List<Widget> rows;
  const _RowsCard(this.rows);

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return _BlocksCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: palette.line),
            row,
          ],
        ],
      ),
    );
  }
}

/// One line that opens something: a title, a short detail and an arrow.
class _LinkRow extends StatelessWidget {
  final String title;
  final String? detail;
  final IconData? warning;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _LinkRow(
    this.title, {
    this.detail,
    this.warning,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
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
                        if (detail != null)
                          Text(
                            detail!,
                            style: TextStyle(fontSize: 14, color: palette.soft),
                          ),
                      ],
                    ),
                  ),
                  if (warning != null) ...[
                    const SizedBox(width: 8),
                    Icon(
                      warning,
                      size: 22,
                      color: palette.negative,
                      semanticLabel: 'Needs attention',
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (trailing != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth:
                            math.min(MediaQuery.sizeOf(context).width, 640) *
                            0.5,
                      ),
                      child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
                    )
                  else if (onTap != null)
                    Icon(Icons.chevron_right_rounded, color: palette.soft),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  final String text;
  const _ErrorLine(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: _BlocksPalette.of(context).negative,
        ),
      ),
    ),
  );
}

/// Keeps a long label from squeezing out the value beside it.
class _RowLabel extends StatelessWidget {
  final Widget label;
  const _RowLabel(this.label);

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: math.min(MediaQuery.sizeOf(context).width, 640) * 0.5,
    ),
    child: label,
  );
}

/// A form line with a value that is chosen rather than typed.
class _ChoiceRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  final String? error;
  const _ChoiceRow(this.label, this.value, this.onTap, {this.error});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final large = _largeText(context);
    final name = Text(
      label,
      style: TextStyle(fontSize: 16, color: palette.soft),
    );
    final chosen = Text(
      value,
      textAlign: large ? TextAlign.start : TextAlign.end,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: palette.ink,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: onTap != null,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 58),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      if (large)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [name, chosen],
                          ),
                        )
                      else ...[
                        _RowLabel(name),
                        const SizedBox(width: 12),
                        Expanded(child: chosen),
                      ],
                      if (onTap != null) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 22,
                          color: palette.soft,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error != null) _ErrorLine(error!),
      ],
    );
  }
}

/// A form line that is typed into.
class _TypeRow extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final FocusNode? focus;
  final String? hint;
  final String? error;
  final TextInputType? keyboard;
  const _TypeRow(
    this.label,
    this.controller, {
    this.focus,
    this.hint,
    this.error,
    this.keyboard,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final large = _largeText(context);
    final name = ExcludeSemantics(
      child: Text(label, style: TextStyle(fontSize: 16, color: palette.soft)),
    );
    final input = Semantics(
      label: label,
      child: TextField(
        key: ValueKey('field-$label'),
        controller: controller,
        focusNode: focus,
        keyboardType: keyboard,
        textCapitalization: keyboard == null
            ? TextCapitalization.sentences
            : TextCapitalization.none,
        textAlign: large ? TextAlign.start : TextAlign.end,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: palette.soft,
          ),
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 16),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: palette.primary, width: 2),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: large
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [name, input],
                  ),
                )
              : Row(
                  children: [
                    _RowLabel(name),
                    const SizedBox(width: 12),
                    Expanded(child: input),
                  ],
                ),
        ),
        if (error != null) _ErrorLine(error!),
      ],
    );
  }
}

/// The amount at the top of a form, shown large.
class _AmountCard extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final FocusNode? focus;
  final String? error;
  final bool readOnly;
  final String? note;
  const _AmountCard(
    this.label,
    this.controller, {
    this.focus,
    this.error,
    this.readOnly = false,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final style = _blocksDisplay(42, palette.ink);
    return _BlocksCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.soft,
              ),
            ),
          ),
          Row(
            children: [
              ExcludeSemantics(child: Text(_currencySymbol, style: style)),
              Expanded(
                child: Semantics(
                  label: label,
                  child: TextField(
                    key: const ValueKey('field-amount'),
                    controller: controller,
                    focusNode: focus,
                    readOnly: readOnly,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: style,
                    decoration: InputDecoration(
                      hintText: '0.00',
                      hintStyle: style.copyWith(color: palette.soft),
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (error != null) _ErrorLine(error!),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                note!,
                style: TextStyle(fontSize: 14, color: palette.soft),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two or three choices side by side, one always selected.
class _Segments<T> extends StatelessWidget {
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;
  const _Segments({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.track,
        borderRadius: BorderRadius.circular(28),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in options.entries)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: option.key == selected,
                  child: Material(
                    color: option.key == selected
                        ? palette.card
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onChanged(option.key),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: _FitText(
                          option.value,
                          alignment: Alignment.center,
                          TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Hides less common things until they are asked for.
class _Fold extends StatefulWidget {
  final String title;
  final String detail;
  final bool open;
  final List<Widget> children;
  const _Fold({
    super.key,
    required this.title,
    required this.detail,
    required this.children,
    this.open = false,
  });

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: _open,
            child: _BlocksCard(
              color: palette.track,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              onTap: () => setState(() => _open = !_open),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                        Text(
                          widget.detail,
                          style: TextStyle(fontSize: 14, color: palette.ink),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: palette.ink,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          for (final child in widget.children) ...[
            const SizedBox(height: 12),
            child,
          ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 15,
      height: 1.4,
      color: _BlocksPalette.of(context).soft,
    ),
  );
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: _BlocksPalette.of(context).ink,
      ),
    ),
  );
}

/// Wraps a chosen value so "none" can be told apart from closing the list.
class _Picked<T> {
  final T value;
  const _Picked(this.value);
}

Future<_Picked<T>?> _choose<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  required T selected,
}) => showModalBottomSheet<_Picked<T>>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheetContext) {
    final palette = _BlocksPalette.of(sheetContext);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Semantics(
                header: true,
                child: Text(title, style: _blocksDisplay(22, palette.ink)),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final option in options.entries)
                      ListTile(
                        minTileHeight: 54,
                        selected: option.key == selected,
                        title: Text(
                          option.value,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                        trailing: option.key == selected
                            ? Icon(Icons.check_rounded, color: palette.primary)
                            : null,
                        onTap: () =>
                            Navigator.pop(sheetContext, _Picked(option.key)),
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

/// Account choices for a payment. Empty until an account exists.
Map<int?, String> _accountOptions(LocalDatabase store) => {
  null: 'Not chosen',
  for (final a in spendingAccounts(store.balanceAccounts())) a.id: a.label,
};

/// Today, tomorrow, or a short date. The year is left out when it is clear.
String _dayName(DateTime d) {
  final today = day(DateTime.now());
  if (sameDay(d, today)) return 'Today';
  if (sameDay(d, addCalendarDays(today, 1))) return 'Tomorrow';
  final ahead = calendarDaysBetween(today, d);
  final clear = d.year == today.year || (ahead > 0 && ahead < 300);
  return clear ? _shortDay(d) : '${_shortDay(d)} ${d.year}';
}

/// The same, for the middle of a sentence.
String _onDay(DateTime d) {
  final name = _dayName(d);
  return name == 'Today' || name == 'Tomorrow' ? name.toLowerCase() : name;
}

/// A line that is simply on or off.
class _SwitchRow extends StatelessWidget {
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const _SwitchRow(this.title, this.detail, this.value, this.onChanged);

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      ),
      subtitle: Text(
        detail,
        style: TextStyle(fontSize: 14, color: palette.soft),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Buttons side by side, or stacked when large text needs the room.
class _ButtonRow extends StatelessWidget {
  final List<Widget> buttons;
  const _ButtonRow(this.buttons);

  @override
  Widget build(BuildContext context) => _largeText(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _spaced(buttons, gap: 8),
        )
      : Row(
          children: [
            for (final (i, button) in buttons.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: button),
            ],
          ],
        );
}
