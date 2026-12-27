part of '../main.dart';

class _SensitiveActionGuardScope extends InheritedWidget {
  final SensitiveActionContinuationGuard guard;

  const _SensitiveActionGuardScope({required this.guard, required super.child});

  static SensitiveActionContinuationGuard? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_SensitiveActionGuardScope>()
          ?.guard;

  @override
  bool updateShouldNotify(_SensitiveActionGuardScope oldWidget) =>
      oldWidget.guard != guard;
}

Future<bool> _guardSensitiveContinuation(BuildContext context) async {
  final guard = _SensitiveActionGuardScope.maybeOf(context);
  if (guard == null) return context.mounted;
  return guard.waitUntilAvailable(originStillValid: () => context.mounted);
}

class MoneyCalendarApp extends StatefulWidget {
  final LocalDatabase store;
  final bool initiallyUnlocked;

  const MoneyCalendarApp({
    super.key,
    required this.store,
    this.initiallyUnlocked = false,
  });

  @override
  State<MoneyCalendarApp> createState() => _MoneyCalendarAppState();
}

class _MoneyCalendarAppState extends State<MoneyCalendarApp> {
  late bool _onboardingComplete;
  bool _completedOnboardingThisSession = false;
  GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _onboardingComplete = widget.store.onboardingComplete;
    LocalDiagnostics.recoveryNotifier.addListener(_recoverUi);
    LocalDiagnostics.recoveryRequiredNotifier.addListener(
      _recoveryRequiredChanged,
    );
    LocalDiagnostics.unexpectedErrorNotifier.addListener(
      _unexpectedErrorChanged,
    );
  }

  @override
  void dispose() {
    LocalDiagnostics.recoveryNotifier.removeListener(_recoverUi);
    LocalDiagnostics.recoveryRequiredNotifier.removeListener(
      _recoveryRequiredChanged,
    );
    LocalDiagnostics.unexpectedErrorNotifier.removeListener(
      _unexpectedErrorChanged,
    );
    super.dispose();
  }

  void _recoverUi() {
    if (!mounted || LocalDiagnostics.recoveryRequiredNotifier.value != null)
      return;
    setState(() => _rootNavigatorKey = GlobalKey<NavigatorState>());
  }

  void _recoveryRequiredChanged() {
    if (!mounted) return;
    setState(() => _rootNavigatorKey = GlobalKey<NavigatorState>());
  }

  void _unexpectedErrorChanged() {
    if (mounted) setState(() {});
  }

  Widget _unexpectedErrorNotice(BuildContext context, Widget child) {
    if (LocalDiagnostics.unexpectedErrorNotifier.value == 0) return child;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Semantics(
              container: true,
              liveRegion: true,
              label: 'Money Calendar recorded an unexpected local error.',
              child: Material(
                elevation: 6,
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: scheme.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'An unexpected local error was recorded. '
                          'Your current screen has been kept.',
                          style: TextStyle(color: scheme.onErrorContainer),
                        ),
                      ),
                      TextButton(
                        onPressed: LocalDiagnostics.clearUnexpectedError,
                        child: const Text('Dismiss'),
                      ),
                      FilledButton.tonal(
                        onPressed: () {
                          LocalDiagnostics.clearUnexpectedError();
                          LocalDiagnostics.requestUiRecovery();
                        },
                        child: const Text('Return to Calendar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void refreshPreferences() => setState(() {});

  void _finishOnboarding() {
    setState(() {
      _onboardingComplete = true;
      _completedOnboardingThisSession = true;
      _rootNavigatorKey = GlobalKey<NavigatorState>();
    });
  }

  @override
  Widget build(BuildContext context) {
    // One SQLite read per root rebuild; both themes and the builder reuse this
    // immutable snapshot. Read again on the next rebuild rather than retaining
    // a database cache that could survive a rolled-back preference transaction.
    final preferences = widget.store.readAppPreferences();
    _currencySymbol = preferences.currencySymbol;
    _displayDateFormat = preferences.dateFormat;
    final mode = preferences.themeMode == 'light'
        ? ThemeMode.light
        : preferences.themeMode == 'system'
        ? ThemeMode.system
        : ThemeMode.dark;
    final layout = moneyLayout(preferences.layoutStyle);
    Color accentIn(Brightness brightness) => preferences.accentColor == 'teal'
        ? layout.forBrightness(brightness).primary
        : _accentFor(preferences.accentColor);
    final compact = preferences.layoutDensity == 'compact';
    return MaterialApp(
      navigatorKey: _rootNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Money Calendar',
      theme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.light,
        accent: accentIn(Brightness.light),
        compact: compact,
        highContrast: preferences.highContrast,
        brightnessLevel: preferences.brightnessLevel,
        reduceAnimation: preferences.reduceAnimation,
      ),
      darkTheme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.dark,
        accent: accentIn(Brightness.dark),
        compact: compact,
        highContrast: preferences.highContrast,
        brightnessLevel: preferences.brightnessLevel,
        reduceAnimation: preferences.reduceAnimation,
      ),
      themeMode: mode,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final recoveryRequired =
            LocalDiagnostics.recoveryRequiredNotifier.value;
        return MediaQuery(
          data: media.copyWith(
            textScaler: moneyTextScaler(media.textScaler, preferences.textSize),
            disableAnimations: effectiveDisableAnimations(
              systemDisableAnimations: media.disableAnimations,
              appReduceAnimation: preferences.reduceAnimation,
            ),
          ),
          child: recoveryRequired != null
              ? RecoveryRequiredPanel(state: recoveryRequired)
              : _unexpectedErrorNotice(
                  context,
                  // Guard the root navigator, including dialogs and modal routes.
                  !_onboardingComplete
                      ? child ?? const SizedBox.shrink()
                      : _PinGate(
                          store: widget.store,
                          initiallyUnlocked:
                              widget.initiallyUnlocked ||
                              _completedOnboardingThisSession,
                          child: child ?? const SizedBox.shrink(),
                        ),
                ),
        );
      },
      home: !_onboardingComplete
          ? FirstRunOnboarding(
              store: widget.store,
              onFinished: _finishOnboarding,
            )
          : MoneyCalendarHome(
              store: widget.store,
              onAppSettingsChanged: refreshPreferences,
            ),
    );
  }
}

