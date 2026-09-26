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
  Future<String?> _transferPassphrase({required bool confirm}) async {
    final a=TextEditingController(),b=TextEditingController();
    final result=await showDialog<String>(context:context,builder:(context)=>AlertDialog(
      title:Text(confirm?'Protect Recovery Backup':'Recovery Backup passphrase'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(confirm
          ? 'Use a passphrase of at least 8 characters. You will need the same passphrase on the reinstall or another device.'
          : 'Enter the passphrase used when this transfer file was created.'),
        const SizedBox(height:12),
        TextField(controller:a,obscureText:true,decoration:const InputDecoration(labelText:'Passphrase')),
        if(confirm)TextField(controller:b,obscureText:true,decoration:const InputDecoration(labelText:'Confirm passphrase')),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:(){
          final value=a.text;
          if(value.length<8)return;
          if(confirm&&value!=b.text)return;
          Navigator.pop(context,value);
        },child:Text(confirm?'Create':'Unlock'))
      ],
    ));
    a.dispose();b.dispose();
    return result;
  }

  Future<void> setPin() async {
    final a=TextEditingController(),b=TextEditingController();
    final p=await showDialog<String>(context:context,builder:(context)=>AlertDialog(
      title:Text(widget.store.pinEnabled?'Change PIN':'Set 4 or 6 digit PIN'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:a,obscureText:true,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'New PIN')),
        TextField(controller:b,obscureText:true,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'Confirm PIN')),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:(){
          final x=a.text.trim(),y=b.text.trim();
          if(x==y&&(x.length==4||x.length==6)&&RegExp(r'^\d+$').hasMatch(x))Navigator.pop(context,x);
        },child:const Text('Save'))
      ]
    ));
    if(p!=null){
      final salt=PinSecurity.newSalt();
      final hash=await PinSecurity.hashPin(p,salt);
      try{
        await SecureAuth.saveVerifier(hash,salt,PinSecurity.currentAlgorithm);
      }catch(e){
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Secure storage is unavailable: $e')));
        return;
      }
      widget.store.setPinEnabled();
      if(mounted){setState((){});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('PIN saved securely')));}
    }
  }

  Future<void> disablePin() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Turn PIN off?'),content:const Text('The app will open without asking for a PIN.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Turn off'))],
    ));
    if(ok==true){await SecureAuth.clearVerifier();widget.store.clearPin();if(mounted)setState((){});}
  }

  Future<void> restore({bool asSync=false}) async {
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
    final bankingNotice=preview.bankingAccounts<=0
      ?''
      :'\nBank-linked accounts: ${preview.bankingAccounts}\n'
        'Bank access and consent are never restored from backup. '
        'These accounts will return as manual accounts until banking is connected again.\n';
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Restore backup?'),
      content:Text('Modified: ${_dateText(preview.modified)}\nRecurring payments: ${preview.recurring}\nBalance checks: ${preview.balances}\nDebts: ${preview.debts}\nRepayments: ${preview.repayments}$bankingNotice\nA safety backup of the current data will be created first.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Restore'))],
    ));
    if(ok!=true)return;
    final safety=await BackupService.createSafetyBackup(widget.store,reason:'before-restore');
    try{
      widget.store.restoreFromBackup(path,passphrase:passphrase);
    }catch(e){
      try{widget.store.restoreFromBackup(safety.path);}catch(_){}
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Restore failed; previous data was recovered. $e')));return;
    }
    if(asSync)widget.store.setLastSync(DateTime.now(),'Imported transfer file');
    widget.onChanged();widget.onAppSettingsChanged();
    if(mounted){setState((){});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Recovery Backup restored.')));}
  }

  Future<void> resetData() async {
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
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text(title),
        content:SizedBox(
          width:560,
          child:ConstrainedBox(
            constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(dialogContext).height*0.68),
            child:SingleChildScrollView(child:child),
          ),
        ),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Close'))],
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
              decoration:BoxDecoration(color:Theme.of(context).colorScheme.secondary.withValues(alpha:0.10),borderRadius:BorderRadius.circular(iconRadius),border:Border.all(color:colors.border)),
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
        content:const Text(
          'Saving will reload Money Calendar’s interface to apply the new layout. '
          'Your financial data will not be changed.',
        ),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Save & apply')),
        ],
      ),
    );
    if(save!=true||!mounted)return;

    widget.store.setLayoutStyle(chosen);
    widget.store.setThemeMode(target.dark?'dark':'light');

    // Close Appearance before rebuilding MaterialApp. Rebuilding while a
    // selector/dialog route is still active can stall Android layout work.
    Navigator.of(context).pop();
    await Future<void>.delayed(const Duration(milliseconds:80));
    if(!mounted)return;
    widget.onAppSettingsChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content:Text('${target.name} applied. Your data was not affected.')),
    );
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
    await _showSettingsSection('Appearance & display',Column(mainAxisSize:MainAxisSize.min,children:[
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
      DropdownButtonFormField<String>(
        value:widget.store.currencySymbol,
        decoration:const InputDecoration(labelText:'Currency'),
        items:const[
          DropdownMenuItem(value:'£',child:Text('GBP (£)')),
          DropdownMenuItem(value:'€',child:Text('Euro (€)')),
          DropdownMenuItem(value:'\$',child:Text('Dollar (\$)')),
        ],
        onChanged:(v){if(v!=null){widget.store.setCurrencySymbol(v);saved();}},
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
        onChanged:(v){
          if(v!=null){
            widget.store.setRegion(v);
            widget.onChanged();
            if(mounted)setState((){});
          }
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
        subtitle:const Text('Use a 4 or 6 digit PIN. Biometrics are available on supported devices.'),
        trailing:FilledButton.tonal(
          onPressed:()async{await setPin();if(mounted)setState((){});},
          child:Text(widget.store.pinEnabled?'Change':'Set PIN'),
        ),
      ),
      SwitchListTile(
        secondary:const Icon(Icons.visibility_off_outlined),
        title:const Text('Protect screenshots and recent-app previews'),
        subtitle:const Text('Off by default. Turn this on to block Android screenshots/screen recording where supported and mask financial details in app previews.'),
        value:widget.store.screenPrivacyEnabled,
        onChanged:(value)async{
          widget.store.setScreenPrivacyEnabled(value);
          await ScreenPrivacy.setSecure(value);
          if(mounted)setState((){});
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
            if(value&&!await SecureAuth.biometricAvailable()){
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Biometric unlock is not available on this device.')),
              );
              return;
            }
            await SecureAuth.setBiometricEnabled(value);
            if(mounted)setState((){});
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
      if(widget.store.pinEnabled)TextButton(onPressed:disablePin,child:const Text('Turn PIN off')),
    ]));
  }

Future<int?> _customAutomaticBackupDays() async {
    final controller=TextEditingController(
      text:widget.store.automaticBackupDays>0
        ?widget.store.automaticBackupDays.toString()
        :'30',
    );
    final result=await showDialog<int>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Custom automatic backup frequency'),
        content:TextField(
          controller:controller,
          keyboardType:TextInputType.number,
          decoration:const InputDecoration(
            labelText:'Days',
            helperText:'Choose between 1 and 3650 days.',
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
              if(days!=null&&days>=1&&days<=3650){
                Navigator.pop(dialogContext,days);
              }
            },
            child:const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _createRecoveryBackup() async {
    final passphrase=await _transferPassphrase(confirm:true);
    if(passphrase==null)return;
    try{
      final uri=await BackupService.exportRecoveryBackup(widget.store,passphrase);
      if(context.mounted&&uri!=null){
        setState((){});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text(
            'Recovery Backup created and verified. Keep its passphrase somewhere safe.',
          )),
        );
      }
    }catch(e,stack){
      await LocalDiagnostics.record(e,stack);
      if(context.mounted){
        setState((){});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text(
            'Recovery Backup verification failed. No backup was marked healthy.',
          )),
        );
      }
    }
  }

  Future<void> _showBackupSettings() async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final automaticDays=widget.store.automaticBackupDays;
    final lastAuto=widget.store.lastAutomaticBackupAt;
    final lastRecovery=widget.store.lastBackupAt;
    final lastVerifiedSafety=widget.store.lastVerifiedSafetyBackupAt;
    final lastVerifiedRecovery=widget.store.lastVerifiedRecoveryBackupAt;
    final safetyHealth=widget.store.safetyBackupHealth;
    final recoveryHealth=widget.store.recoveryBackupHealth;

    await _showSettingsSection('Backup & sync',Column(mainAxisSize:MainAxisSize.min,children:[
      const ListTile(
        leading:Icon(Icons.wifi_off_rounded),
        title:Text('Home Wi-Fi sync'),
        subtitle:Text(
          'Not enabled in this build. The database carries conflict-safe record metadata '
          'for the approved future local-only sync engine, but the app requests no network permission until that feature is implemented.',
        ),
        trailing:Chip(label:Text('OFF')),
      ),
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
        leading:Icon(
          safetyHealth=='healthy'
            ?Icons.verified_rounded
            :safetyHealth=='needs_attention'
              ?Icons.warning_amber_rounded
              :Icons.restore_outlined,
          color:safetyHealth=='healthy'
            ?colors.positive
            :safetyHealth=='needs_attention'
              ?colors.negative
              :null,
        ),
        title:const Text('Safety Backup'),
        subtitle:Text([
          lastAuto==null
            ?'No automatic Safety Backup yet. These use the installation key and are for rollback/recovery inside this install.'
            :'Last automatic Safety Backup ${_dateText(lastAuto)} at ${_timeText(lastAuto)}',
          if(lastVerifiedSafety!=null)
            'Last verified ${_dateText(lastVerifiedSafety)} at ${_timeText(lastVerifiedSafety)}',
        ].join(' • ')),
        trailing:Text(
          safetyHealth=='healthy'
            ?'Healthy'
            :safetyHealth=='needs_attention'
              ?'Needs attention'
              :automaticDays<=0?'Manual only':'Not verified',
          style:TextStyle(
            color:safetyHealth=='needs_attention'?colors.negative:colors.positive,
            fontWeight:FontWeight.w800,
          ),
        ),
      )),
      SizedBox(
        width:double.infinity,
        child:OutlinedButton.icon(
          onPressed:()async{
            try{
              await BackupService.createSafetyBackup(
                widget.store,
                reason:'manual-safety',
              );
              if(mounted){
                setState((){});
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content:Text(
                    'Safety Backup created and verified inside this installation.',
                  )),
                );
              }
            }catch(e,stack){
              await LocalDiagnostics.record(e,stack);
              if(mounted){
                setState((){});
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content:Text(
                    'Safety Backup verification failed. The unusable copy was discarded.',
                  )),
                );
              }
            }
          },
          icon:const Icon(Icons.shield_outlined),
          label:const Text('Create Safety Backup now'),
        ),
      ),
      const Divider(height:26),
      Card(child:ListTile(
        leading:Icon(
          recoveryHealth=='healthy'
            ?Icons.verified_user_rounded
            :recoveryHealth=='needs_attention'
              ?Icons.warning_amber_rounded
              :Icons.lock_reset,
          color:recoveryHealth=='healthy'
            ?colors.positive
            :recoveryHealth=='needs_attention'
              ?colors.negative
              :null,
        ),
        title:const Text('Recovery Backup'),
        subtitle:Text([
          lastRecovery==null
            ?'Passphrase protected. Use this after uninstall/reinstall or on another device.'
            :'Last Recovery Backup ${_dateText(lastRecovery)} at ${_timeText(lastRecovery)}',
          if(lastVerifiedRecovery!=null)
            'Last verified ${_dateText(lastVerifiedRecovery)} at ${_timeText(lastVerifiedRecovery)}',
        ].join(' • ')),
        trailing:Text(
          recoveryHealth=='healthy'
            ?'Healthy'
            :recoveryHealth=='needs_attention'
              ?'Needs attention'
              :'Not verified',
          style:TextStyle(
            color:recoveryHealth=='needs_attention'?colors.negative:colors.positive,
            fontWeight:FontWeight.w800,
          ),
        ),
      )),
      SizedBox(
        width:double.infinity,
        child:FilledButton.icon(
          onPressed:_createRecoveryBackup,
          icon:const Icon(Icons.save_alt),
          label:const Text('Create Recovery Backup'),
        ),
      ),
      ListTile(
        leading:const Icon(Icons.restore_page_outlined),
        title:const Text('Restore Recovery Backup'),
        subtitle:const Text('Inspect the encrypted backup before replacing current financial data.'),
        trailing:const Icon(Icons.chevron_right),
        onTap:restore,
      ),
    ]));
  }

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
        title:const Text('Install downloaded Android update'),
        subtitle:const Text('Verifies Money Calendar package, signer and version before opening the APK.'),
        onTap:()async{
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
                content:const Text(
                  'The APK signature matches this installation and its build code is newer. '
                  'A Safety Backup will be created before Android opens the installer.',
                ),
                actions:[
                  TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
                  FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Verify & install')),
                ],
              ),
            );
            if(ok!=true)return;
            await BackupService.createSafetyBackup(widget.store,reason:'before-update');
            final result=await OpenFilex.open(path);
            if(context.mounted&&result.type!=ResultType.done){
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content:Text('Android could not open the verified APK: ${result.message}')),
              );
            }
          }catch(e,stack){
            await LocalDiagnostics.record(e,stack);
            if(context.mounted){
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content:Text('Update rejected: the APK identity or version could not be verified.')),
              );
            }
          }
        },
      ),
    ]));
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
        title:const Text('Export CSV report'),
        subtitle:const Text('Readable balances, recurring payments and debts.'),
        onTap:()async{
          final uri=await BackupService.exportCsvReport(widget.store);
          if(context.mounted&&uri!=null)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('CSV report saved')));
        },
      ),
      ListTile(
        leading:const Icon(Icons.file_open),
        title:const Text('Import original Excel workbook'),
        subtitle:const Text('Parses locally in the background, validates the workbook and shows a preview before any database write.'),
        onTap:widget.onImport,
      ),
      ListTile(
        leading:const Icon(Icons.history),
        title:const Text('History & Undo'),
        subtitle:Text(
          '${widget.store.historyActions(limit:200).where((a)=>a.canUndo).length} '
          'recent actions can be undone safely',
        ),
        trailing:const Icon(Icons.chevron_right),
        onTap:()async{
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder:(_)=>_HistoryUndoPage(
                store:widget.store,
                onChanged:widget.onChanged,
              ),
            ),
          );
          if(mounted)setState((){});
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

