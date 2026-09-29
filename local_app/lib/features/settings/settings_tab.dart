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
    with _SettingsAppearanceModule {
  bool _settingsSectionOpen = false;
  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _recoveryBackupAction = 'recovery-backup';
  static const _restoreAction = 'restore-backup';
  static const _safetyBackupAction = 'safety-backup';
  static const _updateInstallAction = 'update-install';
  bool _resetBusy = false;
  bool _pinChangeBusy = false;
  @override
  void initState() {
    super.initState();
    _asyncActions.addListener(_asyncActionChanged);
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
      a.dispose();
      b.dispose();
      pinFocus.dispose();
      confirmPinFocus.dispose();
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
              'Restored settings include low-balance/backup preferences, '
              'currency/locale, appearance and onboarding state. PIN verifier, '
              'biometric state and live bank consent are not restored.\n\n'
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
      if (!await _guardSensitiveContinuation(context)) return;
      final safety = await BackupService.createSafetyBackup(
        widget.store,
        reason: 'before-restore',
      );
      if (!await _guardSensitiveContinuation(context)) return;
      try {
        widget.store.restoreFromBackup(path, passphrase: passphrase);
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

  Future<void> _showCalendarSettings() async {
    await _showSettingsSection(
      'Calendar & planning',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: const Text('Low balance threshold'),
            subtitle: Text(
              'Highlight calendar days below ${_money(widget.store.lowBalanceThresholdCents)}',
            ),
            trailing: TextButton(
              onPressed: () async {
                final c = TextEditingController(
                  text: formatFinancialAmount(
                    widget.store.lowBalanceThresholdCents,
                  ),
                );
                final v = await showDialog<int>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Low balance threshold'),
                    content: TextField(
                      controller: c,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount $_currencySymbol',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          final result = parseFinancialAmount(
                            c.text,
                            allowNegative: true,
                          );
                          if (!result.isValid) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  financialInputErrorText(
                                    result.error,
                                    fieldName: 'Low balance threshold',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(d, result.minorUnits);
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                c.dispose();
                if (v != null) {
                  widget.store.setLowBalanceThresholdCents(v);
                  widget.onChanged();
                  if (mounted) setState(() {});
                }
              },
              child: const Text('Change'),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Bank balance correction threshold'),
            subtitle: Text(
              'When connected banking is enabled, replace the calculated cash balance when the bank differs by at least ${_money(widget.store.bankBalanceCorrectionThresholdCents)}.',
            ),
            trailing: TextButton(
              onPressed: () async {
                final c = TextEditingController(
                  text: formatFinancialAmount(
                    widget.store.bankBalanceCorrectionThresholdCents,
                  ),
                );
                final v = await showDialog<int>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Bank balance correction threshold'),
                    content: TextField(
                      controller: c,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: false,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount $_currencySymbol',
                        helperText:
                            'One app-wide threshold for all connected accounts.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          final result = parseFinancialAmount(c.text);
                          if (!result.isValid) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  financialInputErrorText(
                                    result.error,
                                    fieldName: 'Correction threshold',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(d, result.minorUnits);
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                c.dispose();
                if (v != null) {
                  widget.store.setBankBalanceCorrectionThresholdCents(v);
                  if (mounted) setState(() {});
                }
              },
              child: const Text('Change'),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: widget.store.region,
            decoration: const InputDecoration(
              labelText: 'Location / bank holidays',
            ),
            items: const [
              DropdownMenuItem(
                value: 'england_wales',
                child: Text('England & Wales'),
              ),
              DropdownMenuItem(value: 'scotland', child: Text('Scotland')),
              DropdownMenuItem(
                value: 'northern_ireland',
                child: Text('Northern Ireland'),
              ),
            ],
            onChanged: (v) async {
              if (v == null || v == widget.store.region) return;
              final through = day(
                DateTime.now(),
              ).subtract(const Duration(days: 1));
              final frozen = buildRegionHistoryFreeze(
                recurring: widget.store.recurringPayments(),
                oldRegion: widget.store.region,
                customHolidays: widget.store.holidays(),
                through: through,
              );
              widget.store.setRegionPreservingHistory(
                v,
                through: through,
                frozenOccurrences: frozen,
              );
              widget.onChanged();
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 10),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Working-day rules'),
            subtitle: Text(
              'Regional bank holidays are used when recurring payments apply their working-day adjustment.',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSecuritySettings() async {
    await _showSettingsSection(
      'Security & privacy',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            leading: Icon(Icons.enhanced_encryption_outlined),
            title: Text('Encrypted local database'),
            subtitle: Text(
              'The live database is encrypted with a device key stored in secure system storage.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(
              widget.store.pinEnabled ? 'PIN lock enabled' : 'PIN lock',
            ),
            subtitle: const Text(
              'New or changed PINs use 6 digits. Existing 4-digit PINs continue to work until changed. Biometrics are available on supported devices.',
            ),
            trailing: FilledButton.tonal(
              onPressed: () async {
                await setPin();
                if (mounted) setState(() {});
              },
              child: Text(widget.store.pinEnabled ? 'Change' : 'Set PIN'),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Text('Protect screenshots and recent-app previews'),
            subtitle: const Text(
              'On by default for new installs. Turn this off only if you want to allow Android screenshots/screen recording where supported and unmask financial details in app previews.',
            ),
            value: widget.store.screenPrivacyEnabled,
            onChanged: (value) async {
              final previous = widget.store.screenPrivacyEnabled;
              final applied = await ScreenPrivacy.setSecure(value);
              if (!mounted) return;
              if (!applied) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Screen privacy could not be changed on this device. The saved setting was not changed.',
                    ),
                  ),
                );
                setState(() {});
                return;
              }
              try {
                widget.store.setScreenPrivacyEnabled(value);
              } catch (e, stack) {
                await LocalDiagnostics.record(e, stack);
                final restored = await ScreenPrivacy.setSecure(previous);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      restored
                          ? 'Screen privacy setting could not be saved. The previous protection state was restored.'
                          : 'Screen privacy setting could not be saved and the previous protection state could not be restored. Restart Money Calendar before relying on screenshot protection.',
                    ),
                  ),
                );
                setState(() {});
                return;
              }
              if (mounted) setState(() {});
            },
          ),
          if (widget.store.pinEnabled)
            FutureBuilder<bool>(
              future: SecureAuth.biometricEnabled(),
              builder: (context, snapshot) => SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('Biometric unlock'),
                subtitle: const Text(
                  'Optional. Your PIN always remains available as the fallback.',
                ),
                value: snapshot.data ?? false,
                onChanged: (value) async {
                  if (value && !await SecureAuth.biometricAvailable()) {
                    if (mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Biometric unlock is not available on this device.',
                          ),
                        ),
                      );
                    return;
                  }
                  await SecureAuth.setBiometricEnabled(value);
                  if (mounted) setState(() {});
                },
              ),
            ),
          if (widget.store.pinEnabled)
            DropdownButtonFormField<int>(
              value: widget.store.lockTimeoutSeconds,
              decoration: const InputDecoration(labelText: 'Lock again'),
              items: const [
                DropdownMenuItem(
                  value: 0,
                  child: Text('Immediately when backgrounded'),
                ),
                DropdownMenuItem(value: 60, child: Text('After 1 minute')),
                DropdownMenuItem(value: 300, child: Text('After 5 minutes')),
                DropdownMenuItem(value: -1, child: Text('When app is closed')),
              ],
              onChanged: (v) {
                if (v != null) {
                  widget.store.setLockTimeoutSeconds(v);
                  if (mounted) setState(() {});
                }
              },
            ),
          if (widget.store.pinEnabled)
            TextButton(
              onPressed: disablePin,
              child: const Text('Turn PIN off'),
            ),
        ],
      ),
    );
  }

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
    controller.dispose();
    focus.dispose();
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

  Future<void> _showBackupSettings() async {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final automaticDays = widget.store.automaticBackupDays;
    final lastAuto = widget.store.lastAutomaticBackupAt;
    final lastRecovery = widget.store.lastBackupAt;

    await _showSettingsSection(
      'Backup & recovery',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.shield_outlined),
            title: const Text('Automatic Safety Backup'),
            subtitle: Text(
              automaticDays <= 0
                  ? 'Off by default. Safety Backups stay inside this installation.'
                  : 'Runs after the app is usable when due • every $automaticDays day${automaticDays == 1 ? '' : 's'}',
            ),
            value: automaticDays > 0,
            onChanged: (enabled) {
              widget.store.setAutomaticBackupDays(enabled ? 30 : 0);
              if (mounted) setState(() {});
            },
          ),
          if (automaticDays > 0)
            DropdownButtonFormField<int>(
              value: const [1, 7, 14, 30, 60, 90].contains(automaticDays)
                  ? automaticDays
                  : -1,
              decoration: const InputDecoration(
                labelText: 'Automatic Safety Backup frequency',
              ),
              items: const [
                DropdownMenuItem(value: 1, child: Text('Daily')),
                DropdownMenuItem(value: 7, child: Text('Every 7 days')),
                DropdownMenuItem(value: 14, child: Text('Every 14 days')),
                DropdownMenuItem(value: 30, child: Text('Every 30 days')),
                DropdownMenuItem(value: 60, child: Text('Every 60 days')),
                DropdownMenuItem(value: 90, child: Text('Every 90 days')),
                DropdownMenuItem(value: -1, child: Text('Custom…')),
              ],
              onChanged: (value) async {
                if (value == null) return;
                if (value == -1) {
                  final custom = await _customAutomaticBackupDays();
                  if (custom == null) return;
                  widget.store.setAutomaticBackupDays(custom);
                } else {
                  widget.store.setAutomaticBackupDays(value);
                }
                if (mounted) setState(() {});
              },
            ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.restore_outlined),
              title: const Text('Safety Backup'),
              subtitle: Text(
                lastAuto == null
                    ? 'No automatic Safety Backup yet. These use the installation key and are for rollback/recovery inside this install.'
                    : 'Last automatic Safety Backup ${_dateText(lastAuto)} at ${_timeText(lastAuto)}',
              ),
              trailing: Text(
                automaticDays <= 0 ? 'Manual only' : 'Protected',
                style: TextStyle(
                  color: colors.positive,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _asyncActions.isRunning(_safetyBackupAction)
                  ? null
                  : () async {
                      await _asyncActions.run<
                        void
                      >(_safetyBackupAction, () async {
                        await BackupService.createSafetyBackup(
                          widget.store,
                          reason: 'manual-safety',
                        );
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Safety Backup created inside this installation.',
                              ),
                            ),
                          );
                        }
                      });
                    },
              icon: const Icon(Icons.shield_outlined),
              label: Text(
                _asyncActions.isRunning(_safetyBackupAction)
                    ? 'Creating Safety Backup…'
                    : 'Create Safety Backup now',
              ),
            ),
          ),
          const Divider(height: 26),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_reset),
              title: const Text('Recovery Backup'),
              subtitle: Text(
                lastRecovery == null
                    ? 'Passphrase protected. Use this after uninstall/reinstall or on another device.'
                    : 'Last Recovery Backup ${_dateText(lastRecovery)} at ${_timeText(lastRecovery)}',
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _asyncActions.isRunning(_recoveryBackupAction)
                  ? null
                  : _createRecoveryBackup,
              icon: const Icon(Icons.save_alt),
              label: Text(
                _asyncActions.isRunning(_recoveryBackupAction)
                    ? 'Creating Recovery Backup…'
                    : 'Create Recovery Backup',
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.restore_page_outlined),
            title: const Text('Restore Recovery Backup'),
            subtitle: Text(
              _asyncActions.isRunning(_restoreAction)
                  ? 'Restore in progress…'
                  : 'Inspect the encrypted backup before replacing current financial data.',
            ),
            trailing: _asyncActions.isRunning(_restoreAction)
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _asyncActions.isRunning(_restoreAction) ? null : restore,
          ),
        ],
      ),
    );
  }

  Future<void> _showUpdates() async {
    await _showSettingsSection(
      'Updates',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.verified_outlined),
            title: Text('Money Calendar $appDisplayVersion'),
            subtitle: const Text('Private Android development build.'),
          ),
          DropdownButtonFormField<String>(
            value: widget.store.updateChannel,
            decoration: const InputDecoration(labelText: 'Update channel'),
            items: const [
              DropdownMenuItem(value: 'stable', child: Text('Stable')),
              DropdownMenuItem(
                value: 'test',
                child: Text('Test / review builds'),
              ),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setUpdateChannel(v);
                if (mounted) setState(() {});
              }
            },
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: const Text('Check for update'),
            subtitle: const Text(
              'Automatic signed-feed checking is approved. Until the private release feed is configured, this opens the authenticated GitHub build source.',
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: openGithubUpdates,
          ),
          const Divider(height: 24),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Advanced',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.install_mobile),
            title: const Text('Install downloaded APK'),
            subtitle: const Text(
              'Verifies Money Calendar package, signer and version before opening the APK.',
            ),
            onTap: _asyncActions.isRunning(_updateInstallAction)
                ? null
                : () async {
                    await _asyncActions.run<
                      void
                    >(_updateInstallAction, () async {
                      final file = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: const ['apk'],
                      );
                      final path = file?.path;
                      if (path == null) return;
                      if (!await _guardSensitiveContinuation(context)) return;
                      try {
                        final verified = await ApkUpdateVerifier.verify(path);
                        if (!context.mounted) return;
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: Text(
                              'Install Money Calendar ${verified.versionName}?',
                            ),
                            content: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Current: $appDisplayVersion • build $appBuildCode',
                                  ),
                                  Text(
                                    'Candidate: ${verified.versionName} • '
                                    'build ${verified.versionCode}',
                                  ),
                                  const Text('Package: $androidPackageId'),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Verified signer SHA-256',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SelectableText(verified.signingSha256),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Selected channel: '
                                    '${widget.store.updateChannel == 'test' ? 'Test / review' : 'Stable'}',
                                  ),
                                  const Text(
                                    'Channel metadata and release notes are not yet '
                                    'cryptographically published inside the local APK.',
                                  ),
                                  const Text(
                                    'Database migration compatibility metadata is not yet '
                                    'published by the APK. A verified Safety Backup will be '
                                    'created before Android opens the installer.',
                                  ),
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, true),
                                child: const Text('Verify & install'),
                              ),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        if (!await _guardSensitiveContinuation(context)) return;
                        await BackupService.createSafetyBackup(
                          widget.store,
                          reason: 'before-update',
                        );
                        if (!await _guardSensitiveContinuation(context)) return;
                        final result = await OpenFilex.open(path);
                        if (context.mounted && result.type != ResultType.done) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Android could not open the verified APK: ${result.message}',
                              ),
                            ),
                          );
                        }
                      } catch (e, stack) {
                        await LocalDiagnostics.record(e, stack);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Update rejected: the APK identity or version could '
                                'not be verified.',
                              ),
                            ),
                          );
                        }
                      }
                    });
                  },
          ),
        ],
      ),
    );
  }

  Future<void> _showDataHistory() async {
    await _showSettingsSection(
      'Data & history',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Verify data'),
            subtitle: const Text(
              'Run SQLite integrity and relationship checks without changing your data',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final result = widget.store.verifyIntegrity();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    result == 'ok'
                        ? 'Database check passed'
                        : 'Database check: ${result}',
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: const Text('Export CSV report'),
            subtitle: const Text(
              'Readable balances, recurring payments and debts.',
            ),
            onTap: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Export plaintext CSV?'),
                  content: const Text(
                    'CSV reports are not encrypted. They contain readable financial '
                    'information such as balances, recurring payments and debts. '
                    'Anyone who can access the saved file may be able to read it.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Export plaintext CSV'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;
              final uri = await BackupService.exportCsvReport(widget.store);
              if (context.mounted && uri != null)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('CSV report saved')),
                );
            },
          ),
          ListTile(
            leading: const Icon(Icons.file_open),
            title: const Text('Import original Excel workbook'),
            subtitle: const Text(
              'Parses locally in the background, validates the workbook and shows a preview before any database write.',
            ),
            onTap: widget.onImport,
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Change history'),
            subtitle: Text(
              '${widget.store.recentAudit(limit: 100).length} recent recorded changes',
            ),
            onTap: () async {
              final rows = widget.store.recentAudit(limit: 100);
              await showDialog<void>(
                context: context,
                builder: (d) => AlertDialog(
                  title: const Text('Recent changes'),
                  content: SizedBox(
                    width: 500,
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        if (rows.isEmpty)
                          const Text('No recorded changes yet.'),
                        for (final r in rows)
                          ListTile(
                            dense: true,
                            title: Text('${r['action']} • ${r['entity_type']}'),
                            subtitle: Text(
                              '${r['created_at']}  ${r['details'] ?? ''}',
                            ),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(d),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined, color: Colors.red),
            title: const Text('Reset financial data'),
            subtitle: const Text('Creates a safety backup first.'),
            onTap: resetData,
          ),
        ],
      ),
    );
  }

  Future<void> _showConnections() async {
    final states = widget.store.bankConnectionStates();
    final needsAction = states.any(
      (state) =>
          state.status == 'expiring_soon' ||
          state.status == 'reauth_required' ||
          state.status == 'expired' ||
          state.status == 'error',
    );

    await _showSettingsSection(
      'Connections',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.devices_other_outlined),
            title: Text('Home Wi-Fi sync'),
            subtitle: Text(
              'Approved for secure same-network pairing using a QR or one-time code. '
              'Pairing and Sync now controls will only appear once authenticated encryption, '
              'conflict handling and atomic incoming-apply protection are complete.',
            ),
            trailing: Chip(label: Text('SETUP')),
            isThreeLine: true,
          ),
          const Divider(height: 24),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.account_balance_outlined),
            title: Text('Connected banking'),
            subtitle: Text(
              'Read-only only. Moneyhub is the first provider target; payments and transfers '
              'remain impossible. Connect/Refresh/Reconnect controls appear only when the '
              'registered provider configuration is present.',
            ),
            isThreeLine: true,
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.info_outline),
            title: Text('Banking status'),
            subtitle: Text(
              'Booked transactions become actuals. Pending transactions stay temporary, '
              'and only verified booked balances can correct Money Calendar automatically.',
            ),
            isThreeLine: true,
          ),
          for (final state in states)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                state.status == 'active'
                    ? Icons.account_balance_rounded
                    : state.status == 'disconnected'
                    ? Icons.link_off_rounded
                    : Icons.warning_amber_rounded,
              ),
              title: Text(
                state.providerKey == 'moneyhub'
                    ? 'Moneyhub'
                    : state.providerKey,
              ),
              subtitle: Text(
                [
                  bankConnectionStatusLabel(state.status),
                  if (state.lastSuccessfulSyncAt != null)
                    'Last sync ${_dateText(state.lastSuccessfulSyncAt!)} ${_timeText(state.lastSuccessfulSyncAt!)}',
                  if (state.consentExpiresAt != null)
                    'Consent until ${_dateText(state.consentExpiresAt!)}',
                ].join(' • '),
              ),
              isThreeLine:
                  state.lastSuccessfulSyncAt != null ||
                  state.consentExpiresAt != null,
            ),
          if (needsAction)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.security_update_warning_outlined),
                title: Text('Bank action may be required'),
                subtitle: Text(
                  'Live reconnect controls will appear when the secure provider connection is enabled. '
                  'Your local financial history stays available in the meantime.',
                ),
                isThreeLine: true,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showHelpAbout() async {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final health = widget.store.verifyIntegrity();
    final sizeMb = widget.store.databaseSizeBytes / (1024 * 1024);
    await _showSettingsSection(
      'Help, diagnostics & about',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(Icons.help_outline),
            title: Text('Offline help'),
            onTap: showHelp,
          ),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('Replay tutorial'),
            subtitle: const Text(
              'Interactive demo data only — nothing is saved to your finances.',
            ),
            onTap: () async {
              await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(builder: (_) => const TutorialFlow()),
              );
            },
          ),
          ListTile(
            leading: Icon(
              health == 'ok' ? Icons.favorite : Icons.warning_amber_rounded,
              color: health == 'ok' ? colors.positive : colors.negative,
            ),
            title: Text('App health'),
            subtitle: Text(
              health == 'ok'
                  ? 'Everything looks good'
                  : 'Database check needs attention: ${health}',
            ),
            trailing: Text(
              health == 'ok' ? 'Good' : 'Check',
              style: TextStyle(
                color: health == 'ok' ? colors.positive : colors.negative,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          ListTile(
            leading: Icon(Icons.description_outlined),
            title: Text('Export diagnostic report'),
            subtitle: Text(
              'Technical information only — no financial values, names, PINs or encryption keys',
            ),
            trailing: Icon(Icons.chevron_right),
            onTap: () async {
              await BackupService.exportDiagnosticReport(widget.store);
            },
          ),
          ListTile(
            leading: Icon(Icons.storage_outlined),
            title: Text('Technical information'),
            subtitle: Text(
              'Database ${sizeMb.toStringAsFixed(2)} MB • Last startup ${widget.store.lastSuccessfulStartup == null ? 'unknown' : '${_dateText(widget.store.lastSuccessfulStartup!)} ${_timeText(widget.store.lastSuccessfulStartup!)}'}',
            ),
          ),
          ListTile(
            leading: Icon(Icons.folder_outlined),
            title: Text('Database location'),
            subtitle: SelectableText(widget.store.path),
          ),
          ListTile(
            leading: Icon(Icons.wifi_off),
            title: Text('Local-first'),
            subtitle: Text(
              'Core financial data remains on-device. Optional online modules are explicit opt-in; this build has no bank/cloud sync enabled and no analytics, ads or telemetry.',
            ),
          ),
          ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Money Calendar $appDisplayVersion'),
            subtitle: Text('Android • private local-first build'),
          ),
        ],
      ),
    );
  }

  void _openSettingsSearchEntry(SettingsSearchEntry entry) {
    switch (entry.id) {
      case 'appearance':
      case 'accessibility':
        _showAppearance();
        break;
      case 'calendar':
      case 'money-region':
        _showCalendarSettings();
        break;
      case 'security':
      case 'danger':
        _showSecuritySettings();
        break;
      case 'backup':
        _showBackupSettings();
        break;
      case 'sync':
      case 'banking':
        _showConnections();
        break;
      case 'updates':
        _showUpdates();
        break;
      case 'data':
      case 'history':
        _showDataHistory();
        break;
      case 'notifications':
      case 'help':
      case 'diagnostics':
      case 'about':
        _showHelpAbout();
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
    final integrity = widget.store.verifyIntegrity();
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
      if (integrity != 'ok')
        (
          icon: Icons.warning_amber_rounded,
          text: 'Data integrity check needs attention',
          action: _showHelpAbout,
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
        action: _showAppearance,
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
        action: _showCalendarSettings,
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
            ? 'Home Wi-Fi sync • banking setup'
            : (bankNeedsAction
                  ? 'Banking action required'
                  : '${bankStates.length} bank connection${bankStates.length == 1 ? '' : 's'} • Home Wi-Fi'),
        action: _showConnections,
      ),
      (
        icon: Icons.system_update_alt,
        title: 'Updates',
        subtitle: '$appDisplayVersion • ${widget.store.updateChannel} channel',
        action: _showUpdates,
      ),
      (
        icon: Icons.import_export,
        title: 'Data, import & export',
        subtitle: 'Import • export • verify data',
        action: _showDataHistory,
      ),
      (
        icon: Icons.history,
        title: 'History & audit trail',
        subtitle: 'Review data history and audit information',
        action: _showDataHistory,
      ),
      (
        icon: Icons.notifications_outlined,
        title: 'Notifications & reminders',
        subtitle: 'Payment and app reminders',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.help_outline,
        title: 'Help & tutorial',
        subtitle: 'Help • replay tutorial',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.monitor_heart_outlined,
        title: 'Diagnostics & app health',
        subtitle: integrity == 'ok'
            ? 'Data integrity OK'
            : 'Attention required',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.info_outline,
        title: 'About & technical information',
        subtitle: 'Money Calendar $appDisplayVersion',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.warning_amber_rounded,
        title: 'Danger zone',
        subtitle: 'Protected reset and destructive actions',
        action: _showSecuritySettings,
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
  if (r.frequency == 'custom' || r.frequency == 'other')
    return 'Every ${r.customEvery ?? 1} ${r.customUnit ?? 'days'}';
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
  if (days < 14) return '${days} days';
  if (days < 60) return '${(days / 7).ceil()} weeks';
  if (days < 730) return '${(days / 30.44).ceil()} months';
  final years = days ~/ 365;
  final months = ((days % 365) / 30.44).round();
  return months == 0 ? '${years} years' : '${years} years ${months} months';
}
