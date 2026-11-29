part of 'layout_designs.dart';

class MoneyLayoutPicker extends StatefulWidget {
  final int current;
  const MoneyLayoutPicker({super.key, required this.current});
  @override
  State<MoneyLayoutPicker> createState() => _MoneyLayoutPickerState();
}

class _MoneyLayoutPickerState extends State<MoneyLayoutPicker> {
  late int selected;
  @override
  void initState() {
    super.initState();
    selected = widget.current.clamp(0, moneyLayouts.length - 1).toInt();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Choose app layout'),
      content: SizedBox(
        width: 760,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 680
                  ? 3
                  : constraints.maxWidth >= 440
                  ? 2
                  : 1;
              return FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: moneyLayouts.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 1.12,
                  ),
                  itemBuilder: (context, index) {
                    final layout = moneyLayouts[index],
                        active = selected == index;
                    final primary = moneyReadableHighlight(
                      layout.primary,
                      layout.surface,
                      alternateBackground: layout.canvas,
                    );
                    final secondary = moneyReadableHighlight(
                      layout.secondary,
                      layout.canvas,
                      alternateBackground: layout.surface,
                    );
                    final muted = moneyReadableHighlight(
                      layout.muted,
                      layout.canvas,
                      alternateBackground: layout.surface,
                    );
                    final border = moneyReadableHighlight(
                      layout.border,
                      layout.canvas,
                      alternateBackground: layout.surface,
                      minimumRatio: 3,
                    );
                    final onCanvas = moneyReadableForeground(layout.canvas);
                    return Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: layout.canvas,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: active ? primary : border,
                          width: active ? 3 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: FocusTraversalOrder(
                              order: NumericFocusOrder(index * 2.0),
                              child: Semantics(
                                button: true,
                                selected: active,
                                label: '${layout.name} layout preset',
                                hint: 'Activate to select this preset.',
                                child: InkWell(
                                  canRequestFocus: true,
                                  focusColor: primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(() => selected = index),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: _MiniCalendar(layout: layout),
                                        ),
                                        const SizedBox(height: 7),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                layout.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: onCanvas,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                            if (layout.wideFocused)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: secondary.withValues(
                                                    alpha: 0.18,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  'WIDE',
                                                  style: TextStyle(
                                                    color: secondary,
                                                    fontSize: 8,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        Text(
                                          layout.description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 9,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FocusTraversalOrder(
                              order: NumericFocusOrder(index * 2.0 + 1),
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: primary,
                                ),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        MoneyLayoutPreview(layout: layout),
                                  ),
                                ),
                                child: const Text('Open preview'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, selected),
          child: const Text('Select'),
        ),
      ],
    );
  }
}

class MoneyLayoutPreview extends StatefulWidget {
  final MoneyLayoutSpec layout;
  const MoneyLayoutPreview({super.key, required this.layout});
  @override
  State<MoneyLayoutPreview> createState() => _MoneyLayoutPreviewState();
}

class _MoneyLayoutPreviewState extends State<MoneyLayoutPreview> {
  AppDestination page = AppDestination.calendar;

