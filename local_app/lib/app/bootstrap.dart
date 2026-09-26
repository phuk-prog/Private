part of '../main.dart';

class MoneyCalendarBootstrap extends StatefulWidget {
  const MoneyCalendarBootstrap({super.key});

  @override
  State<MoneyCalendarBootstrap> createState() => _MoneyCalendarBootstrapState();
}

class _MoneyCalendarBootstrapState extends State<MoneyCalendarBootstrap> {
  LocalDatabase? store;
  String? error;
  bool loading = true;
  bool needsPreDatabaseUnlock = false;
  bool _databaseOpenedInitiallyUnlocked = false;
  String? secureHash;
  String? secureSalt;
  String? secureAlgorithm;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final verifier = await SecureAuth.readVerifier();
      if (verifier == null) {
        await _openDatabase(initiallyUnlocked: false);
        return;
      }
      if (!mounted) return;
      setState(() {
        secureHash = verifier['hash'];
        secureSalt = verifier['salt'];
        secureAlgorithm =
            verifier['algorithm'] ?? PinSecurity.currentAlgorithm;
        needsPreDatabaseUnlock = true;
        loading = false;
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        error = 'Money Calendar could not prepare its secure local storage.';
        loading = false;
      });
    }
  }

  Future<void> _openDatabase({required bool initiallyUnlocked}) async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
        needsPreDatabaseUnlock = false;
      });
    }
    try {
      final databaseExists=await LocalDatabase.defaultDatabaseExists();
      final key=await SecureAuth.databaseHexKey(
        databaseExists:databaseExists,
      );
      final db = await LocalDatabase.open(encryptionHexKey: key);
      final verifierResolution =
          await SecureAuth.ensureVerifierForDatabase(db);

      if (!initiallyUnlocked && verifierResolution.verifier != null) {
        final verifier = verifierResolution.verifier!;
        db.close();
        if (!mounted) return;
        setState(() {
          secureHash = verifier['hash'];
          secureSalt = verifier['salt'];
          secureAlgorithm =
              verifier['algorithm'] ?? PinSecurity.currentAlgorithm;
          needsPreDatabaseUnlock = true;
          _databaseOpenedInitiallyUnlocked = false;
          loading = false;
        });
        return;
      }

      await ScreenPrivacy.setSecure(db.screenPrivacyEnabled);
      if (!mounted) {
        db.close();
        return;
      }
      setState(() {
        store = db;
        _databaseOpenedInitiallyUnlocked = initiallyUnlocked;
        loading = false;
      });
    } on DatabaseKeyUnavailableException catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        error =
            'Your encrypted Money Calendar database is still preserved, but '
            'its secure installation key is unavailable. Money Calendar did '
            'not create a replacement key. Try again if secure storage may '
            'recover; otherwise restore from a Recovery Backup rather than '
            'deleting the existing database.';
        loading = false;
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        error =
            'The encrypted Money Calendar database could not be opened safely.';
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    store?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (needsPreDatabaseUnlock &&
        secureHash != null &&
        secureSalt != null &&
        secureAlgorithm != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          colorSchemeSeed: const Color(0xFF20E6A1),
        ),
        home: _PreDatabasePinGate(
          hash: secureHash!,
          salt: secureSalt!,
          algorithm: secureAlgorithm!,
          onUnlocked: () => _openDatabase(initiallyUnlocked: true),
        ),
      );
    }

    if (loading) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    if (error != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, size: 56),
                      const SizedBox(height: 14),
                      const Text(
                        'Secure local storage could not be opened',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _prepare,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Try again'),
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

    return MoneyCalendarApp(
      store: store!,
      initiallyUnlocked: _databaseOpenedInitiallyUnlocked,
    );
  }
}

class _PreDatabasePinGate extends StatefulWidget {
  final String hash;
  final String salt;
  final String algorithm;
  final Future<void> Function() onUnlocked;

  const _PreDatabasePinGate({
    required this.hash,
    required this.salt,
    required this.algorithm,
    required this.onUnlocked,
  });

  @override
  State<_PreDatabasePinGate> createState() => _PreDatabasePinGateState();
}

class _PreDatabasePinGateState extends State<_PreDatabasePinGate> {
  final pin = TextEditingController();
  bool checking = false;
  bool biometric = false;
  DateTime? retryAfter;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final enabled = await SecureAuth.biometricEnabled();
    final available = enabled && await SecureAuth.biometricAvailable();
    retryAfter = await SecureAuth.pinRetryAfter();
    if (mounted) {
      setState(() {
        biometric = available;
      });
    }
  }

  @override
  void dispose() {
    pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (checking) return;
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
    setState(() => checking = true);
    try {
      final ok = await PinSecurity.verify(
        pin.text.trim(),
        widget.salt,
        widget.hash,
        algorithm: widget.algorithm,
      );
      if (!ok) {
        retryAfter = await SecureAuth.recordFailedPinAttempt();
        if (!mounted) return;
        final message = retryAfter == null
            ? 'Incorrect PIN'
            : 'Incorrect PIN. Try again in '
                '${retryAfter!.difference(DateTime.now()).inSeconds + 1} seconds.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      await SecureAuth.clearPinFailures();
      await widget.onUnlocked();
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> _biometricUnlock() async {
    if (checking) return;
    setState(() => checking = true);
    try {
      if (await SecureAuth.authenticateBiometric()) {
        await SecureAuth.clearPinFailures();
        await widget.onUnlocked();
      }
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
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
                    const Icon(Icons.lock, size: 52),
                    const SizedBox(height: 8),
                    Text(
                      'Money Calendar',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: pin,
                      autofocus: true,
                      obscureText: true,
                      maxLength: 6,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'PIN'),
                      onSubmitted: (_) => _unlock(),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: checking ? null : _unlock,
                        child: Text(checking ? 'Checking…' : 'Unlock'),
                      ),
                    ),
                    if (biometric)
                      TextButton.icon(
                        onPressed: checking ? null : _biometricUnlock,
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