Color _accentFor(String value) {
  switch (value) {
    case 'blue':
      return const Color(0xFF2AA8FF);
    case 'purple':
      return const Color(0xFF8B6CFF);
    case 'orange':
      return const Color(0xFFFFA24A);
    case 'coral':
      return const Color(0xFFFF6B73);
    case 'pink':
      return const Color(0xFFF56BC0);
    default:
      return const Color(0xFF20E6A1);
  }
}

class _PinGate extends StatefulWidget {
  final LocalDatabase store;
  final Widget child;
  final bool initiallyUnlocked;

  const _PinGate({
    required this.store,
    required this.child,
    this.initiallyUnlocked = false,
  });

  @override
  State<_PinGate> createState() => _PinGateState();
}

class _PinGateState extends State<_PinGate> {
  late final AppLockController _lock;
  late final SensitiveActionContinuationGuard _sensitiveActionGuard;
  final pin = TextEditingController();

  DateTime? retryAfter;
  String? secureHash;
  String? secureSalt;
  String? secureAlgorithm;
  bool authReady = false;
  bool biometric = false;
  bool _lastUnlocked = false;
  bool _contentStarted = false;
  String? authLoadError;

  @override
  void initState() {
    super.initState();
    _lock = AppLockController(
      pinEnabled: widget.store.pinEnabled,
      lockTimeoutSeconds: widget.store.lockTimeoutSeconds,
      screenPrivacyEnabled: widget.store.screenPrivacyEnabled,
      initiallyUnlocked: widget.initiallyUnlocked,
    );
    _lastUnlocked = _lock.unlocked;
    _contentStarted = _lock.unlocked;
    _sensitiveActionGuard = SensitiveActionContinuationGuard(_lock);
    _lock.addListener(_onLockChanged);
    _lock.start();
    _loadAuth();
  }

  @override
  void didUpdateWidget(covariant _PinGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    _lock.updateConfiguration(
      pinEnabled: widget.store.pinEnabled,
      lockTimeoutSeconds: widget.store.lockTimeoutSeconds,
      screenPrivacyEnabled: widget.store.screenPrivacyEnabled,
    );
  }

  void _onLockChanged() {
    if (_lastUnlocked && !_lock.unlocked) pin.clear();
    if (_lock.unlocked) _contentStarted = true;
    _lastUnlocked = _lock.unlocked;
    if (mounted) setState(() {});
  }

  Future<void> _loadAuth() async {
    Object? loadError;
    try {
      secureHash = null;
      secureSalt = null;
      secureAlgorithm = null;
      biometric = false;
      retryAfter = null;
      if (widget.store.pinEnabled) {
        final verifier = await SecureAuth.readVerifier();
        secureHash = verifier?['hash'];
        secureSalt = verifier?['salt'];
        secureAlgorithm =
            verifier?['algorithm'] ?? PinSecurity.currentAlgorithm;
        retryAfter = await SecureAuth.pinRetryAfter();
        final biometricEnabled = await SecureAuth.biometricEnabled();
        biometric = biometricEnabled && await SecureAuth.biometricAvailable();
      }
    } catch (e, stack) {
      loadError = e;
      await LocalDiagnostics.record(e, stack);
    } finally {
      if (mounted) {
        setState(() {
          authLoadError = loadError == null
              ? null
              : 'Secure storage is temporarily unavailable. '
                    'Your financial database has not been deleted or reset.';
          authReady = true;
        });
      }
    }
  }

  void _retryAuthLoad() {
    setState(() {
      authReady = false;
      authLoadError = null;
    });
    _loadAuth();
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    _sensitiveActionGuard.dispose();
    _lock.dispose();
    pin.dispose();
    super.dispose();
  }

