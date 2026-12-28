part of '../../main.dart';

/// Connection and update settings are kept separate from Settings orchestration
/// so networking/update work does not require rewriting the full Settings file.
mixin _SettingsConnectionsUpdatesModule on State<_SettingsPage> {
  static const _updateInstallAction = 'update-install';

  AsyncActionGuard get _asyncActions;

  Future<void> _showSettingsSection(String title, Widget Function() build);

  Future<void> openGithubUpdates();

  Future<void> _installApk() async {
    await _asyncActions.run<void>(_updateInstallAction, () async {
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
            title: Text('Install BudgetMate ${verified.versionName}?'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Current: $appDisplayVersion • build $appBuildCode'),
                  Text(
                    'Candidate: ${verified.versionName} • '
                    'build ${verified.versionCode}',
                  ),
                  const Text('Package: $androidPackageId'),
                  const SizedBox(height: 8),
                  const Text(
                    'Verified signer SHA-256',
                    style: TextStyle(fontWeight: FontWeight.bold),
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
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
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
  }

  Future<void> _showUpdates() async {
    await _showSettingsSection('App updates', () {
      final installing = _asyncActions.isRunning(_updateInstallAction);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          const _RowsCard([_ValueRow('Your version', appDisplayVersion)]),
          _RowsCard([
            _LinkRow(
              'Get the latest version',
              detail: 'Opens the download page on GitHub',
              onTap: openGithubUpdates,
            ),
            _LinkRow(
              installing ? 'Checking the file…' : 'Install a downloaded file',
              detail: 'Checks it is really BudgetMate first',
              onTap: installing ? null : _installApk,
            ),
          ]),
        ]),
      );
    });
  }

  Future<void> _showConnections() async {
    await _showSettingsSection('Connections', () {
      final states = widget.store.bankConnectionStates();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _spaced([
          if (states.isEmpty)
            const _BlocksCard(
              child: _Note(
                'Nothing is connected. Linking your bank and sharing between '
                'phones are not ready yet. You can enter everything yourself.',
              ),
            )
          else ...[
            _RowsCard([
              for (final state in states)
                _LinkRow(
                  state.providerKey == 'moneyhub'
                      ? 'Moneyhub'
                      : state.providerKey,
                  detail: [
                    bankConnectionStatusLabel(state.status),
                    if (state.lastSuccessfulSyncAt != null)
                      'last updated ${_onDay(state.lastSuccessfulSyncAt!)}',
                    if (state.consentExpiresAt != null)
                      'allowed until ${_onDay(state.consentExpiresAt!)}',
                  ].join(', '),
                ),
            ]),
            _RowsCard([
              _ChoiceRow(
                'Correct my balance from',
                _shortMoney(widget.store.bankBalanceCorrectionThresholdCents),
                () => _openPage<void>(
                  context,
                  'settings/bank-difference',
                  _LimitForm(
                    title: 'Bank difference',
                    label: 'Correct when it differs by',
                    note:
                        'Smaller differences between your bank and your '
                        'calendar are ignored.',
                    cents: widget.store.bankBalanceCorrectionThresholdCents,
                    onSave: (cents) {
                      widget.store.setBankBalanceCorrectionThresholdCents(
                        cents,
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ),
            ]),
          ],
        ]),
      );
    });
  }
}
