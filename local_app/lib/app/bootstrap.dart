part of '../main.dart';

class MoneyCalendarBootstrap extends StatefulWidget {
  final Directory? recoveryMarkerDirectory;

  const MoneyCalendarBootstrap({super.key, this.recoveryMarkerDirectory});

  @override
  State<MoneyCalendarBootstrap> createState() => _MoneyCalendarBootstrapState();
}

class _MoneyCalendarBootstrapState extends State<MoneyCalendarBootstrap> {
  LocalDatabase? store;
  String? error;
  bool loading = true;
  bool needsPreDatabaseUnlock = false;
  bool _databaseOpenedInitiallyUnlocked = false;
  bool recoveryBusy = false;
  String? recoveryMessage;
  String? secureHash;
  String? secureSalt;
  String? secureAlgorithm;
  bool recoveryMode = false;
  String failurePhase = 'startup';
  String? failureType;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare({bool ignoreCrashLoop = false}) async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
        recoveryMode = false;
        failurePhase = 'secure_storage';
        failureType = null;
      });
    }
    try {
      await LocalDiagnostics.recordStartupPhase(
        'secure_storage',
        directory: widget.recoveryMarkerDirectory,
      );
      final startupFailures = await LocalDiagnostics.startupFailureCount(
        directory: widget.recoveryMarkerDirectory,
      );
      if (!ignoreCrashLoop && startupFailures >= 3) {
        if (!mounted) return;
        setState(() {
          failurePhase = 'secure_storage';
          failureType = 'RepeatedStartupFailure';
          error =
              'BudgetMate detected repeated startup failures before the '
              'first usable frame. Normal startup is paused so the encrypted '
              'database is not repeatedly retried without recovery options.';
          recoveryMode = true;
          loading = false;
        });
        return;
      }
      final recoveryRequired = await LocalDiagnostics.readRecoveryRequired(
        directory: widget.recoveryMarkerDirectory,
      );
      if (recoveryRequired != null) {
        await LocalDiagnostics.recordStartupPhase(
          'recovery_required',
          directory: widget.recoveryMarkerDirectory,
        );
        if (!mounted) return;
        setState(() {
          failurePhase = 'recovery_required';
          failureType = recoveryRequired.failureType ?? 'RecoveryRequiredState';
          error = recoveryRequired.message;
          recoveryMode = true;
          loading = false;
        });
        return;
      }

      final verifier = await SecureAuth.readVerifier();
      if (verifier == null) {
        await _openDatabase(initiallyUnlocked: false);
        return;
      }
      if (!mounted) return;
      setState(() {
        secureHash = verifier['hash'];
        secureSalt = verifier['salt'];
        secureAlgorithm = verifier['algorithm'] ?? PinSecurity.currentAlgorithm;
        needsPreDatabaseUnlock = true;
        loading = false;
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        failurePhase = 'secure_storage';
        failureType = e.runtimeType.toString();
        error = 'BudgetMate could not prepare its secure local storage.';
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
    var phase = 'database_key';
    try {
      await LocalDiagnostics.recordStartupPhase(
        'database_key',
        directory: widget.recoveryMarkerDirectory,
      );
      final databaseExists = await LocalDatabase.defaultDatabaseExists();
      final key = await SecureAuth.databaseHexKey(
        databaseExists: databaseExists,
      );
      final actorId = await SecureAuth.syncActorId();
      phase = 'database_open';
      await LocalDiagnostics.recordStartupPhase(
        phase,
        directory: widget.recoveryMarkerDirectory,
      );
      final db = await LocalDatabase.open(
        encryptionHexKey: key,
        syncActorId: actorId,
      );
      phase = 'security_verifier';
      await LocalDiagnostics.recordStartupPhase(
        phase,
        directory: widget.recoveryMarkerDirectory,
      );
      final verifierResolution = await SecureAuth.ensureVerifierForDatabase(db);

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
      phase = 'recovery_finalize';
      await LocalDiagnostics.recordStartupPhase(
        phase,
        directory: widget.recoveryMarkerDirectory,
      );
      await LocalDiagnostics.clearRecoveryRequired(
        directory: widget.recoveryMarkerDirectory,
      );
      if (!mounted) {
        db.close();
        return;
      }
      setState(() {
        store = db;
        _databaseOpenedInitiallyUnlocked = initiallyUnlocked;
        loading = false;
      });
      await LocalDiagnostics.recordStartupPhase(
        'ready',
        directory: widget.recoveryMarkerDirectory,
      );
    } on NewerDatabaseException catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        failurePhase = phase;
        failureType = e.runtimeType.toString();
        error =
            'Your data is safe, but it was saved by a newer version of '
            'BudgetMate than this one. Install the latest version over this '
            'one to open it. Do not uninstall the app or restore a backup.';
        loading = false;
      });
    } on DatabaseKeyUnavailableException catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        failurePhase = 'database_key';
        failureType = e.runtimeType.toString();
        error =
            'Your encrypted BudgetMate database is still preserved, but '
            'its secure installation key is unavailable. BudgetMate did '
            'not create a replacement key. Try again if secure storage may '
            'recover; otherwise restore from a Recovery Backup rather than '
            'deleting the existing database.';
        loading = false;
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        failurePhase = phase;
        failureType = e.runtimeType.toString();
        error = 'The encrypted BudgetMate database could not be opened safely.';
        loading = false;
      });
    }
  }

  Future<String?> _requestRecoveryPassphrase(BuildContext dialogContext) async {
    final controller = TextEditingController();
    String? validation;
    final result = await showDialog<String>(
      context: dialogContext,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Recovery Backup passphrase'),
          content: TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'Passphrase',
              errorText: validation,
            ),
            onSubmitted: (_) {
              final value = controller.text;
              if (value.length < 8) {
                setDialogState(() {
                  validation = 'Passphrase must be at least 8 characters.';
                });
                return;
              }
              Navigator.pop(context, value);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = controller.text;
                if (value.length < 8) {
                  setDialogState(() {
                    validation = 'Passphrase must be at least 8 characters.';
                  });
                  return;
                }
                Navigator.pop(context, value);
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _restoreRecoveryBackup(BuildContext errorContext) async {
    if (recoveryBusy) return;
    final path = await BackupService.chooseRestoreFile();
    if (path == null) return;
    if (!errorContext.mounted) return;

    final passphrase = await _requestRecoveryPassphrase(errorContext);
    if (passphrase == null) return;
    if (!mounted) return;

    setState(() {
      recoveryBusy = true;
      recoveryMessage = 'Verifying Recovery Backup…';
    });

    String? previousKey;
    var changedKey = false;
    try {
      final livePath = await LocalDatabase.defaultPath();
      previousKey = await SecureAuth.storedDatabaseHexKeyForRecovery();
      final previousValid =
          previousKey != null &&
          RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(previousKey);
      final recoveryKey = previousValid
          ? previousKey
          : SecureAuth.generateDatabaseHexKeyForRecovery();

      final staged = await LocalDatabase.stagePortableRecovery(
        livePath: livePath,
        backupPath: path,
        passphrase: passphrase,
        encryptionHexKey: recoveryKey,
      );
      if (!mounted) return;
      setState(() {
        recoveryMessage = 'Preserving the failed database and restoring…';
      });

      if (!previousValid) {
        await SecureAuth.persistDatabaseHexKeyForRecovery(recoveryKey);
        changedKey = true;
      }

      try {
        await LocalDatabase.commitStagedRecovery(staged);
      } catch (_) {
        if (changedKey) {
          try {
            await SecureAuth.persistDatabaseHexKeyForRecovery(previousKey);
          } catch (restoreKeyError, restoreKeyStack) {
            await LocalDiagnostics.record(restoreKeyError, restoreKeyStack);
          }
        }
        rethrow;
      }

      // Recovery Backups deliberately do not carry app-lock credentials.
      await SecureAuth.clearVerifier();
      if (!mounted) return;
      setState(() {
        recoveryMessage = 'Recovery Backup restored and verified.';
        recoveryBusy = false;
      });
      await _prepare();
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        recoveryBusy = false;
        recoveryMessage = e is FormatException
            ? e.message.toString()
            : 'Recovery could not be completed safely. '
                  'The previous database was preserved.';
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

    if (error != null && recoveryMode) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: PreDatabaseRecoveryPanel(
          phase: failurePhase,
          failureType: failureType,
          failureMessage: error!,
          onCancel: () {
            if (!mounted) return;
            setState(() => recoveryMode = false);
          },
          onRecovered: () => _openDatabase(initiallyUnlocked: true),
        ),
      );
    }

    if (error != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: Builder(
          builder: (errorContext) => Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.health_and_safety_outlined,
                              size: 56,
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Recovery Mode',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(error!, textAlign: TextAlign.center),
                            const SizedBox(height: 10),
                            const Text(
                              'BudgetMate will not delete or replace the '
                              'failed database unless a Recovery Backup is '
                              'successfully decrypted, staged and verified first.',
                              textAlign: TextAlign.center,
                            ),
                            if (recoveryMessage != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                recoveryMessage!,
                                textAlign: TextAlign.center,
                                style: Theme.of(
                                  errorContext,
                                ).textTheme.bodyMedium,
                              ),
                            ],
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: recoveryBusy
                                    ? null
                                    : () => _prepare(ignoreCrashLoop: true),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Try again'),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: recoveryBusy
                                    ? null
                                    : () =>
                                          _restoreRecoveryBackup(errorContext),
                                icon: const Icon(Icons.restore_rounded),
                                label: Text(
                                  recoveryBusy
                                      ? 'Recovery in progress…'
                                      : 'Restore Recovery Backup',
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: recoveryBusy
                                  ? null
                                  : () async {
                                      try {
                                        await LocalDiagnostics.exportPrivacySafeReport();
                                      } catch (e, stack) {
                                        await LocalDiagnostics.record(e, stack);
                                      }
                                    },
                              icon: const Icon(Icons.description_outlined),
                              label: const Text(
                                'Export privacy-safe diagnostics',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
      final ok = await SecureAuth.verifyPinAndUpgrade(
        pin: pin.text.trim(),
        salt: widget.salt,
        hash: widget.hash,
        algorithm: widget.algorithm,
      );
      if (!ok) {
        retryAfter = await SecureAuth.recordFailedPinAttempt();
        if (!mounted) return;
        final message = retryAfter == null
            ? 'Incorrect PIN'
            : 'Incorrect PIN. Try again in '
                  '${retryAfter!.difference(DateTime.now()).inSeconds + 1} seconds.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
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
                      'BudgetMate',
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

class _RecoveryBackupPreview {
  final int recurring;
  final int balances;
  final int debts;
  final int repayments;
  final int bankingAccounts;

  const _RecoveryBackupPreview({
    required this.recurring,
    required this.balances,
    required this.debts,
    required this.repayments,
    required this.bankingAccounts,
  });
}

class PreDatabaseRecoveryPanel extends StatefulWidget {
  final String phase;
  final String? failureType;
  final String failureMessage;
  final VoidCallback onCancel;
  final Future<void> Function() onRecovered;

  const PreDatabaseRecoveryPanel({
    required this.phase,
    required this.failureType,
    required this.failureMessage,
    required this.onCancel,
    required this.onRecovered,
  });

  @override
  State<PreDatabaseRecoveryPanel> createState() =>
      _PreDatabaseRecoveryPanelState();
}

class _PreDatabaseRecoveryPanelState extends State<PreDatabaseRecoveryPanel> {
  final passphrase = TextEditingController();
  String? backupPath;
  String? message;
  bool working = false;
  StagedDatabaseRecovery? _staged;
  _RecoveryBackupPreview? _preview;
  String? _stagedKey;
  String? _previousKey;
  bool _persistStagedKey = false;

  String get _phaseLabel => switch (widget.phase) {
    'secure_storage' => 'Secure storage',
    'database_key' => 'Database encryption key',
    'database_open' => 'Database open / migration',
    'security_verifier' => 'App-lock verifier',
    'recovery_required' => 'Previous unverified rollback',
    'recovery_finalize' => 'Recovery finalisation',
    _ => 'Startup',
  };

  @override
  void dispose() {
    final staged = _staged;
    if (staged != null) {
      LocalDatabase.discardStagedRecovery(staged).catchError((_) {});
    }
    passphrase.dispose();
    super.dispose();
  }

  Future<void> _discardPreview() async {
    final staged = _staged;
    _staged = null;
    _preview = null;
    _stagedKey = null;
    _previousKey = null;
    _persistStagedKey = false;
    if (staged != null) {
      try {
        await LocalDatabase.discardStagedRecovery(staged);
      } catch (e, stack) {
        await LocalDiagnostics.record(e, stack);
      }
    }
  }

  Future<void> _chooseBackup() async {
    if (working) return;
    await _discardPreview();
    try {
      final path = await BackupService.chooseRestoreFile();
      if (path == null || !mounted) return;
      setState(() {
        backupPath = path;
        message = null;
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (mounted) {
        setState(() {
          message = 'The Recovery Backup picker could not be opened.';
        });
      }
    }
  }

  Future<void> _preparePreview() async {
    if (working) return;
    final path = backupPath;
    if (path == null) {
      setState(() => message = 'Choose a Recovery Backup first.');
      return;
    }
    final secret = passphrase.text;
    if (secret.length < 8) {
      setState(() {
        message =
            'Enter the Recovery Backup passphrase (at least 8 characters).';
      });
      return;
    }

    await _discardPreview();
    if (!mounted) return;
    setState(() {
      working = true;
      message = 'Decrypting and verifying a separate staging copy…';
    });

    StagedDatabaseRecovery? candidate;
    LocalDatabase? previewStore;
    try {
      final previousKey = await SecureAuth.storedDatabaseHexKeyForRecovery();
      final keyResolution = await SecureAuth.recoveryDatabaseKeyCandidate();
      final livePath = await LocalDatabase.defaultPath();
      candidate = await LocalDatabase.stagePortableRecovery(
        livePath: livePath,
        backupPath: path,
        passphrase: secret,
        encryptionHexKey: keyResolution.key,
      );

      previewStore = await LocalDatabase.openAtPath(
        candidate.stagingPath,
        encryptionHexKey: keyResolution.key,
      );
      final debts = previewStore.debts();
      final accounts = previewStore.balanceAccounts(activeOnly: false);
      final preview = _RecoveryBackupPreview(
        recurring: previewStore.recurringPayments().length,
        balances: previewStore.anchors().length,
        debts: debts.length,
        repayments: debts.fold<int>(
          0,
          (total, debt) => total + debt.repayments.length,
        ),
        bankingAccounts: accounts
            .where(
              (account) =>
                  account.sourceType == 'connected' ||
                  (account.providerKey?.isNotEmpty ?? false) ||
                  (account.providerAccountRef?.isNotEmpty ?? false) ||
                  (account.connectionRef?.isNotEmpty ?? false),
            )
            .length,
      );
      previewStore.close();
      previewStore = null;
      if (!mounted) {
        await LocalDatabase.discardStagedRecovery(candidate);
        return;
      }

      passphrase.clear();
      setState(() {
        _staged = candidate;
        _preview = preview;
        _stagedKey = keyResolution.key;
        _previousKey = previousKey;
        _persistStagedKey = keyResolution.shouldPersist;
        working = false;
        message =
            'Recovery Backup decrypted, staged and verified. '
            'Review the summary before replacing the live database.';
      });
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      try {
        previewStore?.close();
      } catch (_) {}
      if (candidate != null) {
        try {
          await LocalDatabase.discardStagedRecovery(candidate);
        } catch (cleanupError, cleanupStack) {
          await LocalDiagnostics.record(cleanupError, cleanupStack);
        }
      }
      if (!mounted) return;
      setState(() {
        working = false;
        message =
            'The Recovery Backup could not be decrypted and verified safely. '
            'The existing database was not changed.';
      });
    }
  }

  Future<void> _commitPreview() async {
    if (working) return;
    final staged = _staged;
    final key = _stagedKey;
    if (staged == null || key == null || _preview == null) {
      setState(() => message = 'Verify and preview the Recovery Backup first.');
      return;
    }

    setState(() {
      working = true;
      message =
          'Preserving the failed database and restoring the verified copy…';
    });

    var changedKey = false;
    try {
      if (_persistStagedKey) {
        await SecureAuth.persistRecoveryDatabaseHexKey(key);
        changedKey = true;
      }
      try {
        await LocalDatabase.commitStagedRecovery(staged);
      } catch (_) {
        if (changedKey) {
          await SecureAuth.persistDatabaseHexKeyForRecovery(_previousKey);
        }
        rethrow;
      }

      _staged = null;
      _preview = null;
      _stagedKey = null;
      _previousKey = null;
      _persistStagedKey = false;
      if (!mounted) return;
      setState(() {
        working = false;
        message = 'Recovery Backup restored. Re-opening the verified database…';
      });
      await widget.onRecovered();
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (!mounted) return;
      setState(() {
        working = false;
        message =
            'The verified Recovery Backup could not replace the live database '
            'safely. The previous database remains the recovery source.';
      });
    }
  }

  Future<void> _exportDiagnostics() async {
    try {
      await BackupService.exportStartupDiagnosticReport(
        phase: widget.phase,
        failureType: widget.failureType,
      );
    } catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      if (mounted) {
        setState(
          () => message = 'The diagnostic report could not be exported.',
        );
      }
    }
  }

  Future<void> _cancel() async {
    if (working) return;
    await _discardPreview();
    if (mounted) widget.onCancel();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.health_and_safety_outlined, size: 56),
                      const SizedBox(height: 12),
                      Text(
                        'Recovery Mode',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Startup phase: $_phaseLabel',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(widget.failureMessage, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      const Text(
                        'BudgetMate verifies the Recovery Backup in a '
                        'separate encrypted staging database first. You can '
                        'review its record counts before the failed live '
                        'database is replaced; the failed database is then '
                        'preserved locally for investigation.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      OutlinedButton.icon(
                        onPressed: working ? null : _chooseBackup,
                        icon: const Icon(Icons.folder_open),
                        label: Text(
                          backupPath == null
                              ? 'Choose Recovery Backup'
                              : preview == null
                              ? 'Recovery Backup selected'
                              : 'Choose a different Recovery Backup',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: passphrase,
                        enabled: !working && preview == null,
                        obscureText: true,
                        enableSuggestions: false,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Recovery Backup passphrase',
                        ),
                      ),
                      if (preview != null) ...[
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Verified Recovery Backup preview',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Recurring payments: ${preview.recurring}',
                                ),
                                Text('Balance checks: ${preview.balances}'),
                                Text('Debts: ${preview.debts}'),
                                Text('Repayments: ${preview.repayments}'),
                                if (preview.bankingAccounts > 0)
                                  Text(
                                    'Bank-linked accounts: ${preview.bankingAccounts} '
                                    '(restored as manual; consent is not restored)',
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (message != null) ...[
                        const SizedBox(height: 10),
                        Text(message!, textAlign: TextAlign.center),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: working
                            ? null
                            : preview == null
                            ? _preparePreview
                            : _commitPreview,
                        icon: working
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                preview == null
                                    ? Icons.fact_check_outlined
                                    : Icons.restore,
                              ),
                        label: Text(
                          working
                              ? 'Working…'
                              : preview == null
                              ? 'Verify & preview'
                              : 'Restore this verified backup',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: working ? null : _exportDiagnostics,
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('Export startup diagnostics'),
                      ),
                      if (widget.phase != 'recovery_required')
                        TextButton(
                          onPressed: working ? null : _cancel,
                          child: const Text('Back'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