  Future<void> check() async {
    try {
      retryAfter = await SecureAuth.pinRetryAfter();
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (mounted) {
        setState(() {
          authLoadError =
              'Secure storage is temporarily unavailable. '
              'Try again before changing or recovering app-lock state.';
        });
      }
      return;
    }
    if (retryAfter != null && DateTime.now().isBefore(retryAfter!)) {
      final seconds = retryAfter!.difference(DateTime.now()).inSeconds + 1;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Try again in $seconds seconds.')),
        );
      }
      return;
    }

    final salt = secureSalt;
    final hash = secureHash;
    if (salt == null || hash == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The local app-lock verifier is missing. Retry secure storage '
              'first; if it cannot be recovered, use a Recovery Backup. '
              'Your encrypted database has not been deleted.',
            ),
          ),
        );
      }
      return;
    }

    final algorithm = secureAlgorithm ?? PinSecurity.currentAlgorithm;
    final ok = await SecureAuth.verifyPinAndUpgrade(
      pin: pin.text.trim(),
      salt: salt,
      hash: hash,
      algorithm: algorithm,
    );
    if (ok) {
      if (algorithm == PinSecurity.legacyAlgorithm) {
        final upgraded = await SecureAuth.readVerifier();
        secureHash = upgraded?['hash'];
        secureSalt = upgraded?['salt'];
        secureAlgorithm =
            upgraded?['algorithm'] ?? PinSecurity.currentAlgorithm;
      }
      await SecureAuth.clearPinFailures();
      retryAfter = null;
      _lock.unlock();
      return;
    }

    retryAfter = await SecureAuth.recordFailedPinAttempt();
    if (!mounted) return;
    final message = retryAfter == null
        ? 'Incorrect PIN'
        : 'Incorrect PIN. Try again in '
              '${retryAfter!.difference(DateTime.now()).inSeconds + 1} seconds.';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _useBiometric() async {
    try {
      if (await SecureAuth.authenticateBiometric()) {
        if (!mounted) return;
        await SecureAuth.clearPinFailures();
        if (!mounted) return;
        _lock.unlock();
      }
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (mounted) {
        setState(() {
          authLoadError =
              'Biometric security is temporarily unavailable. '
              'Retry or use your PIN.';
        });
      }
    }
  }

  Widget _privacyOverlay() => const Material(
    key: Key('app-lock-overlay'),
    color: Colors.black,
    child: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 48, color: Colors.white),
            SizedBox(height: 8),
            Text('Money Calendar', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
    ),
  );

  Widget _loadingOverlay() => const Material(
    key: Key('app-lock-overlay'),
    child: Center(child: CircularProgressIndicator()),
  );

  Widget _authErrorOverlay() => Material(
    key: const Key('app-lock-overlay'),
    child: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.security_rounded, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    'Security storage unavailable',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    authLoadError ??
                        'Money Calendar could not read secure app-lock storage.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _retryAuthLoad,
                      child: const Text('Try again'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _hostLockOverlay(Widget child) {
    return Overlay(
      initialEntries: <OverlayEntry>[OverlayEntry(builder: (_) => child)],
    );
  }

  Widget _lockedOverlay({bool controlsEnabled = true}) => Material(
    key: const Key('app-lock-overlay'),
    child: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock, size: 48),
                  Text(
                    'Money Calendar',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pin,
                    enabled: controlsEnabled,
                    autofocus: controlsEnabled,
                    obscureText: true,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'PIN'),
                    onSubmitted: controlsEnabled ? (_) => check() : null,
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: controlsEnabled ? check : null,
                      child: const Text('Unlock'),
                    ),
                  ),
                  if (!controlsEnabled) ...[
                    const SizedBox(height: 8),
                    const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Preparing secure unlock…',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ],
                  if (biometric)
                    TextButton.icon(
                      onPressed: _useBiometric,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use biometrics'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final overlayActive =
        _lock.privacyHidden ||
        !authReady ||
        authLoadError != null ||
        !_lock.unlocked;

    Widget? overlay;
    if (_lock.privacyHidden) {
      overlay = _privacyOverlay();
    } else if (authLoadError != null) {
      overlay = _authErrorOverlay();
    } else if (!_lock.unlocked) {
      overlay = _lockedOverlay(controlsEnabled: authReady);
    } else if (!authReady) {
      overlay = _loadingOverlay();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_contentStarted)
          _SensitiveActionGuardScope(
            guard: _sensitiveActionGuard,
            child: IgnorePointer(
              ignoring: overlayActive,
              child: ExcludeSemantics(
                excluding: overlayActive,
                child: ExcludeFocus(
                  excluding: overlayActive,
                  child: widget.child,
                ),
              ),
            ),
          )
        else
          const SizedBox.expand(),
        if (overlay != null) _hostLockOverlay(overlay),
      ],
    );
  }
}
