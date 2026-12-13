part of '../../main.dart';

/// Connection and update settings are kept separate from Settings orchestration
/// so networking/update work does not require rewriting the full Settings file.
mixin _SettingsConnectionsUpdatesModule on State<_SettingsTab> {
  static const _updateInstallAction = 'update-install';

  AsyncActionGuard get _asyncActions;

  Future<void> _showSettingsSection(String title, Widget child);

  Future<void> openGithubUpdates();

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
          const ListTile(
            leading: Icon(Icons.update_disabled_outlined),
            title: Text('Automatic updates are unavailable'),
            subtitle: Text(
              'Download a private build from GitHub, then use the verified APK '
              'installer below. Stable and test channels are not available yet.',
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: const Text('Open private builds on GitHub'),
            subtitle: const Text(
              'Opens GitHub in your browser. Sign in with an account that has access to this private repository.',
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
                      if (!mounted) return;
                      if (!await _guardSensitiveContinuation(context)) return;
                      try {
                        final verified = await ApkUpdateVerifier.verify(path);
                        if (!context.mounted) return;
                        if (!mounted) return;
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
                                  const Text(
                                    'This manual installer checks app identity and version. '
                                    'It does not verify a stable or test channel.',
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
                        if (!mounted) return;
                        if (!await _guardSensitiveContinuation(context)) return;
                        await BackupService.createSafetyBackup(
                          widget.store,
                          reason: 'before-update',
                        );
                        if (!mounted) return;
                        if (!await _guardSensitiveContinuation(context)) return;
                        final result = await OpenFilex.open(path);
                        if (context.mounted && result.type != ResultType.done) {
                          if (!mounted) return;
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
                          if (!mounted) return;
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

  Future<void> _showConnections({String? section}) async {
    final states = widget.store.bankConnectionStates();
    final needsAction = states.any(
      (state) =>
          state.status == 'expiring_soon' ||
          state.status == 'reauth_required' ||
          state.status == 'expired' ||
          state.status == 'error',
    );

    await _showSettingsSection(
      section == 'banking'
          ? 'Connected banking'
          : section == 'sync'
          ? 'Home Wi-Fi sync'
          : 'Connections',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (section != 'banking') ...[
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.devices_other_outlined),
              title: Text('Home Wi-Fi sync'),
              subtitle: Text(
                'Unavailable in this build. Devices cannot pair or exchange financial '
                'records. Continue using this device locally.',
              ),
              isThreeLine: true,
            ),
          ],
          if (section == null) const Divider(height: 24),
          if (section != 'sync') ...[
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.account_balance_outlined),
              title: Text('Connected banking'),
              subtitle: Text(
                'Live bank connections are unavailable in this build. No bank data '
                'is fetched and existing local records remain available.',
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
                    'This saved connection needs attention, but this build cannot reconnect. '
                    'Your local history stays available; check your bank directly for current balances.',
                  ),
                  isThreeLine: true,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
