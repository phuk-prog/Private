part of '../main.dart';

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
  int _recoveryEpoch = 0;

  @override
  void initState() {
    super.initState();
    _onboardingComplete = widget.store.onboardingComplete;
    LocalDiagnostics.recoveryNotifier.addListener(_recoverUi);
  }

  @override
  void dispose() {
    LocalDiagnostics.recoveryNotifier.removeListener(_recoverUi);
    super.dispose();
  }

  void _recoverUi() {
    if (!mounted) return;
    setState(() => _recoveryEpoch++);
  }

  void refreshPreferences() => setState(() {});

  void _finishOnboarding() {
    setState(() {
      _onboardingComplete = true;
      _completedOnboardingThisSession = true;
      _recoveryEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    _currencySymbol = widget.store.currencySymbol;
    _displayDateFormat = widget.store.dateFormat;
    final mode = widget.store.themeMode == 'light'
        ? ThemeMode.light
        : widget.store.themeMode == 'system'
            ? ThemeMode.system
            : ThemeMode.dark;
    final layout = moneyLayout(widget.store.layoutStyle);
    final accent = widget.store.accentColor == 'teal'
        ? layout.primary
        : _accentFor(widget.store.accentColor);
    final compact = widget.store.layoutDensity == 'compact';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Money Calendar',
      theme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.light,
        accent: accent,
        compact: compact,
        highContrast: widget.store.highContrast,
        brightnessLevel: widget.store.brightnessLevel,
      ),
      darkTheme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.dark,
        accent: accent,
        compact: compact,
        highContrast: widget.store.highContrast,
        brightnessLevel: widget.store.brightnessLevel,
      ),
      themeMode: mode,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: moneyTextScaler(
              media.textScaler,
              widget.store.textSize,
            ),
            disableAnimations: effectiveDisableAnimations(
              systemDisableAnimations:media.disableAnimations,
              appReduceAnimation:widget.store.reduceAnimation,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: !_onboardingComplete
          ? FirstRunOnboarding(
              store: widget.store,
              onFinished: _finishOnboarding,
            )
          : _PinGate(
              key: ValueKey(_recoveryEpoch),
              store: widget.store,
              onAppSettingsChanged: refreshPreferences,
              initiallyUnlocked: widget.initiallyUnlocked ||
                  _completedOnboardingThisSession,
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
  final VoidCallback onAppSettingsChanged;
  final bool initiallyUnlocked;

  const _PinGate({
    super.key,
    required this.store,
    required this.onAppSettingsChanged,
    this.initiallyUnlocked = false,
  });

  @override
  State<_PinGate> createState() => _PinGateState();
}

class _PinGateState extends State<_PinGate> {
  late final AppLockController _lock;
  final pin = TextEditingController();

  DateTime? retryAfter;
  String? secureHash;
  String? secureSalt;
  String? secureAlgorithm;
  bool authReady = false;
  bool biometric = false;
  String? authLoadError;
  bool _lastUnlocked = false;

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
    _lastUnlocked = _lock.unlocked;
    if (mounted) setState(() {});
  }

  Future<void> _loadAuth() async {
    try {
      authLoadError=null;
      if (widget.store.pinEnabled) {
        final verifier = await SecureAuth.readVerifier();
        secureHash = verifier?['hash'];
        secureSalt = verifier?['salt'];
        secureAlgorithm =
            verifier?['algorithm'] ?? PinSecurity.currentAlgorithm;
        retryAfter = await SecureAuth.pinRetryAfter();
        final biometricEnabled = await SecureAuth.biometricEnabled();
        biometric =
            biometricEnabled && await SecureAuth.biometricAvailable();
      } else {
        secureHash=null;
        secureSalt=null;
        secureAlgorithm=null;
        retryAfter=null;
        biometric=false;
      }
    } catch (_) {
      authLoadError=
          'Money Calendar could not read the secure app-lock storage. '
          'Your database has not been changed.';
    } finally {
      if (mounted) setState(() => authReady = true);
    }
  }

  Future<void> _retryAuthLoad() async {
    if(mounted){
      setState((){
        authReady=false;
        authLoadError=null;
      });
    }
    await _loadAuth();
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    _lock.dispose();
    pin.dispose();
    super.dispose();
  }

  Future<void> check() async {
    retryAfter = await SecureAuth.pinRetryAfter();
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
              'The local app-lock verifier is unavailable. '
              'Use a Recovery Backup or reinstall Money Calendar.',
            ),
          ),
        );
      }
      return;
    }

    final ok = await PinSecurity.verify(
      pin.text.trim(),
      salt,
      hash,
      algorithm: secureAlgorithm ?? PinSecurity.currentAlgorithm,
    );
    if (ok) {
      if((secureAlgorithm ?? PinSecurity.currentAlgorithm)==
          PinSecurity.legacyAlgorithm){
        final upgradedSalt=PinSecurity.newSalt();
        final upgradedHash=await PinSecurity.hashPin(
          pin.text.trim(),
          upgradedSalt,
        );
        await SecureAuth.saveVerifier(
          upgradedHash,
          upgradedSalt,
          PinSecurity.currentAlgorithm,
        );
        secureHash=upgradedHash;
        secureSalt=upgradedSalt;
        secureAlgorithm=PinSecurity.currentAlgorithm;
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
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _useBiometric() async {
    if (await SecureAuth.authenticateBiometric()) {
      await SecureAuth.clearPinFailures();
      _lock.unlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_lock.privacyHidden) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48),
              SizedBox(height: 8),
              Text('Money Calendar'),
            ],
          ),
        ),
      );
    }

    if (!authReady) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if(authLoadError!=null){
      return Scaffold(
        body:SafeArea(
          child:Center(
            child:ConstrainedBox(
              constraints:const BoxConstraints(maxWidth:420),
              child:Card(
                margin:const EdgeInsets.all(24),
                child:Padding(
                  padding:const EdgeInsets.all(24),
                  child:Column(
                    mainAxisSize:MainAxisSize.min,
                    children:[
                      const Icon(Icons.security_rounded,size:48),
                      const SizedBox(height:12),
                      const Text(
                        'App-lock storage unavailable',
                        style:TextStyle(
                          fontSize:20,
                          fontWeight:FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height:8),
                      Text(
                        authLoadError!,
                        textAlign:TextAlign.center,
                      ),
                      const SizedBox(height:16),
                      FilledButton.icon(
                        onPressed:_retryAuthLoad,
                        icon:const Icon(Icons.refresh_rounded),
                        label:const Text('Retry secure storage'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_lock.unlocked) {
      return MoneyCalendarHome(
        store: widget.store,
        onAppSettingsChanged: widget.onAppSettingsChanged,
      );
    }

    return Scaffold(
      body: SafeArea(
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
                      autofocus: true,
                      obscureText: true,
                      maxLength: 6,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'PIN'),
                      onSubmitted: (_) => check(),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: check,
                        child: const Text('Unlock'),
                      ),
                    ),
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
  }
}
