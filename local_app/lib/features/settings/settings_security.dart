part of '../../main.dart';

extension _SettingsSecurity on _SettingsTabState {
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
                if (mounted) _updateSettings(() {});
              },
              child: Text(widget.store.pinEnabled ? 'Change' : 'Set PIN'),
            ),
          ),
          StatefulBuilder(
            builder: (privacyContext, setPrivacyState) => SwitchListTile(
              secondary: const Icon(Icons.visibility_off_outlined),
              title: const Text('Protect screenshots and recent-app previews'),
              subtitle: const Text(
                'On by default for new installs. Turn this off only if you want to allow Android screenshots/screen recording where supported and unmask financial details in app previews.',
              ),
              value: widget.store.screenPrivacyEnabled,
              onChanged: (value) async {
                // The section route owns its own widget subtree, so parent
                // Settings setState calls cannot refresh this already-pushed
                // control. Rebuild the route-local switch after persistence.
                final store = widget.store;
                final onAppSettingsChanged = widget.onAppSettingsChanged;
                final previous = store.screenPrivacyEnabled;
                final applied = await ScreenPrivacy.setSecure(value);
                if (!applied) {
                  if (!privacyContext.mounted) return;
                  ScaffoldMessenger.of(privacyContext).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Screen privacy could not be changed on this device. The saved setting was not changed.',
                      ),
                    ),
                  );
                  setPrivacyState(() {});
                  return;
                }
                try {
                  store.setScreenPrivacyEnabled(value);
                  if (mounted) onAppSettingsChanged();
                } catch (e, stack) {
                  await LocalDiagnostics.record(e, stack);
                  final restored = await ScreenPrivacy.setSecure(previous);
                  if (!privacyContext.mounted) return;
                  ScaffoldMessenger.of(privacyContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        restored
                            ? 'Screen privacy setting could not be saved. The previous protection state was restored.'
                            : 'Screen privacy setting could not be saved and the previous protection state could not be restored. Restart Money Calendar before relying on screenshot protection.',
                      ),
                    ),
                  );
                  setPrivacyState(() {});
                  return;
                }
                if (privacyContext.mounted) setPrivacyState(() {});
              },
            ),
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
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Biometric unlock is not available on this device.',
                          ),
                        ),
                      );
                    }
                    return;
                  }
                  await SecureAuth.setBiometricEnabled(value);
                  if (mounted) _updateSettings(() {});
                },
              ),
            ),
          if (widget.store.pinEnabled)
            DropdownButtonFormField<int>(
              initialValue: widget.store.lockTimeoutSeconds,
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
                  if (mounted) _updateSettings(() {});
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
}
