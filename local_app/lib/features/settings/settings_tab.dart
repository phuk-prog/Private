part of '../../main.dart';

class _SettingsTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onImport;
  final VoidCallback onChanged;
  final VoidCallback onAppSettingsChanged;
  const _SettingsTab({
    required this.store,
    required this.onImport,
    required this.onChanged,
    required this.onAppSettingsChanged,
  });
  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab>
    with _SettingsAppearanceModule, _SettingsConnectionsUpdatesModule {
  bool _settingsSectionOpen = false;
  @override
  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _recoveryBackupAction = 'recovery-backup';
  static const _restoreAction = 'restore-backup';
  static const _safetyBackupAction = 'safety-backup';
  late final SettingsHealthController _health;
  bool _resetBusy = false;
  bool _pinChangeBusy = false;
  @override
  void initState() {
    super.initState();
    _asyncActions.addListener(_asyncActionChanged);
    _health = SettingsHealthController(
      check: widget.store.verifyIntegrityInBackground,
    );
    _health.addListener(_asyncActionChanged);
  }

  void _updateSettings(VoidCallback update) => setState(update);

  void _asyncActionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _asyncActions.removeListener(_asyncActionChanged);
    _asyncActions.dispose();
    _health.removeListener(_asyncActionChanged);
    _health.dispose();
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
                    if (confirmError != null) {
                      setDialogState(() => confirmError = null);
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
    a.dispose();
    b.dispose();
    passphraseFocus.dispose();
    confirmFocus.dispose();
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
    if (!mounted) return false;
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
    pin.dispose();
    if (choice == null) return false;

    final ok = choice == '__biometric__'
        ? await SecureAuth.authenticateBiometric()
        : await SecureAuth.verifyCurrentPin(choice);
    if (!mounted) return false;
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
      if (widget.store.pinEnabled && !await _reauthenticateSecurityChange()) {
        return;
      }
      if (!mounted) return;
      if (!await _guardSensitiveContinuation(context)) return;

      final previousPinEnabled = widget.store.pinEnabled;
      final previousVerifier = await SecureAuth.readVerifier();
      final previousBiometric = await SecureAuth.biometricEnabled();
      final a = TextEditingController(), b = TextEditingController();
      final pinFocus = FocusNode(), confirmPinFocus = FocusNode();
      String? pinError, confirmPinError;
      if (!mounted) return;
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
      a.dispose();
      b.dispose();
      pinFocus.dispose();
      confirmPinFocus.dispose();
      if (p == null) return;
      if (!mounted) return;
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
      if (!mounted) return;
      if (!await _guardSensitiveContinuation(context)) return;
      if (!mounted) return;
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
      if (!mounted) return;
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
      if (!mounted) return;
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
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Backup rejected: $e')));
          }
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
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Restore backup?'),
          content: SingleChildScrollView(
            child: Text(
              'Modified: ${_dateText(preview.modified)}\n'
              'Compatibility: $compatibility • schema ${preview.schemaVersion} '
              '→ $currentDatabaseSchemaVersion • Money Calendar $appDisplayVersion\n\n'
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
      if (!mounted) return;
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
      if (!mounted) return;
      if (!await _guardSensitiveContinuation(context)) return;
      final safety = await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-restore',
      );
      if (!mounted) return;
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
      if (asSync) {
        widget.store.setLastSync(DateTime.now(), 'Imported transfer file');
      }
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
      if (!mounted) return;
      if (!await _guardSensitiveContinuation(context)) return;
      await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-reset',
      );
      if (!mounted) return;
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

  Future<void> showHelp() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Money Calendar help'),
        content: const SingleChildScrollView(
          child: Text(
            'Calendar: every day shows its end-of-day total. A soft coral highlight means the balance is below your chosen threshold. Tap a day to see the adjustments that produced that total.\n\n'
            'Recurring: payments are generated from their schedule and working-day rule. Every 4 weeks means an exact 28-day interval.\n\n'
            'Balance correction: enter the current figures for the account types you choose. Credit-card amounts are treated as money owed. The combined total becomes the balance anchor for that date.\n\n'
            'Debts: the default payment repeats on the selected schedule. Individual payments can be overridden and the final payment is capped at the amount still owed.\n\n'
            'Backup & recovery: Safety Backups stay inside this installation. Recovery Backups are passphrase protected and are the format to keep for reinstall or another device. Automatic Safety Backups are optional and off by default. Connections are managed separately.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Future<void> openGithubUpdates() async {
    final uri = Uri.parse(
      'https://github.com/phuk-prog/Private/actions/workflows/local-only-build.yml',
    );
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (error, stack) {
      await LocalDiagnostics.record(error, stack);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not open GitHub. Try again in your browser.'),
      ),
    );
  }

  @override
  Future<void> _showSettingsSection(String title, Widget child) async {
    if (_settingsSectionOpen) return;
    _settingsSectionOpen = true;
    try {
      await Navigator.of(context).push<void>(
        moneyPageRoute<void>(
          settings: RouteSettings(
            name: 'settings/${title.toLowerCase().replaceAll(' ', '-')}',
          ),
          builder: (pageContext) => Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } finally {
      _settingsSectionOpen = false;
      if (mounted) setState(() {});
    }
  }

  Widget _settingsButton(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap, {
    Color? iconBackground,
    Widget? trailing,
  }) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final rowRadius = layout.id == 0
        ? 16.0
        : layout.radius.clamp(3.0, 28.0).toDouble();
    final iconRadius = layout.id == 0
        ? 13.0
        : (layout.buttonRadius * 0.8).clamp(2.0, 20.0).toDouble();

    return Card(
      margin: EdgeInsets.only(bottom: 9),
      child: InkWell(
        borderRadius: BorderRadius.circular(rowRadius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color:
                      (iconBackground ??
                      Theme.of(
                        context,
                      ).colorScheme.secondary.withValues(alpha: 0.10)),
                  borderRadius: BorderRadius.circular(iconRadius),
                  border: Border.all(color: colors.border),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.secondary,
                  size: 25,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.secondary,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSettingsSearchEntry(SettingsSearchEntry entry) {
    switch (entry.id) {
      case 'appearance':
        _showAppearance();
        break;
      case 'accessibility':
        _showAppearance(section: 'accessibility');
        break;
      case 'calendar':
        _showCalendarSettings();
        break;
      case 'money-region':
        _showMoneySettings();
        break;
      case 'security':
        _showSecuritySettings();
        break;
      case 'danger':
        _showDangerZone();
        break;
      case 'backup':
        _showBackupSettings();
        break;
      case 'sync':
        _showConnections(section: 'sync');
        break;
      case 'banking':
        _showConnections(section: 'banking');
        break;
      case 'updates':
        _showUpdates();
        break;
      case 'data':
        _showDataSettings();
        break;
      case 'history':
        _showHistory();
        break;
      case 'notifications':
        _showReminders();
        break;
      case 'help':
        _showHelp();
        break;
      case 'diagnostics':
        _showDiagnostics();
        break;
      case 'about':
        _showAbout();
        break;
    }
  }

  Future<void> _showSettingsSearch() async {
    var query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final matches = searchSettings(query);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * 0.72,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Search settings',
                        helperText:
                            'Searches setting names and descriptions only.',
                      ),
                      onChanged: (value) => setSheetState(() => query = value),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (_, index) {
                          final entry = matches[index];
                          return ListTile(
                            key: ValueKey('settings-search-${entry.id}'),
                            title: Text(entry.title),
                            subtitle: Text(entry.section),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.pop(sheetContext);
                              _openSettingsSearchEntry(entry);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final automaticDays = widget.store.automaticBackupDays;
    final lastAutomatic = widget.store.lastAutomaticBackupAt;
    final lastRecovery = widget.store.lastBackupAt;
    final backupDue =
        automaticDays > 0 &&
        (lastAutomatic == null ||
            DateTime.now().difference(lastAutomatic).inDays >= automaticDays);
    final integrityProblem = _health.phase == SettingsHealthPhase.problem;
    final bankStates = widget.store.bankConnectionStates();
    final bankNeedsAction = bankStates.any(
      (state) =>
          state.status == 'expiring_soon' ||
          state.status == 'reauth_required' ||
          state.status == 'expired' ||
          state.status == 'error',
    );
    final attention = <({IconData icon, String text, VoidCallback action})>[
      if (backupDue)
        (
          icon: Icons.backup_outlined,
          text: 'Safety Backup is due',
          action: _showBackupSettings,
        ),
      if (lastRecovery == null)
        (
          icon: Icons.phonelink_lock_outlined,
          text: 'Recovery Backup not created',
          action: _showBackupSettings,
        ),
      if (!widget.store.pinEnabled || !widget.store.screenPrivacyEnabled)
        (
          icon: Icons.security_outlined,
          text: 'Security protection needs attention',
          action: _showSecuritySettings,
        ),
      if (bankNeedsAction)
        (
          icon: Icons.account_balance_outlined,
          text: 'Bank connection needs attention',
          action: _showConnections,
        ),
      if (integrityProblem)
        (
          icon: Icons.warning_amber_rounded,
          text: 'Data integrity check needs attention',
          action: _showDiagnostics,
        ),
    ];

    final rows = <({IconData icon, String title, String subtitle, VoidCallback action})>[
      (
        icon: Icons.palette_outlined,
        title: 'Appearance & display',
        subtitle:
            '${widget.store.themeMode} • layout ${widget.store.layoutStyle + 1}',
        action: _showAppearance,
      ),
      (
        icon: Icons.accessibility_new,
        title: 'Accessibility',
        subtitle:
            '${widget.store.textSize} text • ${widget.store.highContrast ? 'high contrast' : 'standard contrast'}',
        action: () => _showAppearance(section: 'accessibility'),
      ),
      (
        icon: Icons.calendar_month_outlined,
        title: 'Calendar & planning',
        subtitle:
            'Daily totals • low balance ${_money(widget.store.lowBalanceThresholdCents)}',
        action: _showCalendarSettings,
      ),
      (
        icon: Icons.payments_outlined,
        title: 'Money & regional settings',
        subtitle:
            '${widget.store.currencySymbol} • ${_regionLabel(widget.store.region)}',
        action: _showMoneySettings,
      ),
      (
        icon: Icons.security_outlined,
        title: 'Security & privacy',
        subtitle:
            '${widget.store.pinEnabled ? 'PIN on' : 'PIN off'} • ${widget.store.screenPrivacyEnabled ? 'screen privacy on' : 'screen privacy off'}',
        action: _showSecuritySettings,
      ),
      (
        icon: Icons.backup_outlined,
        title: 'Backup & recovery',
        subtitle: backupDue
            ? 'Safety Backup due'
            : (lastRecovery == null
                  ? 'Recovery Backup not created'
                  : 'Recovery Backup available'),
        action: _showBackupSettings,
      ),
      (
        icon: Icons.hub_outlined,
        title: 'Connections',
        subtitle: bankStates.isEmpty
            ? 'Wi-Fi sync and banking unavailable'
            : (bankNeedsAction
                  ? 'Saved bank status needs review'
                  : '${bankStates.length} saved connection${bankStates.length == 1 ? '' : 's'} • live sync unavailable'),
        action: _showConnections,
      ),
      (
        icon: Icons.system_update_alt,
        title: 'Updates',
        subtitle: '$appDisplayVersion • manual private downloads',
        action: _showUpdates,
      ),
      (
        icon: Icons.import_export,
        title: 'Data, import & export',
        subtitle: 'Excel import • CSV export',
        action: _showDataSettings,
      ),
      (
        icon: Icons.history,
        title: 'History & audit trail',
        subtitle: 'Review data history and audit information',
        action: _showHistory,
      ),
      (
        icon: Icons.notifications_outlined,
        title: 'Notifications & reminders',
        subtitle: 'Unavailable in this build',
        action: _showReminders,
      ),
      (
        icon: Icons.help_outline,
        title: 'Help & tutorial',
        subtitle: 'Help • replay tutorial',
        action: _showHelp,
      ),
      (
        icon: Icons.monitor_heart_outlined,
        title: 'Diagnostics & app health',
        subtitle: _health.label,
        action: _showDiagnostics,
      ),
      (
        icon: Icons.info_outline,
        title: 'About & technical information',
        subtitle: 'Money Calendar $appDisplayVersion',
        action: _showAbout,
      ),
      (
        icon: Icons.warning_amber_rounded,
        title: 'Danger zone',
        subtitle: 'Protected reset and destructive actions',
        action: _showDangerZone,
      ),
    ];

    return ListView(
      key: const Key('settings-list'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        Text(
          'Settings',
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        Text(
          'Manage Money Calendar without exposing private financial data.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          readOnly: true,
          onTap: _showSettingsSearch,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search settings',
            hintText: 'Theme, backup, PIN, reminders…',
          ),
        ),
        if (attention.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Attention needed',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: [
                for (final item in attention)
                  ListTile(
                    leading: Icon(item.icon, color: colors.negative),
                    title: Text(item.text),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: item.action,
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final row in rows)
          _settingsButton(row.icon, row.title, row.subtitle, row.action),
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

Color _moneyColor(
  int? cents, {
  Color? zeroColor,
  Color? positiveColor,
  Color? negativeColor,
}) {
  if (cents == null || cents == 0) return zeroColor ?? Colors.black87;
  return cents < 0
      ? (negativeColor ?? Colors.red)
      : (positiveColor ?? Colors.green.shade700);
}

Text _moneyValue(
  BuildContext context,
  int? cents, {
  TextStyle? style,
  bool positiveGreen = false,
  Color? zeroColor,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Text(
    _money(cents),
    style: (style ?? DefaultTextStyle.of(context).style).copyWith(
      color: _moneyColor(
        cents,
        zeroColor: zeroColor ?? scheme.onSurface,
        positiveColor: positiveGreen
            ? scheme.tertiary
            : (style?.color ?? DefaultTextStyle.of(context).style.color),
        negativeColor: scheme.error,
      ),
    ),
  );
}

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

String _frequencyText(RecurringPayment r) {
  if (r.frequency == 'monthly') return 'Monthly • day ${r.dueDay ?? 1}';
  if (r.frequency == 'custom' || r.frequency == 'other') {
    return 'Every ${r.customEvery ?? 1} ${r.customUnit ?? 'days'}';
  }
  const labels = {
    'weekly': 'Weekly',
    'every_2_weeks': 'Every 2 weeks',
    'every_4_weeks': 'Every 4 weeks',
    'quarterly': 'Quarterly',
    'yearly': 'Yearly',
  };
  return labels[r.frequency] ?? r.frequency.replaceAll('_', ' ');
}

String _debtFrequencyText(String f) {
  const labels = {
    'weekly': 'Weekly',
    'every_2_weeks': 'Every 2 weeks',
    'monthly': 'Monthly',
    'every_4_weeks': 'Every 4 weeks',
    'quarterly': 'Quarterly',
    'yearly': 'Yearly',
  };
  return labels[f] ?? f.replaceAll('_', ' ');
}

String _payoffDuration(DateTime target) {
  final today = DateTime.now();
  final days = DateTime(
    target.year,
    target.month,
    target.day,
  ).difference(DateTime(today.year, today.month, today.day)).inDays;
  if (days <= 0) return 'Paid off';
  if (days < 14) return '$days days';
  if (days < 60) return '${(days / 7).ceil()} weeks';
  if (days < 730) return '${(days / 30.44).ceil()} months';
  final years = days ~/ 365;
  final months = ((days % 365) / 30.44).round();
  return months == 0 ? '$years years' : '$years years $months months';
}
