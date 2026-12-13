part of '../../main.dart';

extension _SettingsInformation on _SettingsTabState {
  Future<void> _showReminders() => _showSettingsSection(
    'Notifications & reminders',
    const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.notifications_off_outlined),
          title: Text('Reminders are unavailable in this build'),
          subtitle: Text(
            'Money Calendar does not send payment, debt or low-balance '
            'notifications. Use Calendar and Forecast to review upcoming payments.',
          ),
        ),
        Text(
          'For now, set any essential alerts in your device’s reminder app. '
          'No notification permission is requested here.',
        ),
      ],
    ),
  );

  Future<void> _showHelp() => _showSettingsSection(
    'Help & tutorial',
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.help_outline),
          title: const Text('Offline help'),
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
      ],
    ),
  );

  Future<void> _showDiagnostics() => _showSettingsSection(
    'Diagnostics & app health',
    AnimatedBuilder(
      animation: _health,
      builder: (sectionContext, _) {
        final checking = _health.phase == SettingsHealthPhase.checking;
        final problem = _health.phase == SettingsHealthPhase.problem;
        final checkedAt = _health.lastCheckedAt;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  problem
                      ? Icons.warning_amber_outlined
                      : Icons.health_and_safety_outlined,
                ),
                title: Text(_health.label),
                subtitle: Text(
                  checking
                      ? 'Checking database integrity and relationships locally.'
                      : checkedAt == null
                      ? 'Run a check to review database integrity.'
                      : 'Last attempt: ${_dateText(checkedAt)} '
                            '${_timeText(checkedAt)}. Applies to data at that time.',
                ),
              ),
            ),
            if (problem)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Retry the check or export a diagnostic report for support. '
                  'Do not reset your data to resolve a failed check.',
                ),
              ),
            FilledButton.icon(
              onPressed: checking ? null : _health.run,
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(checking ? 'Checking…' : 'Run integrity check'),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: const Text('Export diagnostic report'),
              subtitle: const Text(
                'Technical information only — no financial values, names, '
                'PINs or encryption keys.',
              ),
              onTap: () async {
                await BackupService.exportDiagnosticReport(widget.store);
              },
            ),
          ],
        );
      },
    ),
  );

  Future<void> _showAbout() => _showSettingsSection(
    'About & technical information',
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Money Calendar $appDisplayVersion'),
          subtitle: Text(
            'Android • build $appBuildCode • private local-first build',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Technical information'),
          subtitle: Text(
            'Database ${(widget.store.databaseSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: const Text('Database location'),
          subtitle: SelectableText(widget.store.path),
        ),
        const ListTile(
          leading: Icon(Icons.wifi_off),
          title: Text('Local-first'),
          subtitle: Text(
            'Core financial data stays on this device. This build has no '
            'bank or cloud sync enabled, analytics, ads or telemetry.',
          ),
        ),
      ],
    ),
  );

  Future<void> _showHistory() {
    final rows = widget.store.recentAudit(limit: 100);
    return _showSettingsSection(
      'History & audit trail',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rows.isEmpty) const Text('No recorded changes yet.'),
          for (final row in rows)
            ListTile(
              title: Text('${row['action']} • ${row['entity_type']}'),
              subtitle: Text('${row['created_at']}  ${row['details'] ?? ''}'),
            ),
        ],
      ),
    );
  }

  Future<void> _showDangerZone() => _showSettingsSection(
    'Danger zone',
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Confirm the reset, then a verified Safety Backup is required '
          'before financial records are removed.',
        ),
        ListTile(
          leading: Icon(
            Icons.delete_sweep_outlined,
            color: Theme.of(context).colorScheme.error,
          ),
          title: const Text('Reset financial data'),
          onTap: resetData,
        ),
      ],
    ),
  );
}