  Widget _topDestination(AppDestination target, Color primary, Color muted) {
    final selected = page == target;
    return Semantics(
      button: true,
      selected: selected,
      label: '${target.label} preview tab',
      excludeSemantics: true,
      child: InkWell(
        canRequestFocus: true,
        focusColor: primary.withValues(alpha: 0.16),
        onTap: () => setState(() => page = target),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? primary : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(target.icon, size: 18, color: selected ? primary : muted),
                const SizedBox(height: 2),
                Text(
                  target.label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                    color: selected ? primary : muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.layout;
    final theme = moneyLayoutTheme(
      layout: l,
      brightness: l.dark ? Brightness.dark : Brightness.light,
      accent: l.primary,
      compact: false,
      highContrast: false,
      brightnessLevel: 1,
      reduceAnimation: false,
    );
    final previewMuted = moneyReadableHighlight(
      l.muted,
      theme.colorScheme.surface,
      alternateBackground: theme.scaffoldBackgroundColor,
    );
    final topNav = l.navigation == MoneyLayoutNav.top
        ? PreferredSize(
            preferredSize: Size.fromHeight(
              l.navExtent.clamp(48.0, 82.0).toDouble(),
            ),
            child: Row(
              children: [
                for (final target in AppDestination.values)
                  Expanded(
                    child: _topDestination(
                      target,
                      theme.colorScheme.primary,
                      previewMuted,
                    ),
                  ),
              ],
            ),
          )
        : null;

    Widget? bottomNav;
    if (l.navigation == MoneyLayoutNav.bottom) {
      bottomNav = NavigationBar(
        height: l.navExtent.clamp(58.0, 86.0).toDouble(),
        selectedIndex: page.index,
        onDestinationSelected: (i) =>
            setState(() => page = AppDestination.values[i]),
        destinations: [
          for (final target in AppDestination.values)
            NavigationDestination(icon: Icon(target.icon), label: target.label),
        ],
      );
    } else if (l.navigation == MoneyLayoutNav.floating) {
      bottomNav = SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(l.radius + 8),
          child: NavigationBar(
            height: l.navExtent.clamp(58.0, 88.0).toDouble(),
            selectedIndex: page.index,
            onDestinationSelected: (i) =>
                setState(() => page = AppDestination.values[i]),
            destinations: [
              for (final target in AppDestination.values)
                NavigationDestination(
                  icon: Icon(target.icon),
                  label: target.label,
                ),
            ],
          ),
        ),
      );
    }

    return Theme(
      data: theme,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.name),
              Text(
                'Demo preview • no real financial data',
                style: TextStyle(fontSize: 10, color: previewMuted),
              ),
            ],
          ),
          bottom: topNav,
        ),
        drawer: l.navigation == MoneyLayoutNav.drawer
            ? NavigationDrawer(
                selectedIndex: page.index,
                onDestinationSelected: (i) {
                  Navigator.of(context).pop();
                  setState(() => page = AppDestination.values[i]);
                },
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(28, 20, 16, 10),
                    child: Text(
                      'Money Calendar',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  for (final target in AppDestination.values)
                    NavigationDrawerDestination(
                      icon: Icon(target.icon),
                      label: Text(target.label),
                    ),
                ],
              )
            : null,
        body: MoneyThemeBackdrop(
          layout: l,
          child: SafeArea(child: _previewBody(l)),
        ),
        bottomNavigationBar: bottomNav,
      ),
    );
  }

  Widget _previewBody(MoneyLayoutSpec l) {
    final baseContent = page == AppDestination.calendar
        ? _DemoCalendar(layout: l)
        : page == AppDestination.recurring
        ? _DemoList(
            layout: l,
            title: 'Recurring payments',
            rows: const [
              'Salary  +£2,450.00',
              'Mortgage  -£825.00',
              'Energy  -£118.00',
            ],
          )
        : page == AppDestination.balance
        ? _DemoList(
            layout: l,
            title: 'Balance',
            rows: const [
              'Current account  £1,482.20',
              'Savings  £2,100.00',
              'Available cash  £3,582.20',
            ],
          )
        : page == AppDestination.debts
        ? _DemoList(
            layout: l,
            title: 'Debts',
            rows: const [
              'Credit card  £760.00',
              'Loan  £4,250.00',
              'Next payment  £180.00',
            ],
          )
        : _DemoList(
            layout: l,
            title: 'Settings',
            rows: const [
              'Appearance & display',
              'Calendar & planning',
              'Security & privacy',
              'Backup & sync',
            ],
          );

    Widget content = baseContent;
    if (l.wideFocused && page == AppDestination.calendar) {
      content = LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 620) return baseContent;
          return Row(
            children: [
              Expanded(flex: 2, child: baseContent),
              SizedBox(
                width: 220,
                child: _DemoList(
                  layout: l,
                  title: 'Pinned day details',
                  rows: const [
                    'Starting balance  £1,320.00',
                    'Salary  +£2,450.00',
                    'Energy  -£118.00',
                    'End of day  £3,652.00',
                  ],
                ),
              ),
            ],
          );
        },
      );
    }

    if (l.navigation != MoneyLayoutNav.rail &&
        l.navigation != MoneyLayoutNav.side) {
      return content;
    }
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(),
      child: Row(
        children: [
          NavigationRail(
            minWidth: l.navExtent.clamp(64.0, 92.0).toDouble(),
            selectedIndex: page.index,
            onDestinationSelected: (i) =>
                setState(() => page = AppDestination.values[i]),
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final target in AppDestination.values)
                NavigationRailDestination(
                  icon: Icon(target.icon),
                  label: Text(target.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: content),
        ],
      ),
    );
  }
}

