part of '../../main.dart';

class _SettingsTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onImport;
  final VoidCallback onChanged;
  final VoidCallback onAppSettingsChanged;
  const _SettingsTab({required this.store, required this.onImport, required this.onChanged, required this.onAppSettingsChanged});
  @override State<_SettingsTab> createState()=>_SettingsTabState();
}
class _SettingsTabState extends State<_SettingsTab>{
  String? _pendingLayoutApplyName;
  final Set<String> _runningActions=<String>{};

  bool _actionRunning(String key)=>_runningActions.contains(key);

  Future<void> _runOnceVoid(
    String key,
    Future<void> Function() action,
  ) async {
    if(_runningActions.contains(key))return;
    _runningActions.add(key);
    if(mounted)setState((){});
    try{
      await action();
    }finally{
      _runningActions.remove(key);
      if(mounted)setState((){});
    }
  }
  Future<String?> _transferPassphrase({required bool confirm}) async {
    final a=TextEditingController(),b=TextEditingController();
    String? passphraseError;
    String? confirmationError;
    final result=await showDialog<String>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(dialogContext,setDialogState)=>AlertDialog(
          title:Text(confirm?'Protect Recovery Backup':'Recovery Backup passphrase'),
          content:Column(mainAxisSize:MainAxisSize.min,children:[
            Text(confirm
              ? 'Use a passphrase of at least 15 characters. Longer memorable passphrases are encouraged. You will need the same passphrase on the reinstall or another device.'
              : 'Enter the passphrase used when this transfer file was created.'),
            const SizedBox(height:12),
            TextField(
              controller:a,
              obscureText:true,
              autofocus:true,
              decoration:InputDecoration(
                labelText:'Passphrase',
                errorText:passphraseError,
              ),
            ),
            if(confirm)TextField(
              controller:b,
              obscureText:true,
              decoration:InputDecoration(
                labelText:'Confirm passphrase',
                errorText:confirmationError,
              ),
            ),
          ]),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Cancel'),
            ),
            FilledButton(
              onPressed:(){
                final value=a.text;
                String? nextPassphraseError;
                String? nextConfirmationError;
                if(confirm){
                  if(!RecoveryBackupCrypto.isValidNewPassphrase(value)){
                    nextPassphraseError='Use at least 15 characters.';
                  }
                  if(value!=b.text){
                    nextConfirmationError='Passphrases do not match.';
                  }
                }else if(value.runes.length<
                    RecoveryBackupCrypto.minimumLegacyRestorePassphraseLength){
                  nextPassphraseError='Passphrase is too short.';
                }
                if(nextPassphraseError!=null||nextConfirmationError!=null){
                  setDialogState((){
                    passphraseError=nextPassphraseError;
                    confirmationError=nextConfirmationError;
                  });
                  return;
                }
                Navigator.pop(dialogContext,value);
              },
              child:Text(confirm?'Create':'Unlock'),
            ),
          ],
        ),
      ),
    );
    a.dispose();b.dispose();
    return result;
  }

  Future<bool> _reauthenticateSecurityChange() async {
    if(!securityChangeRequiresReauthentication(
      pinEnabled:widget.store.pinEnabled,
    )){
      return true;
    }

    final pin=TextEditingController();
    final biometricEnabled=await SecureAuth.biometricEnabled();
    final biometricAvailable=
        biometricEnabled&&await SecureAuth.biometricAvailable();
    final choice=await showDialog<String>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Confirm it’s you'),
        content:TextField(
          controller:pin,
          autofocus:true,
          obscureText:true,
          keyboardType:TextInputType.number,
          maxLength:6,
          decoration:const InputDecoration(labelText:'Current PIN'),
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext),
            child:const Text('Cancel'),
          ),
          if(biometricAvailable)TextButton.icon(
            onPressed:()=>Navigator.pop(dialogContext,'__biometric__'),
            icon:const Icon(Icons.fingerprint),
            label:const Text('Use biometrics'),
          ),
          FilledButton(
            onPressed:()=>Navigator.pop(dialogContext,pin.text.trim()),
            child:const Text('Confirm'),
          ),
        ],
      ),
    );
    pin.dispose();
    if(choice==null)return false;

    final ok=choice=='__biometric__'
        ?await SecureAuth.authenticateBiometric()
        :await SecureAuth.verifyCurrentPin(choice);
    if(!ok&&mounted){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Current authentication was not accepted.')),
      );
    }
    return ok;
  }

  Future<void> _restoreSecurityVerifier(
    Map<String,String>? verifier, {
    required bool biometricEnabled,
  }) async {
    if(verifier==null){
      await SecureAuth.clearVerifier();
      return;
    }
    await SecureAuth.saveVerifier(
      verifier['hash']!,
      verifier['salt']!,
      verifier['algorithm']??PinSecurity.legacyAlgorithm,
    );
    await SecureAuth.setBiometricEnabled(biometricEnabled);
  }

  Future<void> setPin() =>
      _runOnceVoid('security-pin',_setPinImpl);

  Future<void> disablePin() =>
      _runOnceVoid('security-disable-pin',_disablePinImpl);

  Future<void> restore({bool asSync=false}) =>
      _runOnceVoid(
        asSync?'sync-restore':'recovery-restore',
        ()=>_restoreImpl(asSync:asSync),
      );

  Future<void> resetData() =>
      _runOnceVoid('reset-data',_resetDataImpl);

  Future<void> _createRecoveryBackup() =>
      _runOnceVoid('recovery-export',_createRecoveryBackupImpl);

  Future<void> _restoreSafetyBackup(SafetyBackupEntry entry) =>
      _runOnceVoid(
        'safety-restore',
        ()=>_restoreSafetyBackupImpl(entry),
      );

  Future<void> _deleteSafetyBackupEntry(SafetyBackupEntry entry) =>
      _runOnceVoid(
        'safety-delete',
        ()=>_deleteSafetyBackupEntryImpl(entry),
      );

  Future<void> _setPinImpl() async {
    if(widget.store.pinEnabled&&!await _reauthenticateSecurityChange())return;
    final previousVerifier=await SecureAuth.readVerifier();
    final previousBiometric=await SecureAuth.biometricEnabled();
    final a=TextEditingController(),b=TextEditingController();
    String? pinError;
    String? confirmationError;
    final p=await showDialog<String>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(dialogContext,setDialogState)=>AlertDialog(
          title:Text(widget.store.pinEnabled?'Change PIN':'Set 6 digit PIN'),
          content:Column(mainAxisSize:MainAxisSize.min,children:[
            TextField(
              controller:a,
              autofocus:true,
              obscureText:true,
              keyboardType:TextInputType.number,
              maxLength:6,
              decoration:InputDecoration(
                labelText:'New PIN',
                errorText:pinError,
              ),
            ),
            TextField(
              controller:b,
              obscureText:true,
              keyboardType:TextInputType.number,
              maxLength:6,
              decoration:InputDecoration(
                labelText:'Confirm PIN',
                errorText:confirmationError,
              ),
            ),
          ]),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Cancel'),
            ),
            FilledButton(
              onPressed:(){
                final x=a.text.trim(),y=b.text.trim();
                final valid=PinSecurity.isValidNewPin(x);
                final matches=x==y;
                if(!valid||!matches){
                  setDialogState((){
                    pinError=valid?null:'Enter exactly 6 digits.';
                    confirmationError=matches?null:'PINs do not match.';
                  });
                  return;
                }
                Navigator.pop(dialogContext,x);
              },
              child:const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if(p!=null){
      final salt=PinSecurity.newSalt();
      final hash=await PinSecurity.hashPin(p,salt);
      try{
        await SecureAuth.saveVerifier(hash,salt,PinSecurity.currentAlgorithm);
        widget.store.setPinEnabled();
      }catch(e){
        try{
          await _restoreSecurityVerifier(
            previousVerifier,
            biometricEnabled:previousBiometric,
          );
        }catch(_){}
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text('PIN change was not applied safely: $e')),
        );
        return;
      }
      if(mounted){
        setState((){});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('PIN saved securely')),
        );
      }
    }
  }

  Future<void> _disablePinImpl() async {
    if(!await _reauthenticateSecurityChange())return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Turn PIN off?'),content:const Text('The app will open without asking for a PIN.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Turn off'))],
    ));
    if(ok!=true)return;

    final previousVerifier=await SecureAuth.readVerifier();
    final previousBiometric=await SecureAuth.biometricEnabled();
    try{
      await SecureAuth.clearVerifier();
      widget.store.clearPin();
    }catch(e){
      try{
        await _restoreSecurityVerifier(
          previousVerifier,
          biometricEnabled:previousBiometric,
        );
      }catch(_){}
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text('PIN protection was not changed safely: $e')),
        );
      }
      return;
    }
    if(mounted)setState((){});
  }

  String _restorePreviewText(BackupPreview preview) {
    final created=preview.createdAt;
    final sourceVersion=preview.appVersion==null
        ?'Legacy backup (app version metadata unavailable)'
        :'Created by Money Calendar ${preview.appVersion}'
          '${preview.appBuild==null?'':' • build ${preview.appBuild}'}';
    final provenance=created==null
        ?'File modified: ${_dateText(preview.modified)} at ${_timeText(preview.modified)}'
        :'Created: ${_dateText(created.toLocal())} at ${_timeText(created.toLocal())}';
    final verification=preview.hasManifest
        ?'Manifest v${preview.manifestVersion ?? 0} • ${preview.verificationState}'
        :'Legacy backup • structural and semantic validation passed';
    final compatibility=preview.compatible
        ?'Compatible database schema ${preview.schemaVersion} → current $currentDatabaseSchemaVersion'
        :'Not compatible with the current database schema';
    final banking=preview.bankingAccounts<=0
        ?'No bank-linked account context detected.'
        :'${preview.bankingAccounts} bank-linked account${preview.bankingAccounts==1?'':'s'} detected. '
          'Bank credentials, live consent, pending transactions and sync sessions are never restored; '
          'restored bank-linked accounts return as manual accounts until reconnected.';

    return '$provenance\n'
        '$sourceVersion\n'
        '$compatibility\n'
        '$verification\n\n'
        'Financial records\n'
        '• Recurring rules: ${preview.recurring}\n'
        '• Preserved recurring occurrences: ${preview.preservedOccurrences}\n'
        '• One-off transactions: ${preview.oneOffs}\n'
        '• Accounts: ${preview.accounts}\n'
        '• Balance checks: ${preview.balances}\n'
        '• Balance account entries: ${preview.balanceEntries}\n'
        '• Balance reconciliations: ${preview.reconciliations}\n'
        '• Debts: ${preview.debts}\n'
        '• Debt repayments: ${preview.repayments}\n'
        '• Debt payment changes: ${preview.debtPaymentChanges}\n'
        '• Debt balance corrections: ${preview.debtBalanceCorrections}\n'
        '• Custom bank holidays: ${preview.customHolidays}\n\n'
        'Restore scope\n'
        'Finance-critical settings always restore: currency, region and financial thresholds. '
        'Date format, appearance, accessibility, update channel and backup preferences are optional. '
        'App-lock PIN/biometric secrets, screen-privacy settings and onboarding state are not restored.\n\n'
        'Banking\n$banking';
  }
  Future<void> _restoreImpl({bool asSync=false}) async {
    final path=await BackupService.chooseRestoreFile();
    if(path==null)return;
    BackupPreview preview;
    String? passphrase;
    try{
      preview=BackupService.inspectBackup(widget.store,path);
    }catch(_){
      passphrase=await _transferPassphrase(confirm:false);
      if(passphrase==null)return;
      try{
        preview=BackupService.inspectBackup(widget.store,path,passphrase:passphrase);
      }catch(e){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Backup rejected: $e')));
        return;
      }
    }
    var restorePreferences=false;
    final preferenceChoice=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(dialogContext,setDialogState)=>AlertDialog(
          title:const Text('Restore backup?'),
          content:SizedBox(
            width:560,
            child:SingleChildScrollView(
              child:Column(
                mainAxisSize:MainAxisSize.min,
                crossAxisAlignment:CrossAxisAlignment.start,
                children:[
                  Text(_restorePreviewText(preview)),
                  const SizedBox(height:14),
                  if(!asSync)CheckboxListTile(
                    contentPadding:EdgeInsets.zero,
                    value:restorePreferences,
                    onChanged:(value)=>setDialogState(
                      ()=>restorePreferences=value??false,
                    ),
                    title:const Text('Also restore app preferences'),
                    subtitle:const Text(
                      'Includes date format, appearance, accessibility, update channel and backup reminder/frequency settings. '
                      'Leave this off to restore finance without changing how this installation is configured.',
                    ),
                  ),
                  const SizedBox(height:8),
                  const Text(
                    'A new verified Safety Backup of the current data will be created before replacement starts.',
                  ),
                ],
              ),
            ),
          ),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Cancel'),
            ),
            FilledButton(
              onPressed:()=>Navigator.pop(
                dialogContext,
                asSync?false:restorePreferences,
              ),
              child:Text(
                asSync||!restorePreferences
                  ?'Restore finance only'
                  :'Restore finance + preferences',
              ),
            ),
          ],
        ),
      ),
    );
    if(preferenceChoice==null)return;
    final safety=await BackupService.createSafetyBackup(widget.store,reason:'before-restore');
    try{
      widget.store.restoreFromBackup(
        path,
        passphrase:passphrase,
        restorePreferences:preferenceChoice,
      );
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      var recovered=false;
      try{
        widget.store.restoreFromBackup(safety.path);
        widget.store.refreshFinancialSnapshot();
        recovered=widget.store.verifyIntegrity()=='ok';
      }catch(restoreError,restoreStack){
        await LocalDiagnostics.record(restoreError,restoreStack);
      }
      if(mounted){
        final message=recovered
          ?'Restore failed. The verified Safety Backup was restored.'
          :'Restore failed and rollback could not be verified. '
            'The existing database has been preserved for recovery; do not reset it.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text(message)),
        );
      }
      return;
    }
    if(asSync)widget.store.setLastSync(DateTime.now(),'Imported transfer file');
    widget.onChanged();widget.onAppSettingsChanged();
    if(mounted){
      setState((){});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:Text(
            preferenceChoice
              ?'Recovery Backup finance and app preferences restored.'
              :'Recovery Backup finance restored; this installation’s app preferences were kept.',
          ),
        ),
      );
    }
  }

  Future<void> _resetDataImpl() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Reset financial data?'),
      content:const Text('Recurring payments, balances, debts and imported holidays will be cleared. A Safety Backup will be created first. Create a Recovery Backup separately if you need a copy that survives reinstall.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Reset'))],
    ));
    if(ok==true){
      await BackupService.createSafetyBackup(widget.store,reason:'before-reset');
      widget.store.clearFinancialData();widget.onChanged();
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Financial data reset')));
    }
  }

  Future<void> showHelp() async {
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Money Calendar help'),
      content:const SingleChildScrollView(child:Text(
        'Calendar: every day shows its end-of-day total. A soft coral highlight means the balance is below your chosen threshold. Tap a day to see the adjustments that produced that total.\n\n'
        'Recurring: payments are generated from their schedule and working-day rule. Every 4 weeks means an exact 28-day interval.\n\n'
        'Balance correction: enter the current figures for the account types you choose. Credit-card amounts are treated as money owed. The combined total becomes the balance anchor for that date.\n\n'
        'Debts: the default payment repeats on the selected schedule. Individual payments can be overridden and the final payment is capped at the amount still owed.\n\n'
        'Backup & sync: Safety Backups stay inside this installation. Recovery Backups are passphrase protected and are the format to keep for reinstall or anreinstall or another device. Automatic Safety Backups are optional and off by default.'
      )),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
    ));
  }

  Future<void> openGithubUpdates() async {
    final uri=Uri.parse('https://github.com/phuk-prog/Private/actions/workflows/local-only-build.yml');
    final ok=await launchUrl(uri,mode:LaunchMode.externalApplication);
    if(!ok&&mounted){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open GitHub.')));
    }
  }


  Future<void> _showSettingsSection(String title,Widget child) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder:(routeContext)=>Scaffold(
          appBar:AppBar(title:Text(title)),
          body:SafeArea(
            child:Align(
              alignment:Alignment.topCenter,
              child:ConstrainedBox(
                constraints:const BoxConstraints(maxWidth:720),
                child:SingleChildScrollView(
                  padding:const EdgeInsets.fromLTRB(16,12,16,28),
                  child:FocusTraversalGroup(child:child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if(mounted)setState((){});
  }

  Widget _settingsButton(IconData icon,String title,String subtitle,VoidCallback onTap,{Color? iconBackground,Widget? trailing}){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final rowRadius=layout.id==0?16.0:layout.radius.clamp(3.0,28.0).toDouble();
    final iconRadius=layout.id==0?13.0:(layout.buttonRadius*0.8).clamp(2.0,20.0).toDouble();

    return Card(
      margin:EdgeInsets.only(bottom:9),
      child:InkWell(
        borderRadius:BorderRadius.circular(rowRadius),
        onTap:onTap,
        child:Padding(
          padding:EdgeInsets.symmetric(horizontal:12,vertical:10),
          child:Row(children:[
            Container(
              width:46,height:46,
              decoration:BoxDecoration(color:(iconBackground ?? Theme.of(context).colorScheme.secondary.withValues(alpha:0.10)),borderRadius:BorderRadius.circular(iconRadius),border:Border.all(color:colors.border)),
              child:Icon(icon,color:Theme.of(context).colorScheme.secondary,size:25),
            ),
            SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,style:TextStyle(fontSize:15.5,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.onSurface)),
              SizedBox(height:2),
              Text(subtitle,style:TextStyle(fontSize:11.5,color:Theme.of(context).colorScheme.onSurface.withValues(alpha:0.68))),
            ])),
            trailing??Icon(Icons.chevron_right,color:Theme.of(context).colorScheme.secondary),
          ]),
        ),
      ),
    );
  }

  Future<void> _chooseAppLayout() async {
    final current=widget.store.layoutStyle.clamp(0,moneyLayouts.length-1).toInt();
    final chosen=await showDialog<int>(
      context:context,
      builder:(_)=>MoneyLayoutPicker(current:current),
    );
    if(chosen==null||chosen==current||!mounted)return;

    final target=moneyLayout(chosen);
    final save=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text('Use ${target.name}?'),
        content:Text(
          'Saving will reload Money Calendar’s interface to apply the new layout. '
          'Your financial data and Theme mode will not be changed. '
          'The preset’s native recommendation is ${target.dark?'Dark':'Light'}, '
          'but your current Light/Dark/System choice stays in control.',
        ),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save & apply')),
        ],
      ),
    );
    if(save!=true||!mounted)return;

    widget.store.setLayoutStyle(chosen);

    // Close Appearance first. The outer Appearance workflow waits for the
    // route to finish and a real frame boundary before rebuilding MaterialApp.
    _pendingLayoutApplyName=target.name;
    Navigator.of(context).pop();
  }

  Future<void> _showAppearance() async {
    void saved(){
      if(!mounted)return;
      setState((){});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Appearance saved. It will be fully applied next time Money Calendar opens.')),
      );
    }
    final activeLayout=moneyLayout(widget.store.layoutStyle);
    Widget sectionHeading(String title,String subtitle)=>Align(
      alignment:Alignment.centerLeft,
      child:Padding(
        padding:const EdgeInsets.only(top:8,bottom:8),
        child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,
          children:[
            Text(title,style:Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight:FontWeight.w800,
            )),
            const SizedBox(height:2),
            Text(subtitle,style:Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
    await _showSettingsSection('Appearance & display',Column(mainAxisSize:MainAxisSize.min,children:[
      sectionHeading('Presets','Choose the overall design. Accessibility settings stay independent.'),
      ListTile(
        contentPadding:EdgeInsets.zero,
        leading:Icon(Icons.palette_outlined,color:Theme.of(context).colorScheme.primary),
        title:const Text('App layout'),
        subtitle:Text('${activeLayout.name}\n${activeLayout.description}'),
        isThreeLine:true,
        trailing:OutlinedButton(
          onPressed:_chooseAppLayout,
          child:const Text('Change'),
        ),
      ),
      const Align(
        alignment:Alignment.centerLeft,
        child:Padding(
          padding:EdgeInsets.only(bottom:10),
          child:Text('16 themed layouts • miniature previews use demo data only.',style:TextStyle(fontSize:11)),
        ),
      ),
      Align(
        alignment:Alignment.centerLeft,
        child:TextButton.icon(
          onPressed:()async{
            final ok=await showDialog<bool>(
              context:context,
              builder:(dialogContext)=>AlertDialog(
                title:const Text('Restore preset defaults?'),
                content:const Text(
                  'This resets accent colour, app brightness and layout density '
                  'to the preset defaults. Theme mode, text size, high contrast '
                  'and Reduce Motion are preserved.',
                ),
                actions:[
                  TextButton(
                    onPressed:()=>Navigator.pop(dialogContext,false),
                    child:const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed:()=>Navigator.pop(dialogContext,true),
                    child:const Text('Restore defaults'),
                  ),
                ],
              ),
            );
            if(ok!=true)return;
            widget.store.restorePresetAppearanceDefaults();
            widget.onAppSettingsChanged();
            saved();
          },
          icon:const Icon(Icons.restart_alt),
          label:const Text('Restore preset defaults'),
        ),
      ),
      sectionHeading('Colour & Brightness','Adjust visual colour and luminance without changing financial data.'),
      DropdownButtonFormField<String>(
        value:widget.store.themeMode,
        decoration:const InputDecoration(labelText:'Theme mode'),
        items:const[
          DropdownMenuItem(value:'dark',child:Text('Dark')),
          DropdownMenuItem(value:'light',child:Text('Light')),
          DropdownMenuItem(value:'system',child:Text('System')),
        ],
        onChanged:(v){if(v!=null){widget.store.setThemeMode(v);saved();}},
      ),
      const SizedBox(height:10),
      DropdownButtonFormField<int>(
        value:widget.store.brightnessLevel,
        decoration:const InputDecoration(labelText:'App brightness'),
        items:const[
          DropdownMenuItem(value:1,child:Text('Level 1 • darkest')),
          DropdownMenuItem(value:2,child:Text('Level 2')),
          DropdownMenuItem(value:3,child:Text('Level 3 • brightest')),
        ],
        onChanged:(v){if(v!=null){widget.store.setBrightnessLevel(v);saved();}},
      ),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(
        value:widget.store.textSize,
        decoration:const InputDecoration(labelText:'Text size'),
        items:const[
          DropdownMenuItem(value:'small',child:Text('Small')),
          DropdownMenuItem(value:'normal',child:Text('Normal')),
          DropdownMenuItem(value:'large',child:Text('Large')),
        ],
        onChanged:(v){if(v!=null){widget.store.setTextSize(v);saved();}},
      ),
      const SizedBox(height:10),
      sectionHeading('Layout & Navigation','Density changes spacing; the chosen preset controls navigation structure.'),
      DropdownButtonFormField<String>(
        value:widget.store.layoutDensity,
        decoration:const InputDecoration(labelText:'Layout density'),
        items:const[
          DropdownMenuItem(value:'comfortable',child:Text('Comfortable')),
          DropdownMenuItem(value:'compact',child:Text('Compact')),
        ],
        onChanged:(v){if(v!=null){widget.store.setLayoutDensity(v);saved();}},
      ),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(
        value:widget.store.accentColor,
        decoration:const InputDecoration(labelText:'Accent colour'),
        items:const[
          DropdownMenuItem(value:'teal',child:Text('Teal')),
          DropdownMenuItem(value:'blue',child:Text('Blue')),
          DropdownMenuItem(value:'purple',child:Text('Purple')),
          DropdownMenuItem(value:'orange',child:Text('Orange')),
          DropdownMenuItem(value:'coral',child:Text('Coral')),
          DropdownMenuItem(value:'pink',child:Text('Pink')),
        ],
        onChanged:(v){if(v!=null){widget.store.setAccentColor(v);saved();}},
      ),
      const SizedBox(height:10),
      sectionHeading('Calendar Display','Display preferences never reinterpret saved amounts.'),
      DropdownButtonFormField<String>(
        value:widget.store.currencyCode,
        decoration:const InputDecoration(labelText:'Currency'),
        items:const[
          DropdownMenuItem(value:'GBP',child:Text('GBP (£)')),
          DropdownMenuItem(value:'EUR',child:Text('Euro (€)')),
          DropdownMenuItem(value:'USD',child:Text('Dollar (\$)')),
        ],
        onChanged:widget.store.hasFinancialData
          ?null
          :(v){
              if(v!=null){
                widget.store.setCurrencyCode(v);
                saved();
              }
            },
      ),
      if(widget.store.hasFinancialData)
        const Padding(
          padding:EdgeInsets.only(top:6),
          child:Text(
            'Currency is locked because financial amounts already exist. '
            'Changing currency requires an explicit conversion, not a symbol change.',
          ),
        ),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(
        value:widget.store.dateFormat,
        decoration:const InputDecoration(labelText:'Date format'),
        items:const[
          DropdownMenuItem(value:'DD/MM/YYYY',child:Text('DD/MM/YYYY')),
          DropdownMenuItem(value:'MM/DD/YYYY',child:Text('MM/DD/YYYY')),
          DropdownMenuItem(value:'YYYY-MM-DD',child:Text('YYYY-MM-DD')),
        ],
        onChanged:(v){if(v!=null){widget.store.setDateFormat(v);saved();}},
      ),
      sectionHeading('Accessibility','These settings override decorative choices where needed.'),
      SwitchListTile(
        contentPadding:EdgeInsets.zero,
        secondary:const Icon(Icons.contrast),
        title:const Text('High contrast'),
        subtitle:const Text('Increase edge and text contrast for readability'),
        value:widget.store.highContrast,
        onChanged:(v){widget.store.setHighContrast(v);saved();},
      ),
      SwitchListTile(
        contentPadding:EdgeInsets.zero,
        secondary:const Icon(Icons.animation),
        title:const Text('Reduce animation'),
        subtitle:const Text('Minimise motion effects and animated transitions'),
        value:widget.store.reduceAnimation,
        onChanged:(v){widget.store.setReduceAnimation(v);saved();},
      ),
    ]));
    final appliedName=_pendingLayoutApplyName;
    if(appliedName==null||!mounted)return;
    _pendingLayoutApplyName=null;

    // The route-backed Appearance page has returned, so it is safe to rebuild the app shell.
    // Wait for Flutter to complete that frame rather than guessing a device
    // speed with a fixed millisecond delay.
    await WidgetsBinding.instance.endOfFrame;
    if(!mounted)return;
    widget.onAppSettingsChanged();
    await WidgetsBinding.instance.endOfFrame;
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content:Text(
        '$appliedName applied. Your data was not affected.',
      )),
    );
  }

  Future<void> _showCalendarSettings() async {
    await _showSettingsSection('Calendar & planning',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(
        leading:const Icon(Icons.warning_amber_outlined),
        title:const Text('Low balance threshold'),
        subtitle:Text('Highlight calendar days below ${_money(widget.store.lowBalanceThresholdCents)}'),
        trailing:TextButton(onPressed:()async{
          final c=TextEditingController(text:formatFinancialAmount(widget.store.lowBalanceThresholdCents));
          final v=await showDialog<int>(context:context,builder:(d)=>AlertDialog(
            title:const Text('Low balance threshold'),
            content:TextField(
              controller:c,
              keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
              decoration:InputDecoration(labelText:'Amount $_currencySymbol'),
            ),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),
              FilledButton(onPressed:(){
                final result=parseFinancialAmount(c.text,allowNegative:true);
                if(!result.isValid){
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
                    financialInputErrorText(result.error,fieldName:'Low balance threshold'),
                  )));
                  return;
                }
                Navigator.pop(d,result.minorUnits);
              },child:const Text('Save')),
            ],
          ));
          c.dispose();
          if(v!=null){
            widget.store.setLowBalanceThresholdCents(v);
            widget.onChanged();
            if(mounted)setState((){});
          }
        },child:const Text('Change')),
      ),
      const SizedBox(height:8),
      ListTile(
        leading:const Icon(Icons.account_balance_outlined),
        title:const Text('Bank balance correction threshold'),
        subtitle:Text(
          'When connected banking is enabled, replace the calculated cash balance when the bank differs by at least ${_money(widget.store.bankBalanceCorrectionThresholdCents)}.',
        ),
        trailing:TextButton(
          onPressed:()async{
            final c=TextEditingController(
              text:formatFinancialAmount(widget.store.bankBalanceCorrectionThresholdCents),
            );
            final v=await showDialog<int>(
              context:context,
              builder:(d)=>AlertDialog(
                title:const Text('Bank balance correction threshold'),
                content:TextField(
                  controller:c,
                  keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:false),
                  decoration:InputDecoration(
                    labelText:'Amount $_currencySymbol',
                    helperText:'One app-wide threshold for all connected accounts.',
                  ),
                ),
                actions:[
                  TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),
                  FilledButton(onPressed:(){
                    final result=parseFinancialAmount(c.text);
                    if(!result.isValid){
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
                        financialInputErrorText(result.error,fieldName:'Correction threshold'),
                      )));
                      return;
                    }
                    Navigator.pop(d,result.minorUnits);
                  },child:const Text('Save')),
                ],
              ),
            );
            c.dispose();
            if(v!=null){
              widget.store.setBankBalanceCorrectionThresholdCents(v);
              if(mounted)setState((){});
            }
          },
          child:const Text('Change'),
        ),
      ),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(
        value:widget.store.region,
        decoration:const InputDecoration(labelText:'Location / bank holidays'),
        items:const[
          DropdownMenuItem(value:'england_wales',child:Text('England & Wales')),
          DropdownMenuItem(value:'scotland',child:Text('Scotland')),
          DropdownMenuItem(value:'northern_ireland',child:Text('Northern Ireland')),
        ],
        onChanged:(v)async{
          if(v==null||v==widget.store.region)return;
          final through=day(DateTime.now()).subtract(const Duration(days:1));
          final frozen=buildRegionHistoryFreeze(
            recurring:widget.store.recurringPayments(),
            oldRegion:widget.store.region,
            customHolidays:widget.store.holidays(),
            through:through,
          );
          widget.store.setRegionPreservingHistory(
            v,
            through:through,
            frozenOccurrences:frozen,
          );
          widget.onChanged();
          if(mounted)setState((){});
        },
      ),
      const SizedBox(height:10),
      const ListTile(
        leading:Icon(Icons.info_outline),
        title:Text('Working-day rules'),
        subtitle:Text('Regional bank holidays are used when recurring payments apply their working-day adjustment.'),
      ),
    ]));
  }

  Future<void> _showSecuritySettings() async {
    await _showSettingsSection('Security & privacy',Column(mainAxisSize:MainAxisSize.min,children:[
      const ListTile(
        leading:Icon(Icons.enhanced_encryption_outlined),
        title:Text('Encrypted local database'),
        subtitle:Text('The live database is encrypted with a device key stored in secure system storage.'),
      ),
      ListTile(
        leading:const Icon(Icons.lock_outline),
        title:Text(widget.store.pinEnabled?'PIN lock enabled':'PIN lock'),
        subtitle:const Text('New PINs use 6 digits. Existing 4 digit PINs keep working until changed. Biometrics are available on supported devices.'),
        trailing:FilledButton.tonal(
          onPressed:_actionRunning('security-pin')
            ?null
            :()async{await setPin();if(mounted)setState((){});},
          child:Text(
            _actionRunning('security-pin')
              ?'Working…'
              :(widget.store.pinEnabled?'Change':'Set PIN'),
          ),
        ),
      ),
      SwitchListTile(
        secondary:const Icon(Icons.visibility_off_outlined),
        title:const Text('Protect screenshots and recent-app previews'),
        subtitle:const Text('Off by default. Turn this on to block Android screenshots/screen recording where supported and mask financial details in app previews.'),
        value:widget.store.screenPrivacyEnabled,
        onChanged:(value)async{
          try{
            await ScreenPrivacy.setSecureVerified(value);
            widget.store.setScreenPrivacyEnabled(value);
            if(mounted)setState((){});
          }catch(e,stack){
            await LocalDiagnostics.record(e,stack);
            if(mounted){
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content:Text(
                    'Screen privacy was not changed because Android could not confirm the secure-window setting.',
                  ),
                ),
              );
            }
          }
        },
      ),
      if(widget.store.pinEnabled)FutureBuilder<bool>(
        future:SecureAuth.biometricEnabled(),
        builder:(context,snapshot)=>SwitchListTile(
          secondary:const Icon(Icons.fingerprint),
          title:const Text('Biometric unlock'),
          subtitle:const Text('Optional. Your PIN always remains available as the fallback.'),
          value:snapshot.data??false,
          onChanged:(value)async{
            if(!await _reauthenticateSecurityChange())return;
            if(value&&!await SecureAuth.biometricAvailable()){
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Biometric unlock is not available on this device.')),
              );
              return;
            }
            try{
              await SecureAuth.setBiometricEnabled(value);
              if(mounted)setState((){});
            }catch(e,stack){
              await LocalDiagnostics.record(e,stack);
              if(mounted){
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content:Text(
                      'Biometric unlock was not changed because secure storage could not confirm the update.',
                    ),
                  ),
                );
                setState((){});
              }
            }
          },
        ),
      ),
      if(widget.store.pinEnabled)DropdownButtonFormField<int>(
        value:widget.store.lockTimeoutSeconds,
        decoration:const InputDecoration(labelText:'Lock again'),
        items:const[
          DropdownMenuItem(value:0,child:Text('Immediately when backgrounded')),
          DropdownMenuItem(value:60,child:Text('After 1 minute')),
          DropdownMenuItem(value:300,child:Text('After 5 minutes')),
          DropdownMenuItem(value:-1,child:Text('When app is closed')),
        ],
        onChanged:(v){if(v!=null){widget.store.setLockTimeoutSeconds(v);if(mounted)setState((){});}},
      ),
      if(widget.store.pinEnabled)TextButton(
        onPressed:_actionRunning('security-disable-pin')?null:disablePin,
        child:Text(
          _actionRunning('security-disable-pin')?'Working…':'Turn PIN off',
        ),
      ),
    ]));
  }

Future<int?> _customAutomaticBackupDays() async {
    final controller=TextEditingController(
      text:widget.store.automaticBackupDays>0
        ?widget.store.automaticBackupDays.toString()
        :'30',
    );
    String? errorText;
    final result=await showDialog<int>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(dialogContext,setDialogState)=>AlertDialog(
          title:const Text('Custom automatic backup frequency'),
          content:TextField(
            controller:controller,
            autofocus:true,
            keyboardType:TextInputType.number,
            decoration:InputDecoration(
              labelText:'Days',
              helperText:'Choose between 1 and 3650 days.',
              errorText:errorText,
            ),
          ),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('Cancel'),
            ),
            FilledButton(
              onPressed:(){
                final days=int.tryParse(controller.text.trim());
                if(days==null||days<1||days>3650){
                  setDialogState(
                    ()=>errorText='Enter a whole number from 1 to 3650.',
                  );
                  return;
                }
                Navigator.pop(dialogContext,days);
              },
              child:const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _createRecoveryBackupImpl() async {
    final passphrase=await _transferPassphrase(confirm:true);
    if(passphrase==null)return;
    final uri=await BackupService.exportRecoveryBackup(widget.store,passphrase);
    if(context.mounted&&uri!=null){
      setState((){});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Recovery Backup created. Keep its passphrase somewhere safe.')),
      );
    }
  }

  String _safetyBackupSize(int bytes) {
    if(bytes<1024)return '$bytes B';
    if(bytes<1024*1024)return '${(bytes/1024).toStringAsFixed(1)} KB';
    return '${(bytes/(1024*1024)).toStringAsFixed(1)} MB';
  }

  String _safetyBackupReason(String reason) =>
      reason.replaceAll('-', ' ');

  Future<void> _restoreSafetyBackupImpl(SafetyBackupEntry entry) async {
    final checked=await BackupService.verifySafetyBackup(widget.store,entry);
    if(!checked.verified){
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:Text('Safety Backup failed verification and cannot be restored.'),
          ),
        );
      }
      return;
    }

    BackupPreview preview;
    try{
      preview=BackupService.inspectBackup(widget.store,checked.path);
    }catch(e){
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text('Safety Backup could not be previewed: $e')),
        );
      }
      return;
    }

    if(!mounted)return;
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Restore Safety Backup?'),
        content:SizedBox(
          width:560,
          child:SingleChildScrollView(
            child:Text(
              'Stored reason: ${_safetyBackupReason(checked.reason)}\n'
              'File size: ${_safetyBackupSize(checked.sizeBytes)}\n\n'
              '${_restorePreviewText(preview)}\n\n'
              'A new verified Safety Backup of the current data will be created '
              'before this restore starts.',
            ),
          ),
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext,false),
            child:const Text('Cancel'),
          ),
          FilledButton(
            onPressed:()=>Navigator.pop(dialogContext,true),
            child:const Text('Restore'),
          ),
        ],
      ),
    );
    if(ok!=true)return;

    final rollback=await BackupService.createSafetyBackup(
      widget.store,
      reason:'before-safety-restore',
    );
    try{
      widget.store.restoreFromBackup(checked.path);
      widget.store.refreshFinancialSnapshot();
      final integrity=widget.store.verifyIntegrity();
      if(integrity!='ok'){
        throw StateError('Restored database failed verification: $integrity');
      }
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      var recovered=false;
      try{
        widget.store.restoreFromBackup(rollback.path);
        widget.store.refreshFinancialSnapshot();
        recovered=widget.store.verifyIntegrity()=='ok';
      }catch(rollbackError,rollbackStack){
        await LocalDiagnostics.record(rollbackError,rollbackStack);
      }
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:Text(
              recovered
                ?'Safety Backup restore failed. The previous verified state was restored.'
                :'Safety Backup restore failed and rollback could not be verified. '
                 'Do not reset or overwrite the database.',
            ),
          ),
        );
      }
      return;
    }

    widget.onChanged();
    widget.onAppSettingsChanged();
    if(mounted){
      setState((){});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Safety Backup restored and verified.')),
      );
    }
  }

  Future<void> _deleteSafetyBackupEntryImpl(SafetyBackupEntry entry) async {
    if(!mounted)return;
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Delete Safety Backup?'),
        content:Text(
          'Delete the ${_safetyBackupReason(entry.reason)} backup from '
          '${_dateText(entry.modified)} at ${_timeText(entry.modified)}? '
          'This cannot be undone.',
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext,false),
            child:const Text('Cancel'),
          ),
          FilledButton(
            onPressed:()=>Navigator.pop(dialogContext,true),
            child:const Text('Delete'),
          ),
        ],
      ),
    );
    if(ok!=true)return;
    await BackupService.deleteSafetyBackup(entry);
    if(mounted){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Safety Backup deleted.')),
      );
    }
  }

  Future<void> _showSafetyBackupManager() async {
    final entries=await BackupService.listSafetyBackups(widget.store);
    final totalBytes=entries.fold<int>(
      0,
      (sum,entry)=>sum+entry.sizeBytes,
    );
    if(!mounted)return;
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Safety Backups'),
        content:Column(
          mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.start,
          children:[
            Text(
              '${entries.length} backup${entries.length==1?'':'s'} • '
              '${_safetyBackupSize(totalBytes)} total',
              style:Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height:10),
            SizedBox(
          width:620,
          child:ConstrainedBox(
            constraints:BoxConstraints(
              maxHeight:MediaQuery.sizeOf(dialogContext).height*0.68,
            ),
            child:entries.isEmpty
              ?const Center(
                  child:Padding(
                    padding:EdgeInsets.all(24),
                    child:Text('No Safety Backups are stored yet.'),
                  ),
                )
              :ListView.separated(
                  shrinkWrap:true,
                  itemCount:entries.length,
                  separatorBuilder:(_,__)=>const Divider(height:18),
                  itemBuilder:(itemContext,index){
                    final entry=entries[index];
                    return Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      children:[
                        Row(
                          children:[
                            Icon(
                              entry.verified
                                ?Icons.verified_user_outlined
                                :Icons.warning_amber_rounded,
                            ),
                            const SizedBox(width:8),
                            Expanded(
                              child:Text(
                                _safetyBackupReason(entry.reason),
                                style:const TextStyle(fontWeight:FontWeight.w800),
                              ),
                            ),
                            Text(entry.verified?'Verified':'Failed verification'),
                          ],
                        ),
                        const SizedBox(height:4),
                        Text(
                          '${_dateText(entry.modified)} at ${_timeText(entry.modified)}'
                          ' • ${_safetyBackupSize(entry.sizeBytes)}',
                        ),
                        if(!entry.verified)Padding(
                          padding:const EdgeInsets.only(top:4),
                          child:Text(
                            entry.verificationError??'Verification failed.',
                            style:TextStyle(
                              color:Theme.of(itemContext).colorScheme.error,
                              fontSize:11,
                            ),
                          ),
                        ),
                        const SizedBox(height:8),
                        Wrap(
                          spacing:8,
                          runSpacing:8,
                          children:[
                            FilledButton.tonalIcon(
                              onPressed:entry.verified
                                ?(){
                                    Navigator.pop(dialogContext);
                                    _restoreSafetyBackup(entry);
                                  }
                                :null,
                              icon:const Icon(Icons.preview_outlined),
                              label:const Text('Preview & restore'),
                            ),
                            TextButton.icon(
                              onPressed:()async{
                                Navigator.pop(dialogContext);
                                await _deleteSafetyBackupEntry(entry);
                                if(mounted)await _showSafetyBackupManager();
                              },
                              icon:const Icon(Icons.delete_outline),
                              label:const Text('Delete'),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
          ),
            ),
          ],
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext),
            child:const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBackupSettings() async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final automaticDays=widget.store.automaticBackupDays;
    final lastAuto=widget.store.lastAutomaticBackupAt;
    final lastRecovery=widget.store.lastBackupAt;
    final syncEngine=SyncEngine(widget.store);
    final syncPeers=syncEngine.peers();
    final trustedPeerCount=syncPeers.where((peer)=>peer.trusted).length;
    String shortFingerprint(String value){
      if(value.length<=16)return value;
      return '${value.substring(0,8)}…${value.substring(value.length-8)}';
    }

    await _showSettingsSection('Backup & sync',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(
        leading:const Icon(Icons.wifi_off_rounded),
        title:const Text('Home Wi-Fi sync'),
        subtitle:Text(
          syncPeers.isEmpty
            ?'Not enabled in this build. The conflict-safe sync engine is prepared, but no network permission is requested until secure local transport is integrated.'
            :'${syncPeers.length} paired device record${syncPeers.length==1?'':'s'} • $trustedPeerCount trusted. Network transport remains off in this build.',
        ),
        trailing:const Chip(label:Text('OFF')),
      ),
      if(syncPeers.isNotEmpty)...[
        for(final peer in syncPeers)Card(
          child:ListTile(
            leading:Icon(
              peer.trusted
                ?Icons.devices_other_rounded
                :Icons.link_off_rounded,
            ),
            title:Text(peer.displayName),
            subtitle:Text(<String>[
              peer.trusted?'Trusted':'Forgotten',
              'Fingerprint ${shortFingerprint(peer.identityFingerprint)}',
              if(peer.pendingChanges>0)
                '${peer.pendingChanges} pending change${peer.pendingChanges==1?'':'s'}',
              if(peer.lastSuccessAt!=null)
                'Last sync ${_dateText(peer.lastSuccessAt!)} ${_timeText(peer.lastSuccessAt!)}',
              if(peer.lastAttemptAt!=null&&peer.lastSuccessAt==null)
                'Last attempt ${_dateText(peer.lastAttemptAt!)} ${_timeText(peer.lastAttemptAt!)}',
              if(peer.lastError!=null&&peer.lastError!.trim().isNotEmpty)
                peer.lastError!,
            ].join(' • ')),
            isThreeLine:true,
            trailing:peer.trusted
              ?TextButton(
                  onPressed:()async{
                    final forget=await showDialog<bool>(
                      context:context,
                      builder:(dialogContext)=>AlertDialog(
                        title:Text('Forget ${peer.displayName}?'),
                        content:const Text(
                          'This device will no longer be trusted for Money Calendar sync. '
                          'A full re-pair will be required before it can sync again.',
                        ),
                        actions:[
                          TextButton(
                            onPressed:()=>Navigator.pop(dialogContext,false),
                            child:const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed:()=>Navigator.pop(dialogContext,true),
                            child:const Text('Forget device'),
                          ),
                        ],
                      ),
                    );
                    if(forget!=true)return;
                    syncEngine.forgetPeer(peer.actorId);
                    if(mounted){
                      Navigator.of(context).pop();
                      setState((){});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content:Text('${peer.displayName} was forgotten.')),
                      );
                    }
                  },
                  child:const Text('Forget'),
                )
              :const Chip(label:Text('Revoked')),
          ),
        ),
        if(syncPeers.any((peer)=>peer.trusted))
          SizedBox(
            width:double.infinity,
            child:OutlinedButton.icon(
              onPressed:(){
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content:Text(
                      'Sync transport is not enabled yet. Pairing and conflict-safe state are ready; the reviewed local-network session is still pending.',
                    ),
                  ),
                );
              },
              icon:const Icon(Icons.sync_rounded),
              label:const Text('Sync now'),
            ),
          ),
      ],
      const Divider(height:24),
      SwitchListTile(
        secondary:const Icon(Icons.shield_outlined),
        title:const Text('Automatic Safety Backup'),
        subtitle:Text(
          automaticDays<=0
            ?'Off by default. Safety Backups stay inside this installation.'
            :'Runs after the app is usable when due • every $automaticDays day${automaticDays==1?'':'s'}',
        ),
        value:automaticDays>0,
        onChanged:(enabled){
          widget.store.setAutomaticBackupDays(enabled?30:0);
          if(mounted)setState((){});
        },
      ),
      if(automaticDays>0)DropdownButtonFormField<int>(
        value:const [1,7,14,30,60,90].contains(automaticDays)?automaticDays:-1,
        decoration:const InputDecoration(labelText:'Automatic Safety Backup frequency'),
        items:const[
          DropdownMenuItem(value:1,child:Text('Daily')),
          DropdownMenuItem(value:7,child:Text('Every 7 days')),
          DropdownMenuItem(value:14,child:Text('Every 14 days')),
          DropdownMenuItem(value:30,child:Text('Every 30 days')),
          DropdownMenuItem(value:60,child:Text('Every 60 days')),
          DropdownMenuItem(value:90,child:Text('Every 90 days')),
          DropdownMenuItem(value:-1,child:Text('Custom…')),
        ],
        onChanged:(value)async{
          if(value==null)return;
          if(value==-1){
            final custom=await _customAutomaticBackupDays();
            if(custom==null)return;
            widget.store.setAutomaticBackupDays(custom);
          }else{
            widget.store.setAutomaticBackupDays(value);
          }
          if(mounted)setState((){});
        },
      ),
      const SizedBox(height:10),
      Card(child:ListTile(
        leading:const Icon(Icons.restore_outlined),
        title:const Text('Safety Backup'),
        subtitle:Text(
          lastAuto==null
            ?'No automatic Safety Backup yet. Verified automatic and pre-destructive backups use generational retention; manual Safety Backups stay until you delete them.'
            :'Last automatic Safety Backup ${_dateText(lastAuto)} at ${_timeText(lastAuto)}',
        ),
        trailing:Text(
          automaticDays<=0?'Manual only':'Protected',
          style:TextStyle(color:colors.positive,fontWeight:FontWeight.w800),
        ),
      )),
      SizedBox(
        width:double.infinity,
        child:OutlinedButton.icon(
          onPressed:()async{
            await BackupService.createSafetyBackup(widget.store,reason:'manual-safety');
            if(mounted){
              setState((){});
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Safety Backup created inside this installation.')),
              );
            }
          },
          icon:const Icon(Icons.shield_outlined),
          label:const Text('Create Safety Backup now'),
        ),
      ),
      SizedBox(
        width:double.infinity,
        child:TextButton.icon(
          onPressed:_showSafetyBackupManager,
          icon:const Icon(Icons.history_rounded),
          label:const Text('Manage Safety Backups'),
        ),
      ),
      const Divider(height:26),
      Card(child:ListTile(
        leading:const Icon(Icons.lock_reset),
        title:const Text('Recovery Backup'),
        subtitle:Text(
          lastRecovery==null
            ?'Passphrase protected. Use this after uninstall/reinstall or on another device.'
            :'Last Recovery Backup ${_dateText(lastRecovery)} at ${_timeText(lastRecovery)}',
        ),
      )),
      SizedBox(
        width:double.infinity,
        child:FilledButton.icon(
          onPressed:_actionRunning('recovery-export')
            ?null
            :_createRecoveryBackup,
          icon:const Icon(Icons.save_alt),
          label:Text(
            _actionRunning('recovery-export')
              ?'Creating Recovery Backup…'
              :'Create Recovery Backup',
          ),
        ),
      ),
      ListTile(
        leading:const Icon(Icons.restore_page_outlined),
        title:const Text('Restore Recovery Backup'),
        subtitle:const Text('Inspect the encrypted backup before replacing current financial data.'),
        trailing:const Icon(Icons.chevron_right),
        onTap:_actionRunning('recovery-restore')?null:restore,
      ),
    ]));
  }

  Future<void> _installDownloadedUpdate() =>
      _runOnceVoid('install-update',()async {
          final file=await FilePicker.pickFile(
            type:FileType.custom,
            allowedExtensions:const ['apk'],
          );
          final path=file?.path;
          if(path==null)return;
          try{
            final verified=await ApkUpdateVerifier.verify(path);
            if(!context.mounted)return;
            final ok=await showDialog<bool>(
              context:context,
              builder:(dialogContext)=>AlertDialog(
                title:Text('Install Money Calendar ${verified.versionName}?'),
                content:SizedBox(
                  width:560,
                  child:SingleChildScrollView(
                    child:Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      mainAxisSize:MainAxisSize.min,
                      children:[
                        Text(
                          'Current: $appDisplayVersion (build $androidBuildCode)\n'
                          'Candidate: ${verified.versionName} (build ${verified.versionCode})',
                        ),
                        const SizedBox(height:12),
                        const Text(
                          'Signer verified against this installed Money Calendar identity.',
                          style:TextStyle(fontWeight:FontWeight.w700),
                        ),
                        const SizedBox(height:8),
                        const Text('Signer SHA-256'),
                        SelectableText(verified.signingSha256),
                        const SizedBox(height:8),
                        const Text('APK SHA-256'),
                        SelectableText(verified.apkSha256),
                        const SizedBox(height:12),
                        const Text(
                          'A verified Safety Backup will be created before Android opens the installer. '
                          'On the next launch, Money Calendar validates the encrypted database and migrations before the startup is marked successful.',
                        ),
                      ],
                    ),
                  ),
                ),
                actions:[
                  TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
                  FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Verify & install')),
                ],
              ),
            );
            if(ok!=true)return;
            await BackupService.createSafetyBackup(widget.store,reason:'before-update');
            await ApkUpdateVerifier.install(verified);
          }catch(e,stack){
            await LocalDiagnostics.record(e,stack);
            if(context.mounted){
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Update rejected: the APK identity or version could not be verified.')),
              );
            }
          }
        
      });

  Future<void> _showUpdates() async {
    await _showSettingsSection('Updates',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(
        leading:const Icon(Icons.verified_outlined),
        title:Text('Money Calendar $appDisplayVersion'),
        subtitle:const Text('Private Android development build.'),
      ),
      DropdownButtonFormField<String>(
        value:widget.store.updateChannel,
        decoration:const InputDecoration(labelText:'Update channel'),
        items:const[
          DropdownMenuItem(value:'stable',child:Text('Stable')),
          DropdownMenuItem(value:'test',child:Text('Test / review builds')),
        ],
        onChanged:(v){if(v!=null){widget.store.setUpdateChannel(v);if(mounted)setState((){});}},
      ),
      const SizedBox(height:8),
      ListTile(
        leading:const Icon(Icons.travel_explore),
        title:const Text('Check GitHub for a newer version'),
        subtitle:const Text('Opens the private GitHub build page in your browser.'),
        trailing:const Icon(Icons.open_in_new),
        onTap:openGithubUpdates,
      ),
      ListTile(
        leading:const Icon(Icons.install_mobile),
        title:Text(
          _actionRunning('install-update')
            ?'Verifying update…'
            :'Install downloaded Android update',
        ),
        subtitle:const Text('Verifies Money Calendar package, signer and version before opening the APK.'),
        onTap:_actionRunning('install-update')?null:_installDownloadedUpdate,
      ),
    ]));
  }

  Future<void> _exportPlaintextCsvReport() async {
    final confirmed=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Export readable financial data?'),
        content:const Text(
          'CSV is a plaintext report, not an encrypted Money Calendar backup. '
          'It can contain balances, recurring-payment names and amounts, debt names and amounts, '
          'and other readable financial information. Anyone with access to the saved file may be able to read it.\n\n'
          'Use a Recovery Backup instead when you need an encrypted copy for reinstall or device transfer.',
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext,false),
            child:const Text('Cancel'),
          ),
          FilledButton(
            onPressed:()=>Navigator.pop(dialogContext,true),
            child:const Text('Export plaintext CSV'),
          ),
        ],
      ),
    );
    if(confirmed!=true)return;

    final uri=await BackupService.exportCsvReport(widget.store);
    if(context.mounted&&uri!=null){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Plaintext CSV report saved.')),
      );
    }
  }
  Future<void> _showDataHistory() async {
    await _showSettingsSection('Data & history',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(
        leading:const Icon(Icons.verified_user_outlined),
        title:const Text('Verify data'),
        subtitle:const Text('Run SQLite integrity and relationship checks without changing your data'),
        trailing:const Icon(Icons.chevron_right),
        onTap:(){
          final result=widget.store.verifyIntegrity();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result=='ok'?'Database check passed':'Database check: ${result}')));
        },
      ),
      ListTile(
        leading:const Icon(Icons.table_view_outlined),
        title:const Text('Export plaintext CSV report'),
        subtitle:const Text(
          'Readable, unencrypted financial data. Not a backup format.',
        ),
        onTap:_exportPlaintextCsvReport,
      ),
      ListTile(
        leading:const Icon(Icons.file_open),
        title:const Text('Import original Excel workbook'),
        subtitle:const Text('Parses locally in the background, validates the workbook and shows a preview before any database write.'),
        onTap:widget.onImport,
      ),
      ListTile(
        leading:const Icon(Icons.history),
        title:const Text('Change history'),
        subtitle:Text('${widget.store.recentAudit(limit:100).length} recent recorded changes'),
        onTap:()async{
          final rows=widget.store.recentAudit(limit:100);
          await showDialog<void>(context:context,builder:(d)=>AlertDialog(
            title:const Text('Recent changes'),
            content:SizedBox(width:500,child:ListView(shrinkWrap:true,children:[
              if(rows.isEmpty)const Text('No recorded changes yet.'),
              for(final r in rows)ListTile(
                dense:true,
                title:Text('${r['action']} • ${r['entity_type']}'),
                subtitle:Text('${r['created_at']}  ${r['details']??''}'),
              ),
            ])),
            actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Close'))],
          ));
        },
      ),
      ListTile(
        leading:const Icon(Icons.delete_sweep_outlined,color:Colors.red),
        title:const Text('Reset financial data'),
        subtitle:const Text('Creates a safety backup first.'),
        onTap:resetData,
      ),
    ]));
  }

  Future<void> _showConnectedBanking() async {
    final states=widget.store.bankConnectionStates();
    final needsAction=states.any((state)=>
      state.status=='expiring_soon'||
      state.status=='reauth_required'||
      state.status=='expired'||
      state.status=='error'
    );

    await _showSettingsSection(
      'Connected banking',
      Column(mainAxisSize:MainAxisSize.min,children:[
        const ListTile(
          contentPadding:EdgeInsets.zero,
          leading:Icon(Icons.info_outline),
          title:Text('Read-only banking status'),
          subtitle:Text(
            'Booked transactions become actuals. Pending transactions stay temporary, '
            'and only verified booked balances can correct Money Calendar automatically.',
          ),
          isThreeLine:true,
        ),
        for(final state in states)ListTile(
          contentPadding:EdgeInsets.zero,
          leading:Icon(
            state.status=='active'
              ?Icons.account_balance_rounded
              :state.status=='disconnected'
                ?Icons.link_off_rounded
                :Icons.warning_amber_rounded,
          ),
          title:Text(state.providerKey=='moneyhub'?'Moneyhub':state.providerKey),
          subtitle:Text([
            bankConnectionStatusLabel(state.status),
            if(state.lastSuccessfulSyncAt!=null)
              'Last sync ${_dateText(state.lastSuccessfulSyncAt!)} ${_timeText(state.lastSuccessfulSyncAt!)}',
            if(state.consentExpiresAt!=null)
              'Consent until ${_dateText(state.consentExpiresAt!)}',
          ].join(' • ')),
          isThreeLine:state.lastSuccessfulSyncAt!=null||state.consentExpiresAt!=null,
        ),
        if(needsAction)const Padding(
          padding:EdgeInsets.only(top:8),
          child:ListTile(
            contentPadding:EdgeInsets.zero,
            leading:Icon(Icons.security_update_warning_outlined),
            title:Text('Bank action may be required'),
            subtitle:Text(
              'Live reconnect controls will appear when the secure provider connection is enabled. '
              'Your local financial history stays available in the meantime.',
            ),
            isThreeLine:true,
          ),
        ),
      ]),
    );
  }

  Future<void> _showHelpAbout() async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final health=widget.store.verifyIntegrity();
    final sizeMb=widget.store.databaseSizeBytes/(1024*1024);
    await _showSettingsSection('Help, diagnostics & about',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(leading:Icon(Icons.help_outline),title:Text('Offline help'),onTap:showHelp),
      ListTile(
        leading:const Icon(Icons.school_outlined),
        title:const Text('Replay tutorial'),
        subtitle:const Text('Interactive demo data only — nothing is saved to your finances.'),
        onTap:()async{
          await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(builder:(_)=>const TutorialFlow()),
          );
        },
      ),
      ListTile(
        leading:Icon(health=='ok'?Icons.favorite:Icons.warning_amber_rounded,color:health=='ok'?colors.positive:colors.negative),
        title:Text('App health'),
        subtitle:Text(health=='ok'?'Everything looks good':'Database check needs attention: ${health}'),
        trailing:Text(health=='ok'?'Good':'Check',style:TextStyle(color:health=='ok'?colors.positive:colors.negative,fontWeight:FontWeight.w800)),
      ),
      ListTile(
        leading:Icon(Icons.description_outlined),
        title:Text('Export diagnostic report'),
        subtitle:Text('Technical information only — no financial values, names, PINs or encryption keys'),
        trailing:Icon(Icons.chevron_right),
        onTap:()async{await BackupService.exportDiagnosticReport(widget.store);},
      ),
      ListTile(
        leading:Icon(Icons.storage_outlined),
        title:Text('Technical information'),
        subtitle:Text('Database ${sizeMb.toStringAsFixed(2)} MB • Last startup ${widget.store.lastSuccessfulStartup==null?'unknown':'${_dateText(widget.store.lastSuccessfulStartup!)} ${_timeText(widget.store.lastSuccessfulStartup!)}'}'),
      ),
      ListTile(leading:Icon(Icons.folder_outlined),title:Text('Database location'),subtitle:SelectableText(widget.store.path)),
      ListTile(
        leading:Icon(Icons.wifi_off),
        title:Text('Local-first'),
        subtitle:Text('Core financial data remains on-device. Optional online modules are explicit opt-in; this build has no bank/cloud sync enabled and no analytics, ads or telemetry.'),
      ),
      ListTile(
        leading:Icon(Icons.info_outline),
        title:Text('Money Calendar $appDisplayVersion'),
        subtitle:Text('Android • private local-first build'),
      ),
    ]));
  }


  @override Widget build(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final statusRadius=layout.id==0?18.0:(layout.radius+2).clamp(4.0,30.0).toDouble();
    final statusIconRadius=layout.id==0?14.0:(layout.buttonRadius+1).clamp(3.0,24.0).toDouble();

    final automaticDays=widget.store.automaticBackupDays;
    final lastAutomatic=widget.store.lastAutomaticBackupAt;
    final backupDue=automaticDays>0&&
        (lastAutomatic==null||DateTime.now().difference(lastAutomatic).inDays>=automaticDays);
    final backupLabel=automaticDays<=0
      ?'Automatic Safety Backup off • Recovery Backup available'
      :lastAutomatic==null
        ?'Automatic Safety Backup enabled • no backup yet'
        :'Last Safety Backup ${DateTime.now().difference(lastAutomatic).inDays}d ago • every $automaticDays days';
    final appearance='${widget.store.themeMode[0].toUpperCase()}${widget.store.themeMode.substring(1)} • Brightness ${widget.store.brightnessLevel} • ${widget.store.textSize} text • ${widget.store.currencySymbol}';
    final calendar='Daily totals • Low balance ${_money(widget.store.lowBalanceThresholdCents)} • ${_regionLabel(widget.store.region)}';
    final security='${widget.store.pinEnabled?'PIN on':'PIN off'} • ${widget.store.screenPrivacyEnabled?'Screen privacy':'Screen privacy off'}';
    final updates='$appDisplayVersion • Android • ${widget.store.updateChannel=='test'?'Test channel':'Stable channel'}';
    final bankStates=widget.store.bankConnectionStates();
    final bankNeedsAction=bankStates.any((state)=>
      state.status=='expiring_soon'||
      state.status=='reauth_required'||
      state.status=='expired'||
      state.status=='error'
    );
    final bankStatus=bankStates.isEmpty
      ?''
      :bankStates.length==1
        ?'${bankStates.single.providerKey=='moneyhub'?'Moneyhub':bankStates.single.providerKey} • ${bankConnectionStatusLabel(bankStates.single.status)}'
        :'${bankStates.length} saved connections • ${bankNeedsAction?'Action required':'Status available'}';

    return ListView(padding:EdgeInsets.fromLTRB(12,12,12,20),children:[
      Text('Settings',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w900)),
      SizedBox(height:4),
      Text('Manage your app, keep your data safe and make Money Calendar work for you.',style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:Theme.of(context).colorScheme.onSurface.withValues(alpha:0.70))),
      SizedBox(height:12),
      Container(
        padding:EdgeInsets.all(14),
        decoration:BoxDecoration(
          color:Theme.of(context).colorScheme.surface,
          borderRadius:BorderRadius.circular(statusRadius),
          border:Border.all(color:Theme.of(context).dividerColor),
        ),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Container(
              width:46,height:46,
              decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:0.12),borderRadius:BorderRadius.circular(statusIconRadius)),
              child:Icon(Icons.settings_suggest_rounded,color:Theme.of(context).colorScheme.primary),
            ),
            SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Private and local-first by design.',style:TextStyle(fontWeight:FontWeight.w800)),
              Text('Key status at a glance',style:TextStyle(fontSize:11,color:colors.muted)),
            ])),
          ]),
          SizedBox(height:12),
          Wrap(spacing:8,runSpacing:8,children:[
            Chip(avatar:Icon(Icons.lock,size:15),label:Text('Encrypted')),
            Chip(avatar:Icon(widget.store.pinEnabled?Icons.dialpad:Icons.lock_open,size:15),label:Text(widget.store.pinEnabled?'PIN on':'PIN off')),
            Chip(avatar:Icon(backupDue?Icons.warning_amber_rounded:Icons.cloud_done_outlined,size:15),label:Text(automaticDays<=0?'Auto backup off':lastAutomatic==null?'Auto backup due':'Safety ${DateTime.now().difference(lastAutomatic).inDays}d ago')),
          ]),
        ]),
      ),
      SizedBox(height:12),
      _settingsButton(Icons.palette_outlined,'Appearance & display',appearance,_showAppearance),
      _settingsButton(Icons.calendar_month_outlined,'Calendar & planning',calendar,_showCalendarSettings),
      _settingsButton(Icons.security_outlined,'Security & privacy',security,_showSecuritySettings),
      if(bankStates.isNotEmpty)
        _settingsButton(
          Icons.account_balance_outlined,
          'Connected banking',
          bankStatus,
          _showConnectedBanking,
          trailing:bankNeedsAction
            ?Icon(Icons.warning_amber_rounded,color:colors.negative)
            :null,
        ),
      _settingsButton(
        Icons.cloud_upload_outlined,'Backup & sync',backupLabel,_showBackupSettings,
        trailing:backupDue?Icon(Icons.warning_amber_rounded,color:colors.negative):null,
      ),
      _settingsButton(Icons.system_update_alt,'Updates',updates,_showUpdates),
      _settingsButton(Icons.storage_rounded,'Data & history','Import • Export • History • Verify data',_showDataHistory),
      _settingsButton(Icons.help_outline,'Help, diagnostics & about','Help • App health • Technical info',_showHelpAbout),
    ]);
  }
}