class _HistoryUndoPage extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;

  const _HistoryUndoPage({
    required this.store,
    required this.onChanged,
  });

  @override
  State<_HistoryUndoPage> createState()=>_HistoryUndoPageState();
}

class _HistoryUndoPageState extends State<_HistoryUndoPage> {
  String _entityName(String value){
    switch(value){
      case 'one_off': return 'Transaction';
      case 'recurring_payment': return 'Recurring payment';
      case 'debt': return 'Debt';
      case 'database': return 'Database';
      default: return value.replaceAll('_',' ');
    }
  }

  String _actionName(String value){
    switch(value){
      case 'delete': return 'Deleted';
      case 'restore': return 'Restored';
      case 'reset': return 'Reset';
      default: return value.replaceAll('_',' ');
    }
  }

  Future<void> _undo(HistoryAction action) async {
    try{
      final restored=widget.store.undoHistoryAction(action.id);
      if(!restored){
        if(mounted){
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content:Text('This action can no longer be undone.')),
          );
        }
        return;
      }
      widget.onChanged();
      if(mounted){
        setState((){});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content:Text('Restored ${action.label}.')),
        );
      }
    }catch(_){
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text(
            'Undo was stopped because related data changed. No partial restore was applied.',
          )),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context){
    final actions=widget.store.historyActions(limit:200);
    final audit=widget.store.recentAudit(limit:100);
    return Scaffold(
      appBar:AppBar(title:const Text('History & Undo')),
      body:ListView(
        padding:const EdgeInsets.all(16),
        children:[
          const Card(
            child:Padding(
              padding:EdgeInsets.all(16),
              child:Row(
                crossAxisAlignment:CrossAxisAlignment.start,
                children:[
                  Icon(Icons.history_toggle_off_rounded),
                  SizedBox(width:12),
                  Expanded(child:Text(
                    'Recent reversible deletions keep an exact encrypted local snapshot. '
                    'Undo restores the original identifiers and linked records in one transaction. '
                    'If related data changed, Money Calendar refuses the undo instead of guessing.',
                  )),
                ],
              ),
            ),
          ),
          const SizedBox(height:12),
          if(actions.isEmpty)
            const Padding(
              padding:EdgeInsets.symmetric(vertical:32),
              child:Center(child:Text('No recorded history actions yet.')),
            ),
          for(final action in actions)
            Card(
              child:ListTile(
                leading:Icon(
                  action.wasUndone
                    ?Icons.check_circle_outline_rounded
                    :action.canUndo
                      ?Icons.undo_rounded
                      :Icons.history_rounded,
                ),
                title:Text('${_actionName(action.actionType)} • ${action.label}'),
                subtitle:Text([
                  _entityName(action.entityType),
                  '${_dateText(action.createdAt.toLocal())} ${_timeText(action.createdAt.toLocal())}',
                  if(action.wasUndone)'Undone',
                  if(!action.reversible)'Recorded only',
                ].join(' • ')),
                trailing:action.canUndo
                  ?TextButton(
                      onPressed:()=>_undo(action),
                      child:const Text('Undo'),
                    )
                  :null,
              ),
            ),
          if(audit.isNotEmpty)...[
            const SizedBox(height:18),
            ExpansionTile(
              leading:const Icon(Icons.receipt_long_outlined),
              title:const Text('Technical audit trail'),
              subtitle:const Text(
                'Privacy-minimised event log used for diagnostics. Financial names and values are excluded.',
              ),
              children:[
                for(final row in audit)ListTile(
                  dense:true,
                  title:Text('${row['action']} • ${row['entity_type']}'),
                  subtitle:Text('${row['created_at']}  ${row['details']??''}'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _regionLabel(String r)=>r=='scotland'?'Scotland':r=='northern_ireland'?'Northern Ireland':'England & Wales';
String _timeText(DateTime d)=>'${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

String _money(int? cents) {
  if (cents == null) return '${_currencySymbol}0.00';
  final sign = cents < 0 ? '-' : '';
  final parts=formatFinancialAmount(cents.abs()).split('.');
  final digits=parts[0];
  final grouped=digits.replaceAllMapped(RegExp(r'\\B(?=(\\d{3})+(?!\\d))'),(m)=>',');
  return '$sign$_currencySymbol$grouped.${parts[1]}';
}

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
String _acctLabel(String t) => t=='current'?'Current account':t=='savings'?'Savings':t=='credit_card'?'Credit card':t=='cash'?'Cash':'Other';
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