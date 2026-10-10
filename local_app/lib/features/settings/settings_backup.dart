part of '../../main.dart';

/// Backups, restore, reset and the Backup & sync section.
extension _SettingsBackup on _SettingsTabState {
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

  Future<void> restore({bool asSync = false}) async {
    await _asyncActions.run<void>(_SettingsTabState._restoreAction, () async {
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
        _update(() {});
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
              if (mounted) _update(() {});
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
                if (mounted) _update(() {});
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
              onPressed:
                  _asyncActions.isRunning(_SettingsTabState._safetyBackupAction)
                  ? null
                  : () async {
                      await _asyncActions.run<
                        void
                      >(_SettingsTabState._safetyBackupAction, () async {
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
                _asyncActions.isRunning(_SettingsTabState._safetyBackupAction)
                    ? 'Creating Safety Backup…'
                    : 'Create Safety Backup now',
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.history_outlined),
            title: const Text('Manage Safety Backups'),
            subtitle: const Text(
              'Review verification status, restore a known-good copy or delete an old backup.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _manageSafetyBackups,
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
              onPressed:
                  _asyncActions.isRunning(
                    _SettingsTabState._recoveryBackupAction,
                  )
                  ? null
                  : _createRecoveryBackup,
              icon: const Icon(Icons.save_alt),
              label: Text(
                _asyncActions.isRunning(_SettingsTabState._recoveryBackupAction)
                    ? 'Creating Recovery Backup…'
                    : 'Create Recovery Backup',
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.restore_page_outlined),
            title: const Text('Restore Recovery Backup'),
            subtitle: Text(
              _asyncActions.isRunning(_SettingsTabState._restoreAction)
                  ? 'Restore in progress…'
                  : 'Inspect the encrypted backup before replacing current financial data.',
            ),
            trailing: _asyncActions.isRunning(_SettingsTabState._restoreAction)
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _asyncActions.isRunning(_SettingsTabState._restoreAction)
                ? null
                : restore,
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
    await _asyncActions.run<void>(
      _SettingsTabState._recoveryBackupAction,
      () async {
        final passphrase = await _transferPassphrase(confirm: true);
        if (passphrase == null) return;
        if (!await _guardSensitiveContinuation(context)) return;
        final uri = await BackupService.exportRecoveryBackup(
          widget.store,
          passphrase,
        );
        if (context.mounted && uri != null) {
          _update(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Recovery Backup created. Keep its passphrase somewhere safe.',
              ),
            ),
          );
        }
      },
    );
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
                            if (action == 'delete') {
                              await BackupService.deleteSafetyBackup(item);
                            } else if (action == 'restore') {
                              await BackupService.restoreSafetyBackup(
                                widget.store,
                                item,
                              );
                              widget.onChanged();
                              widget.onAppSettingsChanged();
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
}