String _regionLabel(String r)=>r=='scotland'?'Scotland':r=='northern_ireland'?'Northern Ireland':'England & Wales';
String _timeText(DateTime d)=>'${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

String _money(int? cents) => formatMoneyDisplay(
  cents,
  currencySymbol:_currencySymbol,
);

Color _moneyColor(
  int? cents, {
  Color? zeroColor,
  Color? positiveColor,
  Color? negativeColor,
}) {
  if(cents==null||cents==0)return zeroColor??Colors.black87;
  return cents<0?(negativeColor??Colors.red):(positiveColor??Colors.green.shade700);
}

Text _moneyValue(
  BuildContext context,
  int? cents, {
  TextStyle? style,
  bool positiveGreen=false,
  Color? zeroColor,
}) {
  final scheme=Theme.of(context).colorScheme;
  return Text(
    _money(cents),
    style:(style??DefaultTextStyle.of(context).style).copyWith(
      color:_moneyColor(
        cents,
        zeroColor:zeroColor??scheme.onSurface,
        positiveColor:positiveGreen?scheme.tertiary:(style?.color??DefaultTextStyle.of(context).style.color),
        negativeColor:scheme.error,
      ),
    ),
  );
}

String _monthName(DateTime d) {
  const names = ['January','February','March','April','May','June','July','August','September','October','November','December'];
  return '${names[d.month - 1]} ${d.year}';
}


