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
  String loadingMessage = 'Preparing Money Calendar…';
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
    _prepare(checkCrashLoop:true);
  }

  Future<void> _markStartupPhase(String phase) async {
    failurePhase=phase;
    try{
      await StartupBreadcrumbs.markPhase(phase);
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
    }
  }

  Future<void> _recordStartupFailure(String phase) async {
    try{
      await StartupBreadcrumbs.recordFailure(phase);
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
    }
  }

  Future<void> _prepare({bool checkCrashLoop=false}) async {
    try{
      final state=await StartupBreadcrumbs.beginAttempt();
      if(checkCrashLoop&&state.recoveryRecommended){
        await StartupBreadcrumbs.suspendAttempt();
        if(!mounted)return;
        setState(() {
          loading=false;
          failurePhase=state.lastFailurePhase??'startup';
          failureType='RepeatedStartupFailure';
          error=
              'Money Calendar detected repeated incomplete or failed startup '
              'attempts. The existing local database has been preserved. '
              'You can try again once, inspect privacy-safe diagnostics, or '
              'restore a verified Recovery Backup.';
        });
        return;
      }
      await _markStartupPhase('secure_storage');
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
    }
    if (mounted) {
      setState(() {
        loading = true;
        loadingMessage = 'Checking secure storage…';
        error = null;
        recoveryMode = false;
        failurePhase = 'secure_storage';
        failureType = null;
      });
    }
    try {
      final verifier = await SecureAuth.readVerifier();
      if (verifier == null) {
        await _openDatabase(
          initiallyUnlocked:false,
          attemptAlreadyStarted:true,
        );
        return;
      }
      try{
        await StartupBreadcrumbs.suspendAttempt();
      }catch(e,stack){
        await LocalDiagnostics.record(e,stack);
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
      await _recordStartupFailure('secure_storage');
      if (!mounted) return;
      setState(() {
        failurePhase = 'secure_storage';
        failureType = e.runtimeType.toString();
        error = 'Money Calendar could not prepare its secure local storage.';
        loading = false;
      });
    }
  }

  Future<void> _openDatabase({
    required bool initiallyUnlocked,
    bool attemptAlreadyStarted=false,
  }) async {
    if(!attemptAlreadyStarted){
      try{
        await StartupBreadcrumbs.beginAttempt();
      }catch(e,stack){
        await LocalDiagnostics.record(e,stack);
      }
    }
    await _markStartupPhase('database_key');
    if (mounted) {
      setState(() {
        loading = true;
        loadingMessage = 'Preparing secure database…';
        error = null;
        needsPreDatabaseUnlock = false;
      });
    }
    var phase='database_key';
    try {
      final databaseExists=await LocalDatabase.defaultDatabaseExists();
      final key=await SecureAuth.databaseHexKey(
        databaseExists:databaseExists,
      );
      final actorId=await SecureAuth.syncActorId();
      final path=await LocalDatabase.defaultPath();

      phase='database_worker';
      await _markStartupPhase(phase);
      if(mounted){
        setState(() {
          loadingMessage='Checking and preparing database…';
        });
      }
      final prepared=await DatabaseStartupWorker.prepare(
        path:path,
        encryptionHexKey:key,
        syncActorId:actorId,
      );
      if(prepared.schemaVersion!=currentDatabaseSchemaVersion){
        throw StateError(
          'Database worker returned schema ${prepared.schemaVersion}; '
          'expected $currentDatabaseSchemaVersion.',
        );
      }

      phase='database_open';
      await _markStartupPhase(phase);
      if(mounted){
        setState(() {
          loadingMessage='Finalizing secure database…';
        });
      }
      final db=await LocalDatabase.openAtPath(
        path,
        encryptionHexKey:key,
        syncActorId:actorId,
        initialFinancialSnapshot:prepared.financialSnapshot,
      );
      phase='security_verifier';
      await _markStartupPhase(phase);
      final verifierResolution =
          await SecureAuth.ensureVerifierForDatabase(db);

      if (!initiallyUnlocked && verifierResolution.verifier != null) {
        final verifier = verifierResolution.verifier!;
        db.close();
        try{
          await StartupBreadcrumbs.suspendAttempt();
        }catch(e,stack){
          await LocalDiagnostics.record(e,stack);
        }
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
      await _markStartupPhase('shell_build');
      setState(() {
        store = db;
        _databaseOpenedInitiallyUnlocked = initiallyUnlocked;
        loading = false;
      });
    } on DatabaseKeyUnavailableException catch (e, stack) {
      await LocalDiagnostics.record(e, stack);
      await _recordStartupFailure('database_key');
      if (!mounted) return;
      setState(() {
        failurePhase = 'database_key';
        failureType = e.runtimeType.toString();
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
      await _recordStartupFailure(phase);
      if (!mounted) return;
      setState(() {
        failurePhase = phase;
        failureType = e.runtimeType.toString();
        error =
            'The encrypted Money Calendar database could not be opened safely.';
        loading = false;
      });
    }
  }

  Future<String?> _requestRecoveryPassphrase(
    BuildContext dialogContext,
  ) async {
    final controller=TextEditingController();
    String? validation;
    final result=await showDialog<String>(
      context:dialogContext,
      barrierDismissible:false,
      builder:(context)=>StatefulBuilder(
        builder:(context,setDialogState)=>AlertDialog(
          title:const Text('Recovery Backup passphrase'),
          content:TextField(
            controller:controller,
            autofocus:true,
            obscureText:true,
            decoration:InputDecoration(
              labelText:'Passphrase',
              errorText:validation,
            ),
            onSubmitted:(_){
              final value=controller.text;
              if(value.length<8){
                setDialogState(() {
                  validation='Passphrase must be at least 8 characters.';
                });
                return;
              }
              Navigator.pop(context,value);
            },
          ),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(context),
              child:const Text('Cancel'),
            ),
            FilledButton(
              onPressed:(){
                final value=controller.text;
                if(value.length<8){
                  setDialogState(() {
                    validation='Passphrase must be at least 8 characters.';
                  });
                  return;
                }
                Navigator.pop(context,value);
              },
              child:const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _restoreRecoveryBackup(BuildContext errorContext) async {
    if(recoveryBusy)return;
    final path=await BackupService.chooseRestoreFile();
    if(path==null)return;
    if(!errorContext.mounted)return;

    final passphrase=await _requestRecoveryPassphrase(errorContext);
    if(passphrase==null)return;
    if(!mounted)return;

    setState(() {
      recoveryBusy=true;
      recoveryMessage='Verifying Recovery Backup…';
    });

    String? previousKey;
    var changedKey=false;
    try{
      final livePath=await LocalDatabase.defaultPath();
      previousKey=await SecureAuth.storedDatabaseHexKeyForRecovery();
      final previousValid=previousKey!=null &&
          RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(previousKey);
      final recoveryKey=previousValid
          ?previousKey
          :SecureAuth.generateDatabaseHexKeyForRecovery();

      final staged=await LocalDatabase.stagePortableRecovery(
        livePath:livePath,
        backupPath:path,
        passphrase:passphrase,
        encryptionHexKey:recoveryKey,
      );
      if(!mounted)return;
      setState(() {
        recoveryMessage='Preserving the failed database and restoring…';
      });

      if(!previousValid){
        await SecureAuth.persistDatabaseHexKeyForRecovery(recoveryKey);
        changedKey=true;
      }

      try{
        await LocalDatabase.commitStagedRecovery(staged);
      }catch(_){
        if(changedKey){
          try{
            await SecureAuth.persistDatabaseHexKeyForRecovery(previousKey);
          }catch(restoreKeyError,restoreKeyStack){
            await LocalDiagnostics.record(restoreKeyError,restoreKeyStack);
          }
        }
        rethrow;
      }

      // Recovery Backups deliberately do not carry app-lock credentials.
      await SecureAuth.clearVerifier();
      if(!mounted)return;
      setState(() {
        recoveryMessage='Recovery Backup restored and verified.';
        recoveryBusy=false;
      });
      await _prepare();
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      if(!mounted)return;
      setState(() {
        recoveryBusy=false;
        recoveryMessage=e is FormatException
            ?e.message.toString()
            :'Recovery could not be completed safely. '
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
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize:MainAxisSize.min,
              children:[
                const CircularProgressIndicator(),
                const SizedBox(height:16),
                Text(loadingMessage,textAlign:TextAlign.center),
              ],
            ),
          ),
        ),
      );
    }

    if (error != null && recoveryMode) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: _PreDatabaseRecoveryPanel(
          phase:failurePhase,
          failureType:failureType,
          failureMessage:error!,
          onCancel:(){
            if(!mounted)return;
            setState(()=>recoveryMode=false);
          },
          onRecovered:()=>_openDatabase(initiallyUnlocked:true),
        ),
      );
    }

    if (error != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home:Builder(
          builder:(errorContext)=>Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: SingleChildScrollView(
                    padding:const EdgeInsets.all(24),
                    child:Card(
                      child:Padding(
                        padding:const EdgeInsets.all(24),
                        child:Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.health_and_safety_outlined,size:56),
                            const SizedBox(height:14),
                            const Text(
                              'Recovery Mode',
                              textAlign:TextAlign.center,
                              style:TextStyle(
                                fontSize:22,
                                fontWeight:FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height:8),
                            Text(error!,textAlign:TextAlign.center),
                            const SizedBox(height:10),
                            const Text(
                              'Money Calendar will not delete or replace the '
                              'failed database unless a Recovery Backup is '
                              'successfully decrypted, staged and verified first.',
                              textAlign:TextAlign.center,
                            ),
                            if(recoveryMessage!=null)...[
                              const SizedBox(height:12),
                              Text(
                                recoveryMessage!,
                                textAlign:TextAlign.center,
                                style:Theme.of(errorContext).textTheme.bodyMedium,
                              ),
                            ],
                            const SizedBox(height:18),
                            SizedBox(
                              width:double.infinity,
                              child:FilledButton.icon(
                                onPressed:recoveryBusy?null:_prepare,
                                icon:const Icon(Icons.refresh),
                                label:const Text('Try again'),
                              ),
                            ),
                            const SizedBox(height:8),
                            SizedBox(
                              width:double.infinity,
                              child:OutlinedButton.icon(
                                onPressed:recoveryBusy
                                    ?null
                                    :()=>_restoreRecoveryBackup(errorContext),
                                icon:const Icon(Icons.restore_rounded),
                                label:Text(
                                  recoveryBusy
                                      ?'Recovery in progress…'
                                      :'Restore Recovery Backup',
                                ),
                              ),
                            ),
                            const SizedBox(height:8),
                            TextButton.icon(
                              onPressed:recoveryBusy
                                  ?null
                                  :()async{
                                      try{
                                        await LocalDiagnostics
                                            .exportPrivacySafeReport();
                                      }catch(e,stack){
                                        await LocalDiagnostics.record(e,stack);
                                      }
                                    },
                              icon:const Icon(Icons.description_outlined),
                              label:const Text('Export privacy-safe diagnostics'),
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
      final ok = await SecureAuth.verifyCurrentPin(pin.text.trim());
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


class _PreDatabaseRecoveryPanel extends StatefulWidget {
  final String phase;
  final String? failureType;
  final String failureMessage;
  final VoidCallback onCancel;
  final Future<void> Function() onRecovered;

  const _PreDatabaseRecoveryPanel({
    required this.phase,
    required this.failureType,
    required this.failureMessage,
    required this.onCancel,
    required this.onRecovered,
  });

  @override
  State<_PreDatabaseRecoveryPanel> createState() =>
      _PreDatabaseRecoveryPanelState();
}

class _PreDatabaseRecoveryPanelState
    extends State<_PreDatabaseRecoveryPanel> {
  final passphrase=TextEditingController();
  String? backupPath;
  String? message;
  bool working=false;

  @override
  void dispose(){
    passphrase.dispose();
    super.dispose();
  }

  Future<void> _chooseBackup() async {
    if(working)return;
    try{
      final path=await BackupService.chooseRestoreFile();
      if(path==null||!mounted)return;
      setState((){
        backupPath=path;
        message=null;
      });
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      if(mounted){
        setState((){
          message='The Recovery Backup picker could not be opened.';
        });
      }
    }
  }

  Future<void> _restore() async {
    if(working)return;
    final path=backupPath;
    if(path==null){
      setState(()=>message='Choose a Recovery Backup first.');
      return;
    }
    final secret=passphrase.text;
    if(secret.length<8){
      setState((){
        message='Enter the Recovery Backup passphrase (at least 8 characters).';
      });
      return;
    }

    setState((){
      working=true;
      message=null;
    });
    try{
      final keyResolution=await SecureAuth.recoveryDatabaseKeyCandidate();
      final livePath=await LocalDatabase.defaultPath();
      final staged=await LocalDatabase.stagePortableRecovery(
        livePath:livePath,
        backupPath:path,
        passphrase:secret,
        encryptionHexKey:keyResolution.key,
      );
      if(keyResolution.shouldPersist){
        await SecureAuth.persistRecoveryDatabaseHexKey(keyResolution.key);
      }
      await LocalDatabase.commitStagedRecovery(staged);
      if(!mounted)return;
      await widget.onRecovered();
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      if(!mounted)return;
      setState((){
        message=
            'The Recovery Backup could not be verified and restored safely. '
            'The existing database was not deliberately deleted or reset.';
      });
    }finally{
      if(mounted)setState(()=>working=false);
    }
  }

  Future<void> _exportDiagnostics() async {
    try{
      await BackupService.exportStartupDiagnosticReport(
        phase:widget.phase,
        failureType:widget.failureType,
      );
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      if(mounted){
        setState(()=>message='The diagnostic report could not be exported.');
      }
    }
  }

  @override
  Widget build(BuildContext context){
    return Scaffold(
      body:SafeArea(
        child:Center(
          child:ConstrainedBox(
            constraints:const BoxConstraints(maxWidth:520),
            child:SingleChildScrollView(
              padding:const EdgeInsets.all(24),
              child:Card(
                child:Padding(
                  padding:const EdgeInsets.all(24),
                  child:Column(
                    crossAxisAlignment:CrossAxisAlignment.stretch,
                    children:[
                      const Icon(Icons.health_and_safety_outlined,size:56),
                      const SizedBox(height:12),
                      Text(
                        'Recovery Mode',
                        textAlign:TextAlign.center,
                        style:Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight:FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height:8),
                      Text(
                        widget.failureMessage,
                        textAlign:TextAlign.center,
                      ),
                      const SizedBox(height:8),
                      const Text(
                        'Money Calendar will restore into a separate encrypted '
                        'staging database and verify it before replacing the '
                        'live file. The failed database is preserved locally '
                        'for investigation. Use a Recovery Backup, not a '
                        'Safety Backup from another installation.',
                        textAlign:TextAlign.center,
                      ),
                      const SizedBox(height:18),
                      OutlinedButton.icon(
                        onPressed:working?null:_chooseBackup,
                        icon:const Icon(Icons.folder_open),
                        label:Text(
                          backupPath==null
                              ?'Choose Recovery Backup'
                              :'Recovery Backup selected',
                        ),
                      ),
                      const SizedBox(height:10),
                      TextField(
                        controller:passphrase,
                        enabled:!working,
                        obscureText:true,
                        enableSuggestions:false,
                        autocorrect:false,
                        decoration:const InputDecoration(
                          labelText:'Recovery Backup passphrase',
                        ),
                      ),
                      if(message!=null)...[
                        const SizedBox(height:10),
                        Text(
                          message!,
                          textAlign:TextAlign.center,
                          style:TextStyle(
                            color:Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height:16),
                      FilledButton.icon(
                        onPressed:working?null:_restore,
                        icon:working
                            ?const SizedBox(
                                width:18,
                                height:18,
                                child:CircularProgressIndicator(strokeWidth:2),
                              )
                            :const Icon(Icons.restore),
                        label:Text(
                          working?'Verifying and restoring…':'Restore safely',
                        ),
                      ),
                      const SizedBox(height:8),
                      TextButton.icon(
                        onPressed:working?null:_exportDiagnostics,
                        icon:const Icon(Icons.description_outlined),
                        label:const Text('Export startup diagnostics'),
                      ),
                      TextButton(
                        onPressed:working?null:widget.onCancel,
                        child:const Text('Back'),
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
