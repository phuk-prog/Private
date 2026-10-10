part of '../../main.dart';

/// PIN set/disable, re-authentication and the Security & privacy section.
extension _SettingsSecurity on _SettingsTabState {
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
        _update(() {});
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
      if (mounted) _update(() {});
    } finally {
      _pinChangeBusy = false;
    }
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
                if (mounted) _update(() {});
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
                  if (mounted) _update(() {});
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
                  if (mounted) _update(() {});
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
