part of '../../main.dart';

/// Calendar, Data & history, Help & about sections and settings search.
extension _SettingsSections on _SettingsTabState {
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
                  if (mounted) _update(() {});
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
                  if (mounted) _update(() {});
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
              if (mounted) _update(() {});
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
            onTap: _asyncActions.isRunning(_SettingsTabState._integrityAction)
                ? null
                : () async {
                    final result = await _asyncActions.run<String>(
                      _SettingsTabState._integrityAction,
                      widget.store.verifyIntegrityInBackground,
                    );
                    if (result == null || !mounted) return;
                    _update(() => _lastIntegrityResult = result);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          result == 'ok'
                              ? 'Database check passed'
                              : 'Database check: $result',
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

  Future<void> _showHelpAbout() async {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final health = await widget.store.verifyIntegrityInBackground();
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
}
