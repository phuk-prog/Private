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
  String? _recoverableErrorNotice;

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
    setState(() {
      _recoveryEpoch++;
      _recoverableErrorNotice=LocalDiagnostics.recoveryContext;
    });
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
    final preferences=widget.store.appPreferences;
    _currencySymbol=preferences.currencySymbol;
    _displayDateFormat=preferences.dateFormat;
    final mode=preferences.themeMode=='light'
        ?ThemeMode.light
        :preferences.themeMode=='system'
            ?ThemeMode.system
            :ThemeMode.dark;
    final layout=moneyLayout(preferences.layoutStyle);
    final accent=preferences.accentColor=='teal'
        ?layout.primary
        :_accentFor(preferences.accentColor);
    final compact=preferences.layoutDensity=='compact';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Money Calendar',
      theme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.light,
        accent: accent,
        compact: compact,
        highContrast: preferences.highContrast,
        brightnessLevel: preferences.brightnessLevel,
      ),
      darkTheme: moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.dark,
        accent: accent,
        compact: compact,
        highContrast: preferences.highContrast,
        brightnessLevel: preferences.brightnessLevel,
      ),
      themeMode: mode,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final content=MediaQuery(
          data: media.copyWith(
            textScaler: moneyTextScaler(
              media.textScaler,
              preferences.textSize,
            ),
            disableAnimations: effectiveDisableAnimations(
              systemDisableAnimations:media.disableAnimations,
              appReduceAnimation:preferences.reduceAnimation,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
        final notice=_recoverableErrorNotice;
        if(notice==null)return content;
        return Stack(
          children:[
            content,
            SafeArea(
              child:Align(
                alignment:Alignment.topCenter,
                child:Material(
                  elevation:8,
                  color:Theme.of(context).colorScheme.errorContainer,
                  child:ConstrainedBox(
                    constraints:const BoxConstraints(maxWidth:640),
                    child:Padding(
                      padding:const EdgeInsets.fromLTRB(16,10,8,10),
                      child:Row(
                        children:[
                          const Icon(Icons.warning_amber_rounded),
                          const SizedBox(width:10),
                          Expanded(
                            child:Text(
                              '$notice Your finance data stayed local. '
                              'This screen was reloaded into a recoverable state.',
                            ),
                          ),
                          IconButton(
                            tooltip:'Dismiss recovery notice',
                            onPressed:(){
                              if(!mounted)return;
                              setState(()=>_recoverableErrorNotice=null);
                            },
                            icon:const Icon(Icons.close),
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
  final _contentNavigatorKey=GlobalKey<NavigatorState>();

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
      secureHash=null;
      secureSalt=null;
      secureAlgorithm=null;
      biometric=false;
      retryAfter=null;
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
      }
    } catch (e, stack) {
      loadError=e;
      await LocalDiagnostics.record(e,stack);
    } finally {
      if (mounted) {
        setState(() {
          authLoadError=loadError==null
              ?null
              :'Secure storage is temporarily unavailable. '
               'Your financial database has not been deleted or reset.';
          authReady = true;
        });
      }
    }
  }

  void _retryAuthLoad() {
    setState(() {
      authReady=false;
      authLoadError=null;
    });
    _loadAuth();
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    _lock.dispose();
    pin.dispose();
    super.dispose();
  }

  Future<void> check() async {
    try {
      retryAfter = await SecureAuth.pinRetryAfter();
    } catch (e,stack) {
      await LocalDiagnostics.record(e,stack);
      if(mounted){
        setState(() {
          authLoadError=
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

    final ok = await SecureAuth.verifyCurrentPin(pin.text.trim());
    if (ok) {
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
    try {
      if (await SecureAuth.authenticateBiometric()) {
        await SecureAuth.clearPinFailures();
        _lock.unlock();
      }
    } catch (e,stack) {
      await LocalDiagnostics.record(e,stack);
      if(mounted){
        setState(() {
          authLoadError=
              'Biometric security is temporarily unavailable. '
              'Retry or use your PIN.';
        });
      }
    }
  }

  Widget _contentNavigator() => Navigator(
    key:_contentNavigatorKey,
    onGenerateRoute:(_)=>MaterialPageRoute<void>(
      settings:const RouteSettings(name:'/home'),
      builder:(_)=>MoneyCalendarHome(
        store: widget.store,
        onAppSettingsChanged: widget.onAppSettingsChanged,
      ),
    ),
  );

  Widget _privacyOverlay() => const Material(
    key:Key('app-lock-overlay'),
    color:Colors.black,
    child:SafeArea(
      child:Center(
        child:Column(
          mainAxisSize:MainAxisSize.min,
          children:[
            Icon(Icons.lock_outline,size:48,color:Colors.white),
            SizedBox(height:8),
            Text(
              'Money Calendar',
              style:TextStyle(color:Colors.white),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _loadingOverlay() => const Material(
    key:Key('app-lock-overlay'),
    child:Center(child:CircularProgressIndicator()),
  );

  Widget _authErrorOverlay() => Material(
    key:const Key('app-lock-overlay'),
    child:SafeArea(
      child:Center(
        child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:380),
          child:Card(
            margin:const EdgeInsets.all(24),
            child:Padding(
              padding:const EdgeInsets.all(24),
              child:Column(
                mainAxisSize:MainAxisSize.min,
                children:[
                  const Icon(Icons.security_rounded,size:48),
                  const SizedBox(height:12),
                  Text(
                    'Security storage unavailable',
                    style:Theme.of(context).textTheme.titleLarge,
                    textAlign:TextAlign.center,
                  ),
                  const SizedBox(height:8),
                  Text(
                    authLoadError ??
                        'Money Calendar could not read secure app-lock storage.',
                    textAlign:TextAlign.center,
                  ),
                  const SizedBox(height:16),
                  SizedBox(
                    width:double.infinity,
                    child:FilledButton(
                      onPressed:_retryAuthLoad,
                      child:const Text('Try again'),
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

  Widget _lockedOverlay() => Material(
    key:const Key('app-lock-overlay'),
    child:SafeArea(
      child:Center(
        child:ConstrainedBox(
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

  @override
  Widget build(BuildContext context) {
    final overlayActive=
        _lock.privacyHidden ||
        !authReady ||
        authLoadError!=null ||
        !_lock.unlocked;

    Widget? overlay;
    if(_lock.privacyHidden){
      overlay=_privacyOverlay();
    }else if(!authReady){
      overlay=_loadingOverlay();
    }else if(authLoadError!=null){
      overlay=_authErrorOverlay();
    }else if(!_lock.unlocked){
      overlay=_lockedOverlay();
    }

    return Stack(
      fit:StackFit.expand,
      children:[
        if(_contentStarted)
          IgnorePointer(
            ignoring:overlayActive,
            child:ExcludeSemantics(
              excluding:overlayActive,
              child:_contentNavigator(),
            ),
          )
        else
          const SizedBox.expand(),
        if(overlay!=null)overlay,
      ],
    );
  }
}
