part of '../../main.dart';

const _copyReminder = 'backup.remind';

/// Whether a copy that would survive losing the phone is missing or old.
bool _copyDue(LocalDatabase store) {
  if (store.option(_copyReminder) == '0') return false;
  final last = store.lastBackupAt;
  return last == null || calendarDaysBetween(last, DateTime.now()) >= 30;
}

class _SettingsPage extends StatefulWidget {
  final _Hub hub;
  final VoidCallback onImport;
  final VoidCallback onAppSettingsChanged;

  /// Goes straight on to Backups.
  final bool backups;
  const _SettingsPage({
    this.backups = false,
    required this.hub,
    required this.onImport,
    required this.onAppSettingsChanged,
  });

  LocalDatabase get store => hub.store;
  void onChanged() => hub.changed();

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage>
    with _SettingsAppearanceModule, _SettingsConnectionsUpdatesModule {
  bool _settingsSectionOpen = false;

  /// Redraws the open settings page, which is a separate route.
  final ValueNotifier<int> _sectionTick = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sectionTick.value++;
  }

  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _recoveryBackupAction = 'recovery-backup';
  static const _restoreAction = 'restore-backup';
  static const _safetyBackupAction = 'safety-backup';
  static const _integrityAction = 'integrity-check';
  String? _lastIntegrityResult;
  DateTime? _lastManualBackup;
  bool _resetBusy = false;
  bool _pinChangeBusy = false;
  @override
  void initState() {
    super.initState();
    _asyncActions.addListener(_asyncActionChanged);
    if (widget.backups) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_showBackupSettings());
      });
    }
  }

  void _asyncActionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _asyncActions.removeListener(_asyncActionChanged);
    _asyncActions.dispose();
    _sectionTick.dispose();
    super.dispose();
  }

  Future<String?> _transferPassphrase({required bool confirm}) async {
    final a = TextEditingController(), b = TextEditingController();
    final passphraseFocus = FocusNode(), confirmFocus = FocusNode();
    String? passphraseError, confirmError;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            confirm ? 'Protect Recovery Backup' : 'Recovery Backup passphrase',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                confirm
                    ? 'Use a passphrase of at least 15 characters. Longer multi-word passphrases are encouraged. You will need the same passphrase after reinstall or on another device.'
                    : 'Enter the passphrase used when this Recovery Backup was created.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: a,
                focusNode: passphraseFocus,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Passphrase',
                  errorText: passphraseError,
                ),
                onChanged: (_) {
                  if (passphraseError != null) {
                    setDialogState(() => passphraseError = null);
                  }
                },
              ),
              if (confirm)
                TextField(
                  controller: b,
                  focusNode: confirmFocus,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Confirm passphrase',
                    errorText: confirmError,
                  ),
                  onChanged: (_) {
                    if (confirmError != null)
                      setDialogState(() => confirmError = null);
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = a.text;
                final minimum = confirm
                    ? LocalDatabase.recoveryBackupMinimumPassphraseCharacters
                    : 8;
                if (value.runes.length < minimum) {
                  setDialogState(
                    () => passphraseError = 'Use at least $minimum characters.',
                  );
                  passphraseFocus.requestFocus();
                  return;
                }
                if (confirm && value != b.text) {
                  setDialogState(
                    () => confirmError = 'Passphrases do not match.',
                  );
                  confirmFocus.requestFocus();
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: Text(confirm ? 'Create' : 'Unlock'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<bool> _reauthenticateSecurityChange() async {
    if (!securityChangeRequiresReauthentication(
      pinEnabled: widget.store.pinEnabled,
    )) {
      return true;
    }

    final pin = TextEditingController();
    final biometricEnabled = await SecureAuth.biometricEnabled();
    final biometricAvailable =
        biometricEnabled && await SecureAuth.biometricAvailable();
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm it’s you'),
        content: TextField(
          controller: pin,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'Current PIN'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          if (biometricAvailable)
            TextButton.icon(
              onPressed: () => Navigator.pop(dialogContext, '__biometric__'),
              icon: const Icon(Icons.fingerprint),
              label: const Text('Use biometrics'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, pin.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (choice == null) return false;

    final ok = choice == '__biometric__'
        ? await SecureAuth.authenticateBiometric()
        : await SecureAuth.verifyCurrentPin(choice);
    if (ok && !await _guardSensitiveContinuation(context)) return false;
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Current authentication was not accepted.'),
        ),
      );
    }
    return ok;
  }

  Future<void> _restoreSecurityVerifier(
    Map<String, String>? verifier, {
    required bool biometricEnabled,
  }) async {
    if (verifier == null) {
      await SecureAuth.clearVerifier();
      return;
    }
    await SecureAuth.saveVerifier(
      verifier['hash']!,
      verifier['salt']!,
      verifier['algorithm'] ?? PinSecurity.legacyAlgorithm,
    );
    await SecureAuth.setBiometricEnabled(biometricEnabled);
  }

  Future<bool> _securityStateMatches({
    required bool pinEnabled,
    required Map<String, String>? verifier,
    required bool biometricEnabled,
  }) async {
    if (widget.store.pinEnabled != pinEnabled) return false;
    final current = await SecureAuth.readVerifier();
    final sameVerifier =
        current == null && verifier == null ||
        current != null &&
            verifier != null &&
            current['hash'] == verifier['hash'] &&
            current['salt'] == verifier['salt'] &&
            current['algorithm'] == verifier['algorithm'];
    if (!sameVerifier) return false;
    return (await SecureAuth.biometricEnabled()) == biometricEnabled;
  }

  Future<void> setPin() async {
    if (_pinChangeBusy) return;
    _pinChangeBusy = true;
    try {
      if (widget.store.pinEnabled && !await _reauthenticateSecurityChange())
        return;
      if (!await _guardSensitiveContinuation(context)) return;

      final previousPinEnabled = widget.store.pinEnabled;
      final previousVerifier = await SecureAuth.readVerifier();
      final previousBiometric = await SecureAuth.biometricEnabled();
      final a = TextEditingController(), b = TextEditingController();
      final pinFocus = FocusNode(), confirmPinFocus = FocusNode();
      String? pinError, confirmPinError;
      final p = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              widget.store.pinEnabled ? 'Change PIN' : 'Set 6 digit PIN',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: a,
                  focusNode: pinFocus,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'New PIN',
                    errorText: pinError,
                  ),
                  onChanged: (_) {
                    if (pinError != null) setDialogState(() => pinError = null);
                  },
                ),
                TextField(
                  controller: b,
                  focusNode: confirmPinFocus,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'Confirm PIN',
                    errorText: confirmPinError,
                  ),
                  onChanged: (_) {
                    if (confirmPinError != null) {
                      setDialogState(() => confirmPinError = null);
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final x = a.text.trim(), y = b.text.trim();
                  if (!SecureAuth.isValidNewPin(x)) {
                    setDialogState(() => pinError = 'Enter exactly 6 digits.');
                    pinFocus.requestFocus();
                    return;
                  }
                  if (x != y) {
                    setDialogState(
                      () => confirmPinError = 'PINs do not match.',
                    );
                    confirmPinFocus.requestFocus();
                    return;
                  }
                  Navigator.pop(dialogContext, x);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
      if (p == null) return;
      if (!await _guardSensitiveContinuation(context)) return;

      final salt = PinSecurity.newSalt();
      final hash = await PinSecurity.hashPin(p, salt);
      final expectedVerifier = <String, String>{
        'hash': hash,
        'salt': salt,
        'algorithm': PinSecurity.currentAlgorithm,
      };

      try {
        await performRecoverableSecurityStateTransition(
          applySecureState: () =>
              SecureAuth.saveVerifier(hash, salt, PinSecurity.currentAlgorithm),
          applyDatabaseState: () => widget.store.setPinEnabled(),
          verifyAppliedState: () => _securityStateMatches(
            pinEnabled: true,
            verifier: expectedVerifier,
            biometricEnabled: previousBiometric,
          ),
          restoreSecureState: () => _restoreSecurityVerifier(
            previousVerifier,
            biometricEnabled: previousBiometric,
          ),
          restoreDatabaseState: () => previousPinEnabled
              ? widget.store.setPinEnabled()
              : widget.store.clearPin(),
          verifyRestoredState: () => _securityStateMatches(
            pinEnabled: previousPinEnabled,
            verifier: previousVerifier,
            biometricEnabled: previousBiometric,
          ),
        );
      } on SecurityStateTransitionException catch (e, stack) {
        await LocalDiagnostics.record(e, stack);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                e.recovered
                    ? 'PIN change failed. Your previous PIN protection was restored.'
                    : 'PIN change failed and the previous protection state could not be verified. '
                          'Do not reset the app; retry security recovery before closing it.',
              ),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PIN saved securely')));
      }
    } finally {
      _pinChangeBusy = false;
    }
  }

  Future<void> disablePin() async {
    if (_pinChangeBusy) return;
    _pinChangeBusy = true;
    try {
      if (!await _reauthenticateSecurityChange()) return;
      if (!await _guardSensitiveContinuation(context)) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Turn PIN off?'),
          content: const Text('The app will open without asking for a PIN.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn off'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      if (!await _guardSensitiveContinuation(context)) return;

      final previousPinEnabled = widget.store.pinEnabled;
      final previousVerifier = await SecureAuth.readVerifier();
      final previousBiometric = await SecureAuth.biometricEnabled();

      try {
        await performRecoverableSecurityStateTransition(
          applySecureState: () => SecureAuth.clearVerifier(),
          applyDatabaseState: () => widget.store.clearPin(),
          verifyAppliedState: () => _securityStateMatches(
            pinEnabled: false,
            verifier: null,
            biometricEnabled: false,
          ),
          restoreSecureState: () => _restoreSecurityVerifier(
            previousVerifier,
            biometricEnabled: previousBiometric,
          ),
          restoreDatabaseState: () => previousPinEnabled
              ? widget.store.setPinEnabled()
              : widget.store.clearPin(),
          verifyRestoredState: () => _securityStateMatches(
            pinEnabled: previousPinEnabled,
            verifier: previousVerifier,
            biometricEnabled: previousBiometric,
          ),
        );
      } on SecurityStateTransitionException catch (e, stack) {
        await LocalDiagnostics.record(e, stack);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                e.recovered
                    ? 'PIN was not turned off. Your previous protection was restored.'
                    : 'PIN change failed and the previous protection state could not be verified. '
                          'Do not reset the app; retry security recovery before closing it.',
              ),
            ),
          );
        }
        return;
      }
      if (mounted) setState(() {});
    } finally {
      _pinChangeBusy = false;
    }
  }

  Future<void> restore({bool asSync = false}) async {
    await _asyncActions.run<void>(_restoreAction, () async {
      final path = await BackupService.chooseRestoreFile();
      if (path == null) return;
      if (!await _guardSensitiveContinuation(context)) return;
      BackupPreview preview;
      String? passphrase;
      try {
        preview = BackupService.inspectBackup(widget.store, path);
      } catch (_) {
        passphrase = await _transferPassphrase(confirm: false);
        if (passphrase == null) return;
        try {
          preview = BackupService.inspectBackup(
            widget.store,
            path,
            passphrase: passphrase,
          );
        } catch (e) {
          if (mounted)
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Backup rejected: $e')));
          return;
        }
      }
      final bankingNotice = preview.bankingAccounts <= 0
          ? 'Banking: no linked-account identifiers found.'
          : 'Bank-linked accounts: ${preview.bankingAccounts}. Bank access and '
                'consent are never restored; these accounts return as manual accounts '
                'until banking is connected again.';
      final compatibility =
          preview.schemaVersion == currentDatabaseSchemaVersion
          ? 'Current schema'
          : 'Compatible older schema';
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Restore backup?'),
          content: SingleChildScrollView(
            child: Text(
              'Modified: ${_dateText(preview.modified)}\n'
              'Compatibility: $compatibility • schema ${preview.schemaVersion} '
              '→ $currentDatabaseSchemaVersion • BudgetMate $appDisplayVersion\n\n'
              'Recurring payments: ${preview.recurring}\n'
              'Preserved recurring occurrences: ${preview.preservedOccurrences}\n'
              'One-off transactions: ${preview.oneOffs}\n'
              'Balance checks: ${preview.balances}\n'
              'Accounts: ${preview.accounts}\n'
              'Saved account entries: ${preview.accountEntries}\n'
              'Balance reconciliations: ${preview.reconciliations}\n'
              'Debts: ${preview.debts}\n'
              'Recorded repayments: ${preview.repayments}\n'
              'Future debt payment changes: ${preview.debtPaymentChanges}\n'
              'Debt balance corrections: ${preview.debtBalanceCorrections}\n'
              'Bank holidays: ${preview.holidays}\n\n'
              '$bankingNotice\n\n'
              'Finance data is always restored. You will choose whether to also '
              'restore low-balance/backup preferences, currency/locale, appearance '
              'and onboarding state. PIN verifier, biometric state and live bank '
              'consent are never restored.\n\n'
              'A verified Safety Backup of the current data will be created first.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final restorePreferences = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Restore preferences too?'),
          content: const Text(
            'Finance only keeps this installation’s appearance, accessibility, '
            'locale, update-channel and backup settings. Finance + preferences '
            'restores those non-secret preferences from the Recovery Backup.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Finance only'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Finance + preferences'),
            ),
          ],
        ),
      );
      if (restorePreferences == null) return;
      if (!await _guardSensitiveContinuation(context)) return;
      final safety = await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-restore',
      );
      if (!await _guardSensitiveContinuation(context)) return;
      try {
        widget.store.restoreFromBackup(
          path,
          passphrase: passphrase,
          restorePreferences: restorePreferences,
        );
      } catch (e, stack) {
        await LocalDiagnostics.record(e, stack);
        var recovered = false;
        try {
          widget.store.restoreFromBackup(safety.path);
          widget.store.refreshFinancialSnapshot();
          recovered = widget.store.verifyIntegrity() == 'ok';
        } catch (restoreError, restoreStack) {
          await LocalDiagnostics.record(restoreError, restoreStack);
        }
        if (!recovered) {
          await LocalDiagnostics.requireRecovery(
            operation: 'Recovery Backup restore',
            message:
                'Restore failed and the Safety Backup rollback could not '
                'be verified.',
            failureType: e.runtimeType.toString(),
          );
        }
        if (mounted) {
          final message = recovered
              ? 'Restore failed. The verified Safety Backup was restored.'
              : 'Restore failed and rollback could not be verified. '
                    'Recovery is now required before normal use can continue.';
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
        return;
      }
      if (asSync)
        widget.store.setLastSync(DateTime.now(), 'Imported transfer file');
      widget.onChanged();
      widget.onAppSettingsChanged();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recovery Backup restored.')),
        );
      }
    });
  }

  Future<void> resetData() async {
    if (_resetBusy) return;
    _resetBusy = true;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reset financial data?'),
          content: const Text(
            'Recurring payments, balances, debts and imported holidays will '
            'be cleared. A Safety Backup will be created first. Create a '
            'Recovery Backup separately if you need a copy that survives '
            'reinstall.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Reset financial data'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      if (!await _guardSensitiveContinuation(context)) return;
      await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-reset',
      );
      if (!await _guardSensitiveContinuation(context)) return;
      widget.store.clearFinancialData();
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Financial data reset')));
      }
    } finally {
      _resetBusy = false;
    }
  }

  Future<void> openGithubUpdates() async {
    final uri = Uri.parse(
      'https://github.com/phuk-prog/Private/actions/workflows/local-only-build.yml',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open GitHub.')));
    }
  }

  @override
  Future<void> _showSettingsSection(
    String title,
    Widget Function() build,
  ) async {
    if (_settingsSectionOpen) return;
    _settingsSectionOpen = true;
    try {
      await Navigator.of(context).push<void>(
        moneyPageRoute<void>(
          settings: RouteSettings(
            name: 'settings/${title.toLowerCase().replaceAll(' ', '-')}',
          ),
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: _sectionTick,
            builder: (_, __, ___) => _Page(title: title, children: [build()]),
          ),
        ),
      );
    } finally {
      _settingsSectionOpen = false;
      if (mounted) setState(() {});
    }
  }

  /// A setting chosen from a short list.
  Widget _pickRow<T>(
    String label,
    Map<T, String> options,
    T value,
    ValueChanged<T>? apply,
  ) => _ChoiceRow(
    label,
    options[value] ?? '$value',
    apply == null
        ? null
        : () async {
            final picked = await _choose<T>(
              context,
              title: label,
              options: options,
              selected: value,
            );
            if (picked == null || !mounted || picked.value == value) return;
            apply(picked.value);
            setState(() {});
          },
  );

  void _setRegion(String region) {
    final through = addCalendarDays(day(DateTime.now()), -1);
    widget.store.setRegionPreservingHistory(
      region,
      through: through,
      frozenOccurrences: buildRegionHistoryFreeze(
        recurring: widget.store.recurringPayments(),
        oldRegion: widget.store.region,
        customHolidays: widget.store.holidays(),
        through: through,
      ),
    );
    widget.onChanged();
  }

  Future<void> _showCalendarSettings() async {
    await _showSettingsSection('Currency and region', () {
      final store = widget.store;
      final locked = store.hasFinancialData;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          _RowsCard([
            _ChoiceRow(
              'Low balance limit',
              _shortMoney(store.lowBalanceThresholdCents),
              () => _openPage<void>(
                context,
                'settings/low-balance',
                _LimitForm(
                  title: 'Low balance limit',
                  label: 'Warn me below',
                  note: 'Days that end below this are marked on your calendar.',
                  cents: store.lowBalanceThresholdCents,
                  allowNegative: true,
                  onSave: (cents) {
                    store.setLowBalanceThresholdCents(cents);
                    widget.onChanged();
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
            _pickRow<String>(
              'Bank holidays',
              const {
                'england_wales': 'England & Wales',
                'scotland': 'Scotland',
                'northern_ireland': 'Northern Ireland',
              },
              store.region,
              _setRegion,
            ),
            _pickRow<String>(
              'Currency',
              const {
                'GBP': 'Pounds (£)',
                'EUR': 'Euros (€)',
                'USD': r'Dollars ($)',
              },
              store.currencyCode,
              locked
                  ? null
                  : (v) {
                      store.setCurrencyCode(v);
                      widget.onAppSettingsChanged();
                    },
            ),
            _pickRow<String>(
              'Dates in reports',
              const {
                'DD/MM/YYYY': '31/12/2026',
                'MM/DD/YYYY': '12/31/2026',
                'YYYY-MM-DD': '2026-12-31',
              },
              store.dateFormat,
              (v) {
                store.setDateFormat(v);
                widget.onAppSettingsChanged();
              },
            ),
          ]),
          if (locked)
            const _Note(
              'You can only change the currency while the app is empty, because '
              'your amounts would not be converted.',
            ),
        ]),
      );
    });
  }

  Future<void> _setScreenPrivacy(bool value) async {
    final store = widget.store;
    final onAppSettingsChanged = widget.onAppSettingsChanged;
    final previous = store.screenPrivacyEnabled;
    final applied = await ScreenPrivacy.setSecure(value);
    if (!applied) {
      if (mounted) {
        _say(context, 'This could not be changed on your phone.');
      }
      return;
    }
    try {
      store.setScreenPrivacyEnabled(value);
      if (mounted) onAppSettingsChanged();
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      final restored = await ScreenPrivacy.setSecure(previous);
      if (mounted) {
        _say(
          context,
          restored
              ? 'This could not be saved. It is back to how it was.'
              : 'This could not be saved. Restart BudgetMate before relying on screenshot protection.',
        );
      }
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _setBiometric(bool value) async {
    if (value && !await SecureAuth.biometricAvailable()) {
      if (mounted) _say(context, 'Your phone does not have this set up.');
      return;
    }
    await SecureAuth.setBiometricEnabled(value);
    if (mounted) setState(() {});
  }

  Future<void> _showSecuritySettings() async {
    await _showSettingsSection('Lock and privacy', () {
      final store = widget.store;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          _RowsCard([
            _LinkRow(
              store.pinEnabled ? 'Change PIN' : 'Set a PIN',
              detail: store.pinEnabled
                  ? 'Your PIN is on'
                  : 'Ask for 6 digits when the app opens',
              onTap: () async {
                await setPin();
                if (mounted) setState(() {});
              },
            ),
            if (store.pinEnabled) ...[
              FutureBuilder<bool>(
                future: SecureAuth.biometricEnabled(),
                builder: (_, snapshot) => _SwitchRow(
                  'Fingerprint or face',
                  'Your PIN still works too',
                  snapshot.data ?? false,
                  _setBiometric,
                ),
              ),
              _pickRow<int>(
                'Lock again',
                const {
                  0: 'Straight away',
                  60: 'After 1 minute',
                  300: 'After 5 minutes',
                  -1: 'When the app closes',
                },
                store.lockTimeoutSeconds,
                store.setLockTimeoutSeconds,
              ),
            ],
            _SwitchRow(
              'Hide from screenshots',
              'Also hides your money when you switch between apps',
              store.screenPrivacyEnabled,
              _setScreenPrivacy,
            ),
          ]),
          if (store.pinEnabled)
            _SoftButton('Turn PIN off', disablePin, danger: true),
          const _Note(
            'Everything stays on this phone, and your data is encrypted. '
            'Widgets, reminders and your calendar keep a small copy of '
            'what they show if you turn them on.',
          ),
        ]),
      );
    });
  }

  static const _backupEvery = {
    1: 'Every day',
    7: 'Every 7 days',
    14: 'Every 14 days',
    30: 'Every 30 days',
    60: 'Every 60 days',
    90: 'Every 90 days',
  };

  Future<int?> _customAutomaticBackupDays() async {
    final controller = TextEditingController(
      text: widget.store.automaticBackupDays > 0
          ? widget.store.automaticBackupDays.toString()
          : '30',
    );
    final focus = FocusNode();
    String? validation;
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Custom automatic backup frequency'),
          content: TextField(
            controller: controller,
            focusNode: focus,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Days',
              helperText: 'Choose between 1 and 3650 days.',
              errorText: validation,
            ),
            onChanged: (_) {
              if (validation != null) setDialogState(() => validation = null);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final days = int.tryParse(controller.text.trim());
                if (days == null || days < 1 || days > 3650) {
                  setDialogState(
                    () => validation = 'Enter a whole number from 1 to 3650.',
                  );
                  focus.requestFocus();
                  return;
                }
                Navigator.pop(dialogContext, days);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _createRecoveryBackup() async {
    await _asyncActions.run<void>(_recoveryBackupAction, () async {
      final passphrase = await _transferPassphrase(confirm: true);
      if (passphrase == null) return;
      if (!await _guardSensitiveContinuation(context)) return;
      final uri = await BackupService.exportRecoveryBackup(
        widget.store,
        passphrase,
      );
      if (context.mounted && uri != null) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Recovery Backup created. Keep its passphrase somewhere safe.',
            ),
          ),
        );
      }
    });
  }

  Future<bool> _confirmSafetyBackupAction(
    BuildContext dialogContext,
    SafetyBackupEntry item, {
    required bool restore,
  }) async {
    final when = '${_dateText(item.createdAt)} ${_timeText(item.createdAt)}';
    final ok = await showDialog<bool>(
      context: dialogContext,
      builder: (confirmContext) => AlertDialog(
        title: Text(
          restore ? 'Restore Safety Backup?' : 'Delete Safety Backup?',
        ),
        content: Text(
          restore
              ? 'This replaces everything in the app with your data from $when. '
                    'A Safety Backup of your current data is made first.'
              : 'The backup from $when will be deleted. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(confirmContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(confirmContext, true),
            child: Text(restore ? 'Restore' : 'Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _manageSafetyBackups() async {
    var backups = await BackupService.listSafetyBackups(widget.store);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Safety Backups'),
          content: SizedBox(
            width: 560,
            child: backups.isEmpty
                ? const Text(
                    'No Safety Backups are stored in this installation yet.',
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: backups.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = backups[index];
                      final sizeMb = item.sizeBytes / (1024 * 1024);
                      return ListTile(
                        leading: Icon(
                          item.verified
                              ? Icons.verified_user_outlined
                              : Icons.warning_amber_outlined,
                        ),
                        title: Text(
                          item.reason == 'auto'
                              ? 'Automatic Safety Backup'
                              : item.reason.startsWith('before-')
                              ? 'Pre-change Safety Backup'
                              : 'Manual Safety Backup',
                        ),
                        subtitle: Text(
                          '${_dateText(item.createdAt)} ${_timeText(item.createdAt)}'
                          ' • ${sizeMb.toStringAsFixed(1)} MB'
                          ' • ${item.verified ? 'verified' : 'verification failed'}',
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) async {
                            if (!await _confirmSafetyBackupAction(
                              dialogContext,
                              item,
                              restore: action == 'restore',
                            )) {
                              return;
                            }
                            String message;
                            try {
                              if (action == 'delete') {
                                await BackupService.deleteSafetyBackup(item);
                                message = 'Safety Backup deleted';
                              } else {
                                await BackupService.restoreSafetyBackup(
                                  widget.store,
                                  item,
                                );
                                widget.onChanged();
                                widget.onAppSettingsChanged();
                                message = 'Safety Backup restored';
                              }
                            } catch (e, stack) {
                              await LocalDiagnostics.record(e, stack);
                              message = action == 'delete'
                                  ? 'The Safety Backup could not be deleted.'
                                  : 'The Safety Backup could not be restored.';
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(
                                this.context,
                              ).showSnackBar(SnackBar(content: Text(message)));
                            }
                            backups = await BackupService.listSafetyBackups(
                              widget.store,
                            );
                            if (dialogContext.mounted) setDialogState(() {});
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'restore',
                              enabled: item.verified,
                              child: const Text('Restore verified backup'),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete backup'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createSafetyBackup() async {
    await _asyncActions.run<void>(_safetyBackupAction, () async {
      await BackupService.createSafetyBackup(
        widget.store,
        reason: 'manual-safety',
      );
      _lastManualBackup = DateTime.now();
      if (mounted) _say(context, 'Backed up on this phone');
    });
  }

  Future<void> _showBackupSettings() async {
    DateTime? latest;
    // Backups made by hand are files, and checking them can take a moment.
    BackupService.listSafetyBackups(widget.store)
        .then((saved) {
          for (final b in saved) {
            if (latest == null || b.createdAt.isAfter(latest!)) {
              latest = b.createdAt;
            }
          }
          if (mounted) setState(() {});
        })
        .catchError((Object e, StackTrace stack) {
          LocalDiagnostics.record(e, stack);
        });
    await _showSettingsSection('Backups', () {
      final palette = _BlocksPalette.of(context);
      final days = widget.store.automaticBackupDays;
      final copy = widget.store.lastBackupAt;
      for (final at in [
        widget.store.lastAutomaticBackupAt,
        _lastManualBackup,
        copy,
      ]) {
        if (at != null && (latest == null || at.isAfter(latest!))) latest = at;
      }
      final at = latest;
      final only = copy == null;
      final color = at == null || only ? palette.warning : palette.good;
      final ink = moneyReadableForeground(color);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          _BlocksCard(
            color: color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  at == null
                      ? 'Not backed up yet'
                      : sameDay(at, DateTime.now())
                      ? 'Backed up today'
                      : 'Backed up ${_onDay(at)}',
                  style: _blocksDisplay(23, ink),
                ),
                Text(
                  copy == null
                      ? 'Your only copy is on this phone. If you lose the '
                            'phone, you lose your data.'
                      : 'Copy to keep saved ${_onDay(copy)}.',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
          _RowsCard([
            _SwitchRow(
              'Remind me to save a copy',
              widget.store.option(_copyReminder) == '0'
                  ? 'Off'
                  : 'On Home, every 30 days',
              widget.store.option(_copyReminder) != '0',
              (on) {
                widget.store.setOption(_copyReminder, on ? '1' : '0');
                widget.onChanged();
                setState(() {});
              },
            ),
            _SwitchRow(
              'Back up by itself',
              days <= 0
                  ? 'Off'
                  : 'Every ${days == 1 ? 'day' : '$days days'}, on this phone',
              days > 0,
              (on) {
                widget.store.setAutomaticBackupDays(on ? 30 : 0);
                setState(() {});
              },
            ),
            if (days > 0)
              _ChoiceRow(
                'How often',
                _backupEvery[days] ?? 'Every $days days',
                () async {
                  final picked = await _choose<int>(
                    context,
                    title: 'How often',
                    options: {..._backupEvery, -1: 'Another number of days'},
                    selected: _backupEvery.containsKey(days) ? days : -1,
                  );
                  if (picked == null || !mounted) return;
                  final chosen = picked.value == -1
                      ? await _customAutomaticBackupDays()
                      : picked.value;
                  if (chosen == null || !mounted) return;
                  widget.store.setAutomaticBackupDays(chosen);
                  setState(() {});
                },
              ),
          ]),
          _BigButton(
            _asyncActions.isRunning(_recoveryBackupAction)
                ? 'Saving…'
                : 'Save a copy to keep',
            _asyncActions.isRunning(_recoveryBackupAction)
                ? null
                : _createRecoveryBackup,
          ),
          const _Note(
            'Protected with a passphrase. You need this copy if you change or '
            'lose your phone.',
          ),
          _RowsCard([
            _LinkRow(
              _asyncActions.isRunning(_safetyBackupAction)
                  ? 'Backing up…'
                  : 'Back up on this phone now',
              detail: 'A quick copy in case you want to undo something',
              onTap: _asyncActions.isRunning(_safetyBackupAction)
                  ? null
                  : _createSafetyBackup,
            ),
            _LinkRow(
              'Go back to an earlier backup',
              detail: 'Kept on this phone',
              onTap: _manageSafetyBackups,
            ),
            _LinkRow(
              _asyncActions.isRunning(_restoreAction)
                  ? 'Restoring…'
                  : 'Restore a saved copy',
              detail: 'From a file',
              onTap: _asyncActions.isRunning(_restoreAction) ? null : restore,
            ),
          ]),
        ]),
      );
    });
  }

  Future<void> _verifyData() async {
    final result = await _asyncActions.run<String>(
      _integrityAction,
      widget.store.verifyIntegrityInBackground,
    );
    if (result == null || !mounted) return;
    setState(() => _lastIntegrityResult = result);
    _say(
      context,
      result == 'ok' ? 'Your data is all good' : 'Problem found: $result',
    );
  }

  Future<void> _exportCsv() async {
    if (!await _confirm(
      context,
      title: 'Save a spreadsheet file?',
      message:
          'This file is not protected. Anyone who can open it can read your '
          'balances, payments and debts.',
      action: 'Save file',
    )) {
      return;
    }
    final uri = await BackupService.exportCsvReport(widget.store);
    if (mounted && uri != null) _say(context, 'File saved');
  }

  Future<void> _showChanges() => _openPage<void>(
    context,
    'settings/changes',
    _Page(
      title: 'Change history',
      children: [
        for (final r in widget.store.recentAudit(limit: 100))
          _Note(
            '${'${r['entity_type']}'.replaceAll('_', ' ')}: ${r['action']}\n'
            '${r['created_at']} ${r['details'] ?? ''}',
          ),
      ],
    ),
  );

  Future<void> _showDataHistory() async {
    await _showSettingsSection('Import and export', () {
      final checking = _asyncActions.isRunning(_integrityAction);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          _RowsCard([
            _LinkRow(
              'Import from Excel',
              detail: 'Shows what it found before changing anything',
              onTap: widget.onImport,
            ),
            _LinkRow(
              'Save as a spreadsheet',
              detail: 'Balances, payments and debts as a CSV file',
              onTap: _exportCsv,
            ),
            _LinkRow(
              'Change history',
              detail: 'The last 100 changes',
              onTap: _showChanges,
            ),
            _LinkRow(
              checking ? 'Checking…' : 'Check my data',
              detail: 'Looks for damage without changing anything',
              onTap: checking ? null : _verifyData,
            ),
          ]),
          _SoftButton('Reset financial data', resetData, danger: true),
          const _Note('A backup is made on this phone before a reset.'),
        ]),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final days = store.automaticBackupDays;
    final lastAuto = store.lastAutomaticBackupAt;
    final due =
        days > 0 &&
        (lastAuto == null ||
            DateTime.now().difference(lastAuto).inDays >= days);
    final copy = store.lastBackupAt;
    final banks = store.bankConnectionStates();
    final bankProblem = banks.any(
      (state) => const {
        'expiring_soon',
        'reauth_required',
        'expired',
        'error',
      }.contains(state.status),
    );
    final damaged =
        _lastIntegrityResult != null && _lastIntegrityResult != 'ok';
    const warn = Icons.warning_amber_rounded;
    const modes = {'light': 'Light', 'dark': 'Dark', 'system': 'Same as phone'};
    return _Page(
      title: 'Settings',
      children: [
        _RowsCard([
          _LinkRow(
            'Look and text size',
            detail:
                '${modes[store.themeMode] ?? 'Dark'}, ${store.textSize} text',
            onTap: _showAppearance,
          ),
          _LinkRow(
            'Currency and region',
            detail:
                '${store.currencySymbol}, ${_regionLabel(store.region)}, low '
                'balance ${_shortMoney(store.lowBalanceThresholdCents)}',
            onTap: _showCalendarSettings,
          ),
          _LinkRow(
            'Lock and privacy',
            detail: store.pinEnabled ? 'PIN on' : 'No PIN set',
            warning: store.pinEnabled && store.screenPrivacyEnabled
                ? null
                : warn,
            onTap: _showSecuritySettings,
          ),
          _LinkRow(
            'Backups',
            detail: due
                ? 'A backup is due'
                : copy == null
                ? 'No copy saved to keep'
                : 'Copy saved ${_onDay(copy)}',
            warning: due || copy == null ? warn : null,
            onTap: _showBackupSettings,
          ),
          _LinkRow(
            'Import and export',
            detail: damaged ? 'Your data needs checking' : 'Excel, CSV, reset',
            warning: damaged ? warn : null,
            onTap: _showDataHistory,
          ),
          _LinkRow(
            'Connections',
            detail: bankProblem
                ? 'Your bank connection needs attention'
                : banks.isEmpty
                ? 'Nothing connected'
                : '${banks.length} connected',
            warning: bankProblem ? warn : null,
            onTap: _showConnections,
          ),
          _LinkRow(
            'App updates',
            detail: 'Version $appDisplayVersion',
            onTap: _showUpdates,
          ),
        ]),
      ],
    );
  }
}

String _regionLabel(String r) => r == 'scotland'
    ? 'Scotland'
    : r == 'northern_ireland'
    ? 'Northern Ireland'
    : 'England & Wales';
String _timeText(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _money(int? cents) =>
    formatMoneyDisplay(cents, currencySymbol: _currencySymbol);

String _monthName(DateTime d) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${names[d.month - 1]} ${d.year}';
}

String _dateText(DateTime d) {
  final dd = d.day.toString().padLeft(2, '0'),
      mm = d.month.toString().padLeft(2, '0'),
      yyyy = d.year.toString();
  if (_displayDateFormat == 'MM/DD/YYYY') return '$mm/$dd/$yyyy';
  if (_displayDateFormat == 'YYYY-MM-DD') return '$yyyy-$mm-$dd';
  return '$dd/$mm/$yyyy';
}

/// Sets one amount on its own page.
class _LimitForm extends StatefulWidget {
  final String title, label, note;
  final int cents;
  final bool allowNegative;
  final bool allowZero;
  final ValueChanged<int> onSave;

  /// Adds a Remove button when given.
  final VoidCallback? onRemove;
  const _LimitForm({
    required this.title,
    required this.label,
    required this.note,
    required this.cents,
    this.allowNegative = false,
    this.allowZero = true,
    required this.onSave,
    this.onRemove,
  });

  @override
  State<_LimitForm> createState() => _LimitFormState();
}

class _LimitFormState extends State<_LimitForm> {
  late final String _original = !widget.allowZero && widget.cents == 0
      ? ''
      : formatFinancialAmount(widget.cents);
  late final _amount = TextEditingController(text: _original);
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseFinancialAmount(
      _amount.text,
      allowNegative: widget.allowNegative,
      allowZero: widget.allowZero,
    );
    setState(
      () => _error = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount'),
    );
    if (_error != null) return _focus.requestFocus();
    Navigator.of(context).pop();
    widget.onSave(amount.minorUnits!);
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: widget.title,
    unsaved: _amount.text != _original,
    bottom: widget.onRemove == null
        ? _BigButton('Save', _save)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BigButton('Save', _save),
              const SizedBox(height: 8),
              _SoftButton('Remove', () {
                Navigator.of(context).pop();
                widget.onRemove!();
              }, danger: true),
            ],
          ),
    children: [
      _AmountCard(
        widget.label,
        _amount,
        focus: _focus,
        error: _error,
        note: widget.note,
      ),
    ],
  );
}
