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
  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _importAction = 'excel-import';
  bool get busy => _asyncActions.isRunning(_importAction);
  bool _startupReported = false;
  final Set<AppDestination> _loadedTabs = {AppDestination.calendar};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month, 1);
    projection = _projectCurrentMonth();
    _asyncActions.addListener(_asyncActionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterUsableFrame());
  }

  void _asyncActionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _asyncActions.removeListener(_asyncActionChanged);
    _asyncActions.dispose();
    super.dispose();
  }

  MonthProjection _projectCurrentMonth() {
    final asOf = DateTime.now();
    return projectMonth(
      year: selectedMonth.year,
      month: selectedMonth.month,
      asOf: asOf,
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
    );
  }

  void _refresh() {
    // Financial writes already invalidate the immutable snapshot precisely.
    // Non-financial refreshes reuse it rather than decoding all history again.
    final nextProjection = _projectCurrentMonth();
    if (!mounted) return;
    setState(() => projection = nextProjection);
  }

  Future<void> _afterUsableFrame() async {
    if (_startupReported || !mounted) return;
    _startupReported = true;
    widget.store.markSuccessfulStartup(DateTime.now());
    try {
      await BackupService.createAutomaticBackupIfDue(widget.store);
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
    }
  }

  void _selectDestination(AppDestination next) {
    if (next == destination) return;
    setState(() {
      _contextHistory.clear();
      destination = next;
      _loadedTabs.add(next);
    });
  }

  void _selectContextualDestination(AppDestination next) {
    if (next == destination) return;
    setState(() {
      _contextHistory.add(destination);
      destination = next;
      _loadedTabs.add(next);
    });
  }

  void _selectNavigationIndex(int index) {
    if (index < 0 || index >= AppDestination.values.length) return;
    _selectDestination(AppDestination.values[index]);
  }

  bool get _hasUnsavedFinancialDraft => switch (destination) {
    AppDestination.recurring =>
      _recurringKey.currentState?.hasUnsavedDraft ?? false,
    AppDestination.debts => _debtsKey.currentState?.hasUnsavedDraft ?? false,
    _ => false,
  };

  Future<bool> _confirmDiscardDraftForBack() async => switch (destination) {
    AppDestination.recurring =>
      await (_recurringKey.currentState?.confirmDiscardDraftForBack() ??
          Future<bool>.value(true)),
    AppDestination.debts =>
      await (_debtsKey.currentState?.confirmDiscardDraftForBack() ??
          Future<bool>.value(true)),
    _ => true,
  };

  Future<void> _handleInterceptedBack() async {
    if (!await _confirmDiscardDraftForBack()) return;
    if (!mounted) return;
    if (_contextHistory.isNotEmpty) {
      setState(() {
        destination = _contextHistory.removeLast();
        _loadedTabs.add(destination);
      });
    }
  }

  void _draftStateChanged() {
    if (mounted) setState(() {});
  }

  void _openBalanceCheckFor(DateTime date) {
    _selectContextualDestination(AppDestination.balance);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _balanceKey.currentState?.beginForDate(date);
    });
  }

  void _openRecurringSource(int? id) {
    if (id == null) return;
    _selectContextualDestination(AppDestination.recurring);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _recurringKey.currentState?.beginEditById(id);
    });
  }

  void _openDebtSource(int? id) {
    if (id == null) return;
    _selectContextualDestination(AppDestination.debts);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _debtsKey.currentState?.beginEditById(id);
    });
  }

  Widget _destinationPage(AppDestination target) {
    if (!_loadedTabs.contains(target)) return const SizedBox.shrink();
    return switch (target) {
      AppDestination.calendar => _CalendarTab(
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
      AppDestination.recurring => _RecurringTab(
        key: _recurringKey,
        store: widget.store,
        onChanged: _refresh,
        onDraftStateChanged: _draftStateChanged,
      ),
      AppDestination.balance => _ReconcileTab(
        key: _balanceKey,
        store: widget.store,
        onChanged: _refresh,
      ),
      AppDestination.debts => _DebtsTab(
        key: _debtsKey,
        store: widget.store,
        onChanged: _refresh,
        onDraftStateChanged: _draftStateChanged,
      ),
      AppDestination.settings => _SettingsTab(
        store: widget.store,
        onImport: _importExcel,
        onChanged: _refresh,
        onAppSettingsChanged: widget.onAppSettingsChanged,
      ),
    };
  }

  Future<void> _importExcel() async {
    await _asyncActions.run<void>(_importAction, () async {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (file == null) return;
      if (!mounted) return;
      if (!await _guardSensitiveContinuation(context)) return;
      final fileSize = file.lengthSync() ?? await file.length();
      if (fileSize == null || fileSize > ExcelImporter.maxWorkbookBytes) {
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

      String? safetyPath;
      try {
        final bytes = await file.readAsBytes();
        final prepared = await ExcelImporter.prepareMoneyCalendar(bytes);
        final preview = prepared.summary;
        if (!mounted) return;
        if (!await _guardSensitiveContinuation(context)) return;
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
        if (!mounted) return;
        if (!await _guardSensitiveContinuation(context)) return;

        safetyPath = (await BackupService.createSafetyBackup(
          widget.store,
          reason: 'before-import',
        )).path;
        if (!mounted) return;
        if (!await _guardSensitiveContinuation(context)) return;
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
        var stateVerified =
            await widget.store.verifyIntegrityInBackground() == 'ok';
        var restoredFromSafety = false;

        if (!stateVerified && safetyPath != null) {
          try {
            widget.store.restoreFromBackup(safetyPath);
            restoredFromSafety =
                await widget.store.verifyIntegrityInBackground() == 'ok';
            stateVerified = restoredFromSafety;
          } catch (restoreError, restoreStack) {
            await LocalDiagnostics.record(restoreError, restoreStack);
          }
        }

        if (!stateVerified) {
          await LocalDiagnostics.requireRecovery(
            operation: 'Excel import',
            message:
                'Import failed and the live database could not be verified '
                'after the Safety Backup rollback attempt.',
            failureType: e.runtimeType.toString(),
          );
        }
        if (mounted) {
          final message = restoredFromSafety
              ? 'Import failed. The verified Safety Backup was restored.'
              : stateVerified
              ? 'Import failed. Existing financial data remains intact.'
              : 'Import failed and the live database could not be verified. '
                    'Recovery is now required before normal use can continue.';
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
    });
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

    final mainPages = IndexedStack(
      index: destination.index,
      children: [
        for (final target in AppDestination.values) _destinationPage(target),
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
      body = FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Row(
          children: [
            NavigationRail(
              minWidth: layout.navExtent.clamp(64.0, 92.0).toDouble(),
              selectedIndex: destination.index,
              onDestinationSelected: _selectNavigationIndex,
              labelType: NavigationRailLabelType.all,
              scrollable: true,
              destinations: [
                for (final target in AppDestination.values)
                  NavigationRailDestination(
                    icon: Icon(target.icon),
                    label: Text(target.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: mainPages),
          ],
        ),
      );
    } else {
      body = mainPages;
    }

    PreferredSizeWidget? topNavigation;
    if (layout.navigation == MoneyLayoutNav.top) {
      final topNavBaseHeight = layout.navExtent.clamp(56.0, 82.0).toDouble();
      final topNavTextScale = (MediaQuery.textScalerOf(context).scale(10) / 10)
          .clamp(1.0, 2.0)
          .toDouble();
      final topNavHeight = (topNavBaseHeight + ((topNavTextScale - 1.0) * 56.0))
          .clamp(topNavBaseHeight, 140.0)
          .toDouble();
      topNavigation = PreferredSize(
        preferredSize: Size.fromHeight(topNavHeight),
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Row(
              children: [
                for (final target in AppDestination.values)
                  Expanded(
                    child: FocusTraversalOrder(
                      order: NumericFocusOrder(target.index.toDouble()),
                      child: Semantics(
                        button: true,
                        selected: destination == target,
                        label: '${target.label} tab',
                        excludeSemantics: true,
                        child: InkWell(
                          canRequestFocus: true,
                          focusColor: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.12),
                          onTap: () => _selectDestination(target),
                          child: Container(
                            height: topNavHeight,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: destination == target
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  target.icon,
                                  size: 18,
                                  color: destination == target
                                      ? Theme.of(context).colorScheme.primary
                                      : colors.muted,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  target.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: destination == target
                                        ? FontWeight.w900
                                        : FontWeight.w600,
                                    color: destination == target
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
                  ),
              ],
            ),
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
        onDestinationSelected: _selectNavigationIndex,
        destinations: [
          for (final target in AppDestination.values)
            NavigationDestination(icon: Icon(target.icon), label: target.label),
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
        onDestinationSelected: _selectNavigationIndex,
        destinations: [
          for (final target in AppDestination.values)
            NavigationDestination(icon: Icon(target.icon), label: target.label),
        ],
      );
    }

    body = MoneyThemeBackdrop(layout: layout, child: body);

    return PopScope<Object?>(
      canPop: _contextHistory.isEmpty && !_hasUnsavedFinancialDraft,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) await _handleInterceptedBack();
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight:
              layout.calendarStructure == MoneyCalendarStructure.minimal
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
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.68),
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
            ? FocusTraversalGroup(
                policy: ReadingOrderTraversalPolicy(),
                child: NavigationDrawer(
                  selectedIndex: destination.index,
                  onDestinationSelected: (index) {
                    Navigator.of(context).pop();
                    _selectNavigationIndex(index);
                  },
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(28, 20, 16, 10),
                      child: Text(
                        'Money Calendar',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    for (final target in AppDestination.values)
                      NavigationDrawerDestination(
                        icon: Icon(target.icon),
                        label: Text(target.label),
                      ),
                  ],
                ),
              )
            : null,
        body: body,
        bottomNavigationBar: bottomNavigation,
      ),
    );
  }
}