String _dateText(DateTime d) {
  final dd=d.day.toString().padLeft(2,'0'), mm=d.month.toString().padLeft(2,'0'), yyyy=d.year.toString();
  if(_displayDateFormat=='MM/DD/YYYY') return '$mm/$dd/$yyyy';
  if(_displayDateFormat=='YYYY-MM-DD') return '$yyyy-$mm-$dd';
  return '$dd/$mm/$yyyy';
}
String _frequencyText(RecurringPayment r) {
  if(r.frequency=='monthly') return 'Monthly • day ${r.dueDay ?? 1}';
  if(r.frequency=='custom'||r.frequency=='other') return 'Every ${r.customEvery ?? 1} ${r.customUnit ?? 'days'}';
  const labels={'weekly':'Weekly','every_2_weeks':'Every 2 weeks','every_4_weeks':'Every 4 weeks','quarterly':'Quarterly','yearly':'Yearly'};
  return labels[r.frequency] ?? r.frequency.replaceAll('_',' ');
}


String _debtFrequencyText(String f) {
  const labels={'weekly':'Weekly','every_2_weeks':'Every 2 weeks','monthly':'Monthly','every_4_weeks':'Every 4 weeks','quarterly':'Quarterly','yearly':'Yearly'};
  return labels[f] ?? f.replaceAll('_',' ');
}

String _payoffDuration(DateTime target) {
  final today=DateTime.now();
  final days = DateTime(target.year,target.month,target.day).difference(DateTime(today.year,today.month,today.day)).inDays;
  if(days <= 0) return 'Paid off';
  if(days < 14) return '${days} days';
  if(days < 60) return '${(days/7).ceil()} weeks';
  if(days < 730) return '${(days/30.44).ceil()} months';
  final years=days~/365;
  final months=((days%365)/30.44).round();
  return months==0?'${years} years':'${years} years ${months} months';
}