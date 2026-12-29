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

class _MoneyCalendarHomeState extends State<MoneyCalendarHome>
    with WidgetsBindingObserver {
  late final _Hub _hub = _Hub(store: widget.store);
  final GlobalKey<_CalendarTabState> _calendarKey =
      GlobalKey<_CalendarTabState>();
  late DateTime selectedMonth;
  AppDestination destination = AppDestination.home;
  final Set<AppDestination> _loadedTabs = {AppDestination.home};
  late MonthProjection projection;
  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _importAction = 'excel-import';
  bool _startupReported = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month, 1);
    projection = _projectCurrentMonth();
    WidgetsBinding.instance.addObserver(this);
    _hub.addListener(_refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterUsableFrame());
  }

  /// The day the screens were last worked out for.
  late DateTime _shownDay;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // The app may have been left open overnight.
    if (sameDay(_shownDay, DateTime.now())) {
      // A widget may have been added since.
      _schedulePhoneUpdate();
    } else {
      _hub.changed();
    }
    unawaited(_openFromWidget());
  }

  bool _addingFromWidget = false;

  /// Opens the page a widget was tapped for.
  Future<void> _openFromWidget() async {
    final request = await PhoneLink.takeOpenRequest();
    if (request == null || !mounted) return;
    // Anything already open may hold unsaved changes, so it stays open.
    if (request == 'home') {
      if (ModalRoute.of(context)?.isCurrent ?? false) _go(AppDestination.home);
      return;
    }
    if (_addingFromWidget || (request != 'out' && request != 'in')) return;
    _addingFromWidget = true;
    await _openPage<DateTime>(
      context,
      'one-off/add',
      _OneOffForm(
        hub: _hub,
        date: day(DateTime.now()),
        direction: request,
        accountId: _scope?.accountIds.length == 1
            ? _scope!.accountIds.single
            : null,
      ),
    );
    _addingFromWidget = false;
  }

  Timer? _phoneTimer;

  /// Keeps reminders, the phone calendar and widgets in step after any change. Waits a
  /// moment so several quick edits cause one update.
  void _schedulePhoneUpdate() {
    _phoneTimer?.cancel();
    _phoneTimer = null;
    if (!PhoneLink.supported) return;
    _phoneTimer = Timer(const Duration(seconds: 2), () async {
      try {
        await _updateWidgets(widget.store);
        if (_reminderOptions(widget.store).any ||
            _phoneCalendarOn(widget.store)) {
          await _updatePhone(widget.store);
        }
      } catch (e, stack) {
        await LocalDiagnostics.record(e, stack);
      }
    });
  }

  @override
  void dispose() {
    _phoneTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _hub
      ..removeListener(_refresh)
      ..dispose();
    _asyncActions.dispose();
    super.dispose();
  }

  AccountScope? _scope;
  late FinanceInputs _inputs;

  FinanceInputs _currentInputs() {
    final all = _allInputs(widget.store);
    // Drop a filter whose account was removed.
    if (!accountScopes(
      widget.store.balanceAccounts(),
    ).any((scope) => scope.sameAs(_scope))) {
      _scope = null;
    }
    final scope = _scope;
    return scope == null
        ? all
        : all.forAccounts(
            scope.accountIds,
            widget.store.financialSnapshot.balanceEntries,
          );
  }

  void _selectScope(AccountScope? scope) {
    _scope = scope;
    _refresh();
  }

  MonthProjection _projectCurrentMonth() {
    final asOf = DateTime.now();
    _shownDay = day(asOf);
    widget.store.recordDueDebtPayments(asOf);
    _inputs = _currentInputs();
    return projectMonth(
      year: selectedMonth.year,
      month: selectedMonth.month,
      asOf: asOf,
      thresholdCents: widget.store.lowBalanceThresholdCents,
      anchors: _inputs.anchors,
      recurring: _inputs.recurring,
      oneOffs: _inputs.oneOffs,
      debts: _inputs.debts,
      paymentOccurrences: _inputs.occurrences,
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
    final next = _projectCurrentMonth();
    if (!mounted) return;
    setState(() => projection = next);
    _schedulePhoneUpdate();
  }

  Future<void> _afterUsableFrame() async {
    if (_startupReported || !mounted) return;
    _startupReported = true;
    unawaited(_openFromWidget());
    widget.store.markSuccessfulStartup(DateTime.now());
    _schedulePhoneUpdate();
    try {
      await BackupService.createAutomaticBackupIfDue(widget.store);
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
    }
  }

  void _go(AppDestination next) {
    if (next == destination) return;
    setState(() {
      destination = next;
      _loadedTabs.add(next);
    });
  }

  bool get _ahead => _calendarKey.currentState?.ahead ?? false;

  /// Back goes to the month view, then Home, then leaves the app.
  void _back() {
    if (destination == AppDestination.calendar && _ahead) {
      _calendarKey.currentState?.showAhead(false);
    } else {
      _go(AppDestination.home);
    }
  }

  void _showAhead() {
    _go(AppDestination.calendar);
    // The calendar is only built the first time it is opened.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _calendarKey.currentState?.showAhead(true),
    );
  }

  Widget _tab(AppDestination target) {
    if (!_loadedTabs.contains(target)) return const SizedBox.shrink();
    return switch (target) {
      AppDestination.home => _HomeTab(
        hub: _hub,
        inputs: _inputs,
        scope: _scope,
        onScope: _selectScope,
        onAhead: _showAhead,
        onAccounts: () => _go(AppDestination.accounts),
        onBackups: () => _openPage<void>(
          context,
          'settings',
          _SettingsPage(
            hub: _hub,
            onImport: _importExcel,
            onAppSettingsChanged: widget.onAppSettingsChanged,
            backups: true,
          ),
        ),
      ),
      AppDestination.calendar => _CalendarTab(
        key: _calendarKey,
        hub: _hub,
        projection: projection,
        selectedMonth: selectedMonth,
        onMonthChanged: (month) {
          selectedMonth = month;
          _refresh();
        },
        inputs: _inputs,
        scope: _scope,
        onScope: _selectScope,
        onModeChanged: () => setState(() {}),
      ),
      AppDestination.recurring => _RecurringTab(hub: _hub),
      AppDestination.accounts => _AccountsTab(hub: _hub),
      AppDestination.more => _MoreTab(
        hub: _hub,
        onImport: _importExcel,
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
        if (!await _guardSensitiveContinuation(context)) return;

        safetyPath = (await BackupService.createSafetyBackup(
          widget.store,
          reason: 'before-import',
        )).path;
        if (!await _guardSensitiveContinuation(context)) return;
        final summary = prepared.apply(widget.store);
        _hub.changed();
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope<Object?>(
      canPop: destination == AppDestination.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
          child: SafeArea(
            bottom: false,
            child: IndexedStack(
              index: destination.index,
              children: [
                for (final target in AppDestination.values) _tab(target),
              ],
            ),
          ),
        ),
        // Five labels cannot grow far before they stop fitting.
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: NavigationBar(
            selectedIndex: destination.index,
            onDestinationSelected: (i) => _go(AppDestination.values[i]),
            destinations: [
              for (final target in AppDestination.values)
                NavigationDestination(
                  icon: Icon(target.icon),
                  label: target.label,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
