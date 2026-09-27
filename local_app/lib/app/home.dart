part of '../main.dart';

class MoneyCalendarHome extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onAppSettingsChanged;

  const MoneyCalendarHome({
    super.key,
    required this.store,
    required this.onAppSettingsChanged,
  });

  @override
  State<MoneyCalendarHome> createState() => _MoneyCalendarHomeState();
}

class _MoneyCalendarHomeState extends State<MoneyCalendarHome> {
  late DateTime selectedMonth;
  final GlobalKey<_ReconcileTabState> _balanceKey =
      GlobalKey<_ReconcileTabState>();
  final GlobalKey<_RecurringTabState> _recurringKey =
      GlobalKey<_RecurringTabState>();
  final GlobalKey<_DebtsTabState> _debtsKey = GlobalKey<_DebtsTabState>();

  AppDestination destination = AppDestination.calendar;
  final List<AppDestination> _contextHistory = <AppDestination>[];
  late MonthProjection projection;
  bool busy = false;
  bool _startupReported = false;
  final Set<int> _loadedTabs = {0};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month, 1);
    projection = _projectCurrentMonth();
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterUsableFrame());
  }

  MonthProjection _projectCurrentMonth() {
    return projectMonth(
      year: selectedMonth.year,
      month: selectedMonth.month,
      thresholdCents: widget.store.lowBalanceThresholdCents,
      anchors: widget.store.anchors(),
      recurring: widget.store.recurringPayments(),
      oneOffs: widget.store.oneOffs(),
      debts: widget.store.debts(),
      paymentOccurrences: widget.store.paymentOccurrences(),
      holidays: holidaysForRange(
        DateTime(selectedMonth.year, selectedMonth.month, 1),
        DateTime(selectedMonth.year, selectedMonth.month + 1, 0),
        widget.store.region,
        widget.store.holidays(),
      ),
      asOf:DateTime.now(),
    );
  }

  void _refresh() {
    widget.store.refreshFinancialSnapshot();
    final nextProjection = _projectCurrentMonth();
    if (!mounted) return;
    setState(() => projection = nextProjection);
  }

  Future<void> _afterUsableFrame() async {
    if (_startupReported || !mounted) return;
    _startupReported = true;
    final startupCompletedAt=DateTime.now();
    widget.store.markSuccessfulStartup(startupCompletedAt);
    try {
      await StartupBreadcrumbs.markSuccess(now:startupCompletedAt);
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
    }
    try {
      await widget.store.cleanupMigrationRollbackAfterSuccessfulStartup();
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
    }
    _scheduleAutomaticBackupAfterIdle();
  }

  void _scheduleAutomaticBackupAfterIdle() {
    SchedulerBinding.instance.scheduleTask<void>(
      () async {
        if(!mounted)return;
        try{
          await BackupService.createAutomaticBackupIfDueInWorker(
            widget.store,
          );
        }catch(e,stack){
          await LocalDiagnostics.record(e,stack);
        }
      },
      Priority.idle,
      debugLabel:'money-calendar-auto-backup',
    );
  }

  void _selectTab(int index) {
    _selectDestination(AppDestination.fromIndex(index));
  }

  void _selectDestination(
    AppDestination next, {
    bool contextual = false,
  }) {
    if (next == destination) return;
    setState(() {
      if (contextual) {
        _contextHistory.add(destination);
      } else {
        _contextHistory.clear();
      }
      destination = next;
      _loadedTabs.add(next.index);
    });
  }

  void _handleContextualBack() {
    if (_contextHistory.isEmpty) return;
    final previous = _contextHistory.removeLast();
    setState(() {
      destination = previous;
      _loadedTabs.add(previous.index);
    });
  }

  void _openBalanceCheckFor(DateTime date) {
    _selectDestination(AppDestination.balance, contextual: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _balanceKey.currentState?.beginForDate(date);
    });
  }

  void _openRecurringSource(int? id) {
    _selectDestination(AppDestination.recurring, contextual: true);
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recurringKey.currentState?.beginEditById(id);
    });
  }

  void _openDebtSource(int? id) {
    _selectDestination(AppDestination.debts, contextual: true);
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _debtsKey.currentState?.beginEditById(id);
    });
  }

  Future<void> _importExcel() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
    );
    if (file == null) return;
    final fileSize = file.lengthSync() ?? await file.length();
    if (fileSize == null || fileSize > 25 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'That workbook is too large, or its size could not be verified safely.',
            ),
          ),
        );
      }
      return;
    }

    setState(() => busy = true);
    String? safetyPath;
    try {
      final bytes = await file.readAsBytes();
      final prepared = await ExcelImporter.prepareMoneyCalendar(bytes);
      final preview = prepared.summary;
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Import preview'),
          content: Text(
            'Recurring payments: ${preview.recurring}\n'
            'Balance checks: ${preview.anchors}\n'
            'Debts: ${preview.debts}\n'
            'Repayments: ${preview.repayments}\n'
            'Bank holidays: ${preview.holidays}\n\n'
            'Importing replaces the current financial records. '
            'A Safety Backup will be made first.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Import'),
            ),
          ],
        ),
      );
      if (ok != true) return;

      safetyPath = (await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-import',
      ))
          .path;
      final summary = prepared.apply(widget.store);
      _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.recurring} recurring payments, '
            '${summary.anchors} balance checks, '
            '${summary.repayments} repayments and '
            '${summary.holidays} bank holidays.',
          ),
        ),
      );
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      var stateVerified=widget.store.verifyIntegrity()=='ok';
      var restoredFromSafety=false;

      if(!stateVerified&&safetyPath!=null){
        try{
          widget.store.restoreFromBackup(safetyPath);
          widget.store.refreshFinancialSnapshot();
          restoredFromSafety=widget.store.verifyIntegrity()=='ok';
          stateVerified=restoredFromSafety;
        }catch(restoreError,restoreStack){
          await LocalDiagnostics.record(restoreError,restoreStack);
        }
      }

      if(mounted){
        final message=restoredFromSafety
          ?'Import failed. The verified Safety Backup was restored.'
          :stateVerified
            ?'Import failed. Existing financial data remains intact.'
            :'Import failed and the live database could not be verified. '
              'Do not reset or overwrite it; use Recovery Backup options.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text(message)),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    // Keep rail navigation on genuinely wide layouts only. This uses the
    // same breakpoint as the Calendar detail-pane layout so phone and compact
    // surfaces always retain enough width for seven readable EOD day cells.
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final useRail =
        (layout.navigation == MoneyLayoutNav.rail && wide) ||
        (layout.navigation == MoneyLayoutNav.side && wide);

    const destinations = AppDestination.values;

    final mainPages = IndexedStack(
      index: destination.index,
      children: [
        _CalendarTab(
          store: widget.store,
          projection: projection,
          selectedMonth: selectedMonth,
          onChanged: _refresh,
          onMonthChanged: (month) {
            selectedMonth = month;
            _refresh();
          },
          onBalanceCheckRequested: _openBalanceCheckFor,
          onRecurringRequested: _openRecurringSource,
          onDebtRequested: _openDebtSource,
        ),
        _loadedTabs.contains(1)
            ? _RecurringTab(
                key: _recurringKey,
                store: widget.store,
                onChanged: _refresh,
              )
            : const SizedBox.shrink(),
        _loadedTabs.contains(2)
            ? _ReconcileTab(
                key: _balanceKey,
                store: widget.store,
                onChanged: _refresh,
              )
            : const SizedBox.shrink(),
        _loadedTabs.contains(3)
            ? _DebtsTab(
                key: _debtsKey,
                store: widget.store,
                onChanged: _refresh,
              )
            : const SizedBox.shrink(),
        _loadedTabs.contains(4)
            ? _SettingsTab(
                store: widget.store,
                onImport: _importExcel,
                onChanged: _refresh,
                onAppSettingsChanged: widget.onAppSettingsChanged,
              )
            : const SizedBox.shrink(),
      ],
    );

    Widget body;
    if (busy) {
      body = const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Preparing import…'),
          ],
        ),
      );
    } else if (useRail) {
      body = Row(
        children: [
          NavigationRail(
            minWidth: layout.navExtent.clamp(64.0, 92.0).toDouble(),
            selectedIndex: destination.index,
            onDestinationSelected: _selectTab,
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (var i = 0; i < destinations.length; i++)
                NavigationRailDestination(
                  icon: Icon(destinations[i].icon),
                  label: Text(destinations[i].label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: mainPages),
        ],
      );
    } else {
      body = mainPages;
    }

    PreferredSizeWidget? topNavigation;
    if (layout.navigation == MoneyLayoutNav.top) {
      topNavigation = PreferredSize(
        preferredSize: Size.fromHeight(
          layout.navExtent.clamp(48.0, 82.0).toDouble(),
        ),
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          child: Row(
            children: [
              for (var i = 0; i < destinations.length; i++)
                Expanded(
                  child: Semantics(
                    button:true,
                    selected:destination.index == i,
                    label:destinations[i].label,
                    child:InkWell(
                    onTap: () => _selectTab(i),
                    child: Container(
                      height: layout.navExtent.clamp(48.0, 82.0).toDouble(),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: destination.index == i
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            destinations[i].icon,
                            size: 19,
                            color: destination.index == i
                                ? Theme.of(context).colorScheme.primary
                                : colors.muted,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            destinations[i].label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: destination.index == i
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                              color: destination.index == i
                                  ? Theme.of(context).colorScheme.primary
                                  : colors.muted,
                            ),
                          ),
                        ],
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

    Widget? bottomNavigation;
    if (!useRail &&
        layout.navigation != MoneyLayoutNav.top &&
        layout.navigation != MoneyLayoutNav.drawer) {
      final bar = NavigationBar(
        height: layout.navExtent.clamp(58.0, 88.0).toDouble(),
        selectedIndex: destination.index,
        onDestinationSelected: _selectTab,
        destinations: [
          for (var i = 0; i < destinations.length; i++)
            NavigationDestination(
              icon: Icon(destinations[i].icon),
              label: destinations[i].label,
            ),
        ],
      );
      bottomNavigation = layout.navigation == MoneyLayoutNav.floating
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(layout.radius + 8),
                child: bar,
              ),
            )
          : bar;
    }
    if (layout.navigation == MoneyLayoutNav.rail && !wide) {
      bottomNavigation = NavigationBar(
        height: layout.navExtent.clamp(58.0, 88.0).toDouble(),
        selectedIndex: destination.index,
        onDestinationSelected: _selectTab,
        destinations: [
          for (var i = 0; i < destinations.length; i++)
            NavigationDestination(icon: Icon(destinations[i].icon), label: destinations[i].label),
        ],
      );
    }

    body = MoneyThemeBackdrop(layout: layout, child: body);

    return PopScope(
      canPop:_contextHistory.isEmpty,
      onPopInvokedWithResult:(didPop,result){
        if(didPop)return;
        _handleContextualBack();
      },
      child:Scaffold(
      appBar: AppBar(
        toolbarHeight: layout.calendarStructure == MoneyCalendarStructure.minimal
            ? 68
            : layout.calendarStructure == MoneyCalendarStructure.planner
                ? 90
                : 82,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Money Calendar',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'Plan today. A calmer tomorrow.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.68),
              ),
            ),
          ],
        ),
        bottom: topNavigation,
        actions: [
          Container(
            margin: const EdgeInsets.fromLTRB(4, 15, 10, 15),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(
                (layout.buttonRadius + 8).clamp(4.0, 34.0).toDouble(),
              ),
              border: Border.all(color: colors.secondary, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, size: 15, color: colors.secondary),
                const SizedBox(width: 4),
                Text(
                  'LOCAL',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: colors.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      drawer: layout.navigation == MoneyLayoutNav.drawer
          ? NavigationDrawer(
              selectedIndex: destination.index,
              onDestinationSelected: (index) {
                Navigator.of(context).pop();
                _selectTab(index);
              },
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(28, 20, 16, 10),
                  child: Text(
                    'Money Calendar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                for (var i = 0; i < destinations.length; i++)
                  NavigationDrawerDestination(
                    icon: Icon(destinations[i].icon),
                    label: Text(destinations[i].label),
                  ),
              ],
            )
          : null,
      body: body,
      bottomNavigationBar: bottomNavigation,
    ),
    );
  }
}
