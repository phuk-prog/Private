part of '../../main.dart';

extension _SettingsBackup on _SettingsTabState {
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
        if (!mounted) return;
        if (!await _guardSensitiveContinuation(context)) return;
        final uri = await BackupService.exportRecoveryBackup(
          widget.store,
          passphrase,
        );
        if (context.mounted && uri != null) {
          _updateSettings(() {});
          if (!mounted) return;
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
                    separatorBuilder: (_, _) => const Divider(height: 1),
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
              if (mounted) _updateSettings(() {});
            },
          ),
          if (automaticDays > 0)
            DropdownButtonFormField<int>(
              initialValue: const [1, 7, 14, 30, 60, 90].contains(automaticDays)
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
                if (mounted) _updateSettings(() {});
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
}