class _MiniCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _MiniCalendar({required this.layout});

  Widget _tinyNav(Color primary, Color muted) {
    return Row(
      children: [
        for (final target in AppDestination.values)
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              height: target == AppDestination.calendar ? 5 : 3,
              decoration: BoxDecoration(
                color: target == AppDestination.calendar
                    ? primary
                    : muted.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = moneyReadableHighlight(
      layout.primary,
      layout.surface,
      alternateBackground: layout.canvas,
    );
    final secondary = moneyReadableHighlight(
      layout.secondary,
      layout.surface,
      alternateBackground: layout.canvas,
    );
    final muted = moneyReadableHighlight(
      layout.muted,
      layout.surface,
      alternateBackground: layout.canvas,
    );
    final border = moneyReadableHighlight(
      layout.border,
      layout.surface,
      alternateBackground: layout.canvas,
      minimumRatio: 3,
    );
    final negative = moneyReadableHighlight(
      layout.negative,
      layout.surfaceAlt,
      alternateBackground: layout.surface,
    );
    final dayTotal = moneyReadableHighlight(
      layout.dayTotal,
      layout.surfaceAlt,
      alternateBackground: layout.surface,
    );
    final sideNav =
        layout.navigation == MoneyLayoutNav.rail ||
        layout.navigation == MoneyLayoutNav.drawer ||
        layout.navigation == MoneyLayoutNav.side;
    final topNav = layout.navigation == MoneyLayoutNav.top;
    final bottomNav =
        layout.navigation == MoneyLayoutNav.bottom ||
        layout.navigation == MoneyLayoutNav.floating;
    final grid = GridView.count(
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 7,
      crossAxisSpacing: 2,
      mainAxisSpacing: 2,
      children: [
        for (var i = 0; i < 28; i++)
          Container(
            decoration: BoxDecoration(
              color: layout.surfaceAlt,
              borderRadius: BorderRadius.circular(
                layout.calendarStructure == MoneyCalendarStructure.ledger
                    ? 1
                    : 3,
              ),
              border: Border.all(color: border, width: .8),
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                height: 4,
                color: i % 8 == 0 ? negative : dayTotal,
              ),
            ),
          ),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(
        layout.radius.clamp(6, 18).toDouble(),
      ),
      child: MoneyThemeBackdrop(
        layout: layout,
        child: Container(
          color: layout.surface.withValues(
            alpha: layout.glassSurface ? 0.82 : 0.96,
          ),
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 7,
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 18,
                    height: 7,
                    decoration: BoxDecoration(
                      color: secondary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
              if (topNav) ...[
                const SizedBox(height: 4),
                _tinyNav(primary, muted),
              ],
              const SizedBox(height: 5),
              Expanded(
                child: Row(
                  children: [
                    if (sideNav) ...[
                      Container(
                        width: 7,
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(child: grid),
                  ],
                ),
              ),
              if (bottomNav) ...[
                const SizedBox(height: 4),
                if (layout.navigation == MoneyLayoutNav.floating)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: layout.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _tinyNav(primary, muted),
                    ),
                  )
                else
                  _tinyNav(primary, muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _DemoCalendar({required this.layout});
  @override
  Widget build(BuildContext context) {
    final colors = moneyLayoutColors(context, layout);
    const balances = [
      '£1,320',
      '£1,268',
      '£1,150',
      '£2,040',
      '£1,998',
      '£1,912',
      '£1,840',
    ];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _demoMetric(
              context,
              layout,
              'Opening balance',
              '£1,320.00',
              Icons.account_balance_wallet,
            ),
            _demoMetric(
              context,
              layout,
              'Closing balance',
              '£1,840.00',
              Icons.flag,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.chevron_left),
                    const Spacer(),
                    Text(
                      'September 2026',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const Spacer(),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                const SizedBox(height: 8),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 7,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                  children: [
                    for (var i = 0; i < 28; i++)
                      Container(
                        padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                        decoration: BoxDecoration(
                          color: colors.surfaceAlt,
                          borderRadius: BorderRadius.circular(
                            layout.radius.clamp(4, 12).toDouble(),
                          ),
                          border: Border.all(
                            color: i == 17 ? colors.negative : colors.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${i + 1}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              color: i == 17
                                  ? colors.negative
                                  : colors.dayTotal,
                              child: Text(
                                'EOD ${balances[i % balances.length]}',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: i == 17
                                      ? moneyReadableForeground(colors.negative)
                                      : colors.onDayTotal,
                                  fontSize: 6.2,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _demoMetric(
    BuildContext context,
    MoneyLayoutSpec l,
    String label,
    String value,
    IconData icon,
  ) {
    final colors = moneyLayoutColors(context, l);
    return SizedBox(
      width: 210,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(fontSize: 10, color: colors.muted),
                    ),
                    Text(
                      value,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoList extends StatelessWidget {
  final MoneyLayoutSpec layout;
  final String title;
  final List<String> rows;
  const _DemoList({
    required this.layout,
    required this.title,
    required this.rows,
  });
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
      ),
      const SizedBox(height: 10),
      for (final row in rows)
        Card(
          child: ListTile(
            leading: Icon(Icons.circle, size: 12, color: layout.primary),
            title: Text(row),
            trailing: const Icon(Icons.chevron_right),
          ),
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.add),
        label: const Text('Demo action'),
      ),
    ],
  );
}
