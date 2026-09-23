import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'backup_service.dart';
import 'database.dart';
import 'engine.dart';
import 'excel_importer.dart';
import 'layout_designs.dart';
import 'models.dart';
import 'security.dart';
import 'secure_auth.dart';

class ScreenPrivacy {
  static const MethodChannel _channel=MethodChannel('money_calendar/privacy');
  static Future<void> setSecure(bool enabled) async {
    try{
      await _channel.invokeMethod<void>('setSecure',{'enabled':enabled});
    }catch(_){}
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MoneyCalendarBootstrap());
}

class MoneyCalendarBootstrap extends StatefulWidget {
  const MoneyCalendarBootstrap({super.key});
  @override State<MoneyCalendarBootstrap> createState()=>_MoneyCalendarBootstrapState();
}

class _MoneyCalendarBootstrapState extends State<MoneyCalendarBootstrap> {
  LocalDatabase? store;
  Map<String,String>? verifier;
  Object? error;
  bool loading=true;

  @override void initState(){
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try{
      final v=await SecureAuth.readVerifier();
      if(!mounted)return;
      if(v==null){
        final key=await SecureAuth.databaseHexKey();
        await _openDatabase(key,alreadyUnlocked:false);
      }else{
        setState((){verifier=v;loading=false;});
      }
    }catch(e){
      if(mounted)setState((){error=e;loading=false;});
    }
  }

  Future<void> _openAfterUnlock() async {
    final key=await SecureAuth.databaseHexKey();
    await _openDatabase(key,alreadyUnlocked:true);
  }

  Future<void> _openDatabase(String key,{required bool alreadyUnlocked}) async {
    try{
      if(mounted)setState(()=>loading=true);
      final db=await LocalDatabase.open(encryptionHexKey:key);
      if(alreadyUnlocked&&(db.pinHash?.isNotEmpty??false)){
        db.migrateLegacyPinToSecureStorage();
      }
      await ScreenPrivacy.setSecure(db.screenPrivacyEnabled);
      await BackupService.createAutomaticBackupIfDue(db);
      db.markSuccessfulStartup(DateTime.now());
      if(!mounted){db.close();return;}
      setState((){store=db;loading=false;error=null;});
    }catch(e){
      if(mounted)setState((){error=e;loading=false;});
    }
  }

  @override void dispose(){
    store?.close();
    super.dispose();
  }

  @override Widget build(BuildContext context){
    if(store!=null)return MoneyCalendarApp(store:store!,initiallyUnlocked:verifier!=null);
    if(error!=null){
      return MaterialApp(
        debugShowCheckedModeBanner:false,
        home:Scaffold(body:Center(child:Padding(
          padding:const EdgeInsets.all(24),
          child:Text('Money Calendar could not open its secure local database.\n\n$error'),
        ))),
      );
    }
    if(!loading&&verifier!=null){
      return MaterialApp(
        debugShowCheckedModeBanner:false,
        title:'Money Calendar',
        home:_PreDatabasePinGate(
          verifier:verifier!,
          onUnlocked:_openAfterUnlock,
        ),
      );
    }
    return const MaterialApp(
      debugShowCheckedModeBanner:false,
      home:Scaffold(body:Center(child:CircularProgressIndicator())),
    );
  }
}

class _PreDatabasePinGate extends StatefulWidget {
  final Map<String,String> verifier;
  final Future<void> Function() onUnlocked;
  const _PreDatabasePinGate({required this.verifier,required this.onUnlocked});
  @override State<_PreDatabasePinGate> createState()=>_PreDatabasePinGateState();
}

class _PreDatabasePinGateState extends State<_PreDatabasePinGate> {
  final pin=TextEditingController();
  bool busy=false,biometric=false;
  DateTime? retryAfter;

  @override void initState(){
    super.initState();
    _load();
  }

  Future<void> _load() async {
    retryAfter=await SecureAuth.pinRetryAfter();
    biometric=await SecureAuth.biometricAvailable();
    if(mounted)setState((){});
  }

  @override void dispose(){
    pin.dispose();
    super.dispose();
  }

  Future<void> _unlockWithPin() async {
    if(busy)return;
    retryAfter=await SecureAuth.pinRetryAfter();
    if(retryAfter!=null&&DateTime.now().isBefore(retryAfter!)){
      final seconds=retryAfter!.difference(DateTime.now()).inSeconds+1;
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Try again in $seconds seconds.')));
      return;
    }
    setState(()=>busy=true);
    final salt=widget.verifier['salt'];
    final hash=widget.verifier['hash'];
    final algorithm=widget.verifier['algorithm']??PinSecurity.legacyAlgorithm;
    final value=pin.text.trim();
    final ok=salt!=null&&hash!=null&&await PinSecurity.verify(value,salt,hash,algorithm:algorithm);
    if(ok){
      if(algorithm==PinSecurity.legacyAlgorithm){
        final newSalt=PinSecurity.newSalt();
        final newHash=await PinSecurity.hashPin(value,newSalt);
        await SecureAuth.saveVerifier(newHash,newSalt,PinSecurity.currentAlgorithm);
      }
      await SecureAuth.clearPinFailures();
      if(mounted)setState(()=>busy=false);
      await widget.onUnlocked();
      return;
    }
    retryAfter=await SecureAuth.recordFailedPinAttempt();
    if(!mounted)return;
    setState(()=>busy=false);
    final message=retryAfter==null
      ? 'Incorrect PIN'
      : 'Incorrect PIN. Try again in ${retryAfter!.difference(DateTime.now()).inSeconds+1} seconds.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
  }

  Future<void> _unlockBiometric() async {
    if(busy)return;
    setState(()=>busy=true);
    final ok=await SecureAuth.authenticateBiometric();
    if(ok){
      await SecureAuth.clearPinFailures();
      if(mounted)setState(()=>busy=false);
      await widget.onUnlocked();
      return;
    }
    if(mounted)setState(()=>busy=false);
  }

  @override Widget build(BuildContext context)=>Scaffold(
    body:Center(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:360),
      child:Card(margin:const EdgeInsets.all(24),child:Padding(
        padding:const EdgeInsets.all(24),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.lock,size:48),
          Text('Money Calendar',style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:12),
          const Text('Unlock before your financial database is opened.'),
          const SizedBox(height:12),
          TextField(
            controller:pin,
            autofocus:true,
            obscureText:true,
            maxLength:6,
            keyboardType:TextInputType.number,
            decoration:const InputDecoration(labelText:'PIN'),
            onSubmitted:(_)=>_unlockWithPin(),
          ),
          SizedBox(
            width:double.infinity,
            child:FilledButton(
              onPressed:busy?null:_unlockWithPin,
              child:busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):const Text('Unlock'),
            ),
          ),
          if(biometric)TextButton.icon(
            onPressed:busy?null:_unlockBiometric,
            icon:const Icon(Icons.fingerprint),
            label:const Text('Use biometrics'),
          ),
        ]),
      )),
    )),
  );
}

String _currencySymbol='£';
String _displayDateFormat='DD/MM/YYYY';

class MoneyCalendarApp extends StatefulWidget {
  final LocalDatabase store;
  final bool initiallyUnlocked;
  const MoneyCalendarApp({super.key, required this.store, this.initiallyUnlocked=false});
  @override State<MoneyCalendarApp> createState()=>_MoneyCalendarAppState();
}

class _MoneyCalendarAppState extends State<MoneyCalendarApp> {
  void refreshPreferences()=>setState((){});
  @override Widget build(BuildContext context) {
    _currencySymbol=widget.store.currencySymbol;
    _displayDateFormat=widget.store.dateFormat;
    final mode=widget.store.themeMode=='light'
      ? ThemeMode.light
      : widget.store.themeMode=='system'
        ? ThemeMode.system
        : ThemeMode.dark;
    final layout=moneyLayout(widget.store.layoutStyle);
    final accent=widget.store.accentColor=='teal'
      ? layout.primary
      : _accentFor(widget.store.accentColor);
    final compact=widget.store.layoutDensity=='compact';
    final scale=widget.store.textSize=='large'?1.14:widget.store.textSize=='small'?0.92:1.0;
    return MaterialApp(
      debugShowCheckedModeBanner:false,
      title:'Money Calendar',
      theme:moneyLayoutTheme(
        layout:layout,
        brightness:Brightness.light,
        accent:accent,
        compact:compact,
        highContrast:widget.store.highContrast,
        brightnessLevel:widget.store.brightnessLevel,
      ),
      darkTheme:moneyLayoutTheme(
        layout:layout,
        brightness:Brightness.dark,
        accent:accent,
        compact:compact,
        highContrast:widget.store.highContrast,
        brightnessLevel:widget.store.brightnessLevel,
      ),
      themeMode:mode,
      themeAnimationDuration:Duration.zero,
      builder:(context,child){
        final media=MediaQuery.of(context);
        return MediaQuery(
          data:media.copyWith(
            textScaler:TextScaler.linear(scale),
            disableAnimations:widget.store.reduceAnimation,
          ),
          child:child??const SizedBox.shrink(),
        );
      },
      home:_PinGate(store:widget.store,onAppSettingsChanged:refreshPreferences,initiallyUnlocked:widget.initiallyUnlocked),
    );
  }
}

const _brandNavy=Color(0xFF123C63);
const _brandBlue=Color(0xFF2F6F8A);
const _brandPale=Color(0xFFEAF4FB);
const _brandGold=Color(0xFFF2C94C);

const _darkCanvas=Color(0xFF061827);
const _darkSurface=Color(0xFF0B2234);
const _darkSurface2=Color(0xFF102B40);
const _darkBorder=Color(0xFF21465F);
const _darkTeal=Color(0xFF20E6A1);
const _darkCyan=Color(0xFF22CFF3);
const _darkMuted=Color(0xFFA8BED3);
const _darkCoral=Color(0xFFFF6B73);

const _layoutSeeds=<Color>[
  _brandBlue,Color(0xFF1E6B52),Color(0xFF5A3E85),
  Color(0xFF8A4E2F),Color(0xFF2F6F8A),Color(0xFF6B5C3B),
  Color(0xFF455A64),Color(0xFF7A3654),Color(0xFF2E5D34),
];
Color _accentFor(String value){
  switch(value){
    case 'blue': return const Color(0xFF2AA8FF);
    case 'purple': return const Color(0xFF8B6CFF);
    case 'orange': return const Color(0xFFFFA24A);
    case 'coral': return const Color(0xFFFF6B73);
    case 'pink': return const Color(0xFFF56BC0);
    default: return _darkTeal;
  }
}

ThemeData _themeForPreferences(LocalDatabase store,Brightness brightness){
  final accent=_accentFor(store.accentColor);
  final compact=store.layoutDensity=='compact';
  final contrast=store.highContrast;
  if(brightness==Brightness.dark){
    final level=store.brightnessLevel;
    final canvas=level==1?_darkCanvas:level==2?const Color(0xFF0A2032):const Color(0xFF102A3D);
    final surface=level==1?_darkSurface:level==2?const Color(0xFF102B40):const Color(0xFF17364C);
    final surface2=level==1?_darkSurface2:level==2?const Color(0xFF15354B):const Color(0xFF1D4057);
    final border=contrast?const Color(0xFF79CBE5):_darkBorder;
    final scheme=ColorScheme.dark(
      primary:accent,
      secondary:_darkCyan,
      surface:surface,
      error:_darkCoral,
      onPrimary:_darkCanvas,
      onSecondary:_darkCanvas,
      onSurface:Colors.white,
      onError:Colors.white,
    );
    return ThemeData(
      colorScheme:scheme,
      brightness:Brightness.dark,
      useMaterial3:true,
      visualDensity:compact?VisualDensity.compact:VisualDensity.comfortable,
      scaffoldBackgroundColor:canvas,
      canvasColor:canvas,
      dividerColor:border,
      appBarTheme:AppBarTheme(
        backgroundColor:canvas,
        foregroundColor:Colors.white,
        elevation:0,
        scrolledUnderElevation:0,
        titleTextStyle:TextStyle(fontSize:20,fontWeight:contrast?FontWeight.w900:FontWeight.w800,color:Colors.white),
      ),
      cardTheme:CardThemeData(
        color:surface,elevation:0,margin:const EdgeInsets.symmetric(vertical:5),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:border,width:contrast?1.5:1)),
      ),
      navigationBarTheme:NavigationBarThemeData(
        backgroundColor:canvas,
        indicatorColor:surface2,
        iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(color:states.contains(WidgetState.selected)?accent:_darkMuted)),
        labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(
          fontSize:11,fontWeight:states.contains(WidgetState.selected)?FontWeight.w800:FontWeight.w600,
          color:states.contains(WidgetState.selected)?accent:_darkMuted,
        )),
      ),
      inputDecorationTheme:InputDecorationTheme(
        filled:true,fillColor:surface2,labelStyle:const TextStyle(color:_darkMuted),hintStyle:const TextStyle(color:_darkMuted),
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)),
        enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:border)),
        focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:accent,width:1.5)),
      ),
      filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
        backgroundColor:accent,foregroundColor:_darkCanvas,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
      )),
      outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
        foregroundColor:accent,side:BorderSide(color:border),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
      )),
      listTileTheme:ListTileThemeData(iconColor:accent,textColor:Colors.white),
      dialogTheme:DialogThemeData(backgroundColor:surface,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18))),
      snackBarTheme:SnackBarThemeData(backgroundColor:surface2,contentTextStyle:const TextStyle(color:Colors.white)),
    );
  }

  final level=store.brightnessLevel;
  final canvas=level==1?const Color(0xFFF5F9FC):level==2?const Color(0xFFEEF5F9):const Color(0xFFE7F0F5);
  final border=contrast?const Color(0xFF315E73):const Color(0xFFC8DCE7);
  final scheme=ColorScheme.fromSeed(seedColor:accent,brightness:Brightness.light,surface:Colors.white);
  return ThemeData(
    colorScheme:scheme,
    brightness:Brightness.light,
    useMaterial3:true,
    visualDensity:compact?VisualDensity.compact:VisualDensity.comfortable,
    scaffoldBackgroundColor:canvas,
    cardTheme:CardThemeData(
      color:Colors.white,elevation:0,margin:const EdgeInsets.symmetric(vertical:5),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:border,width:contrast?1.5:1)),
    ),
    appBarTheme:AppBarTheme(backgroundColor:canvas,foregroundColor:const Color(0xFF0A2134),elevation:0,scrolledUnderElevation:0),
    navigationBarTheme:NavigationBarThemeData(
      backgroundColor:Colors.white,
      indicatorColor:accent.withValues(alpha:0.14),
      iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(color:states.contains(WidgetState.selected)?accent:const Color(0xFF536A7D))),
    ),
    inputDecorationTheme:InputDecorationTheme(
      filled:true,fillColor:Colors.white,
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:border)),
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:accent,width:1.5)),
    ),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      backgroundColor:accent,foregroundColor:const Color(0xFF071820),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
    )),
    listTileTheme:ListTileThemeData(iconColor:accent),
  );
}

ThemeData _themeForStyle(int style) {
  if(style==0){
    const scheme=ColorScheme.dark(
      primary:_darkTeal,
      secondary:_darkCyan,
      surface:_darkSurface,
      error:_darkCoral,
      onPrimary:_darkCanvas,
      onSecondary:_darkCanvas,
      onSurface:Colors.white,
      onError:Colors.white,
    );
    return ThemeData(
      colorScheme:scheme,
      brightness:Brightness.dark,
      useMaterial3:true,
      scaffoldBackgroundColor:_darkCanvas,
      canvasColor:_darkCanvas,
      dividerColor:_darkBorder,
      appBarTheme:const AppBarTheme(
        backgroundColor:_darkCanvas,
        foregroundColor:Colors.white,
        elevation:0,
        scrolledUnderElevation:0,
        centerTitle:false,
        titleTextStyle:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:Colors.white),
      ),
      cardTheme:CardThemeData(
        color:_darkSurface,
        elevation:0,
        margin:const EdgeInsets.symmetric(vertical:5),
        shape:RoundedRectangleBorder(
          borderRadius:BorderRadius.circular(16),
          side:const BorderSide(color:_darkBorder),
        ),
      ),
      navigationBarTheme:NavigationBarThemeData(
        backgroundColor:const Color(0xFF071A2A),
        indicatorColor:const Color(0xFF0C4D59),
        iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(
          color:states.contains(WidgetState.selected)?_darkCyan:_darkMuted,
        )),
        labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(
          fontSize:11,
          fontWeight:states.contains(WidgetState.selected)?FontWeight.w800:FontWeight.w600,
          color:states.contains(WidgetState.selected)?_darkCyan:_darkMuted,
        )),
      ),
      inputDecorationTheme:InputDecorationTheme(
        filled:true,
        fillColor:_darkSurface2,
        labelStyle:const TextStyle(color:_darkMuted),
        hintStyle:const TextStyle(color:_darkMuted),
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)),
        enabledBorder:OutlineInputBorder(
          borderRadius:BorderRadius.circular(12),
          borderSide:const BorderSide(color:_darkBorder),
        ),
        focusedBorder:OutlineInputBorder(
          borderRadius:BorderRadius.circular(12),
          borderSide:const BorderSide(color:_darkCyan,width:1.5),
        ),
      ),
      filledButtonTheme:FilledButtonThemeData(
        style:FilledButton.styleFrom(
          backgroundColor:_darkTeal,
          foregroundColor:_darkCanvas,
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme:OutlinedButtonThemeData(
        style:OutlinedButton.styleFrom(
          foregroundColor:_darkCyan,
          side:const BorderSide(color:_darkBorder),
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
        ),
      ),
      chipTheme:const ChipThemeData(
        backgroundColor:_darkSurface2,
        selectedColor:Color(0xFF0C4D59),
        labelStyle:TextStyle(color:Colors.white),
        side:BorderSide(color:_darkBorder),
      ),
      listTileTheme:const ListTileThemeData(iconColor:_darkCyan,textColor:Colors.white),
      dialogTheme:DialogThemeData(
        backgroundColor:_darkSurface,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),
      ),
      snackBarTheme:const SnackBarThemeData(
        backgroundColor:_darkSurface2,
        contentTextStyle:TextStyle(color:Colors.white),
      ),
    );
  }

  final seed=_layoutSeeds[style.clamp(0,8).toInt()];
  final scheme=ColorScheme.fromSeed(seedColor:seed,brightness:Brightness.light,surface:Colors.white);
  final base=ThemeData(
    colorScheme:scheme,
    useMaterial3:true,
    scaffoldBackgroundColor:scheme.surfaceContainerLowest,
    appBarTheme:AppBarTheme(
      backgroundColor:scheme.primary,
      foregroundColor:Colors.white,
      elevation:0,
      centerTitle:false,
      titleTextStyle:const TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:Colors.white),
    ),
    cardTheme:CardThemeData(
      color:Colors.white,
      elevation:1,
      shadowColor:Colors.black12,
      margin:const EdgeInsets.symmetric(vertical:5),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
    ),
    navigationBarTheme:NavigationBarThemeData(
      backgroundColor:Colors.white,
      indicatorColor:scheme.secondaryContainer,
      labelTextStyle:WidgetStateProperty.all(const TextStyle(fontSize:11,fontWeight:FontWeight.w600)),
    ),
    inputDecorationTheme:InputDecorationTheme(
      filled:true,
      fillColor:Colors.white,
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12)),
      enabledBorder:OutlineInputBorder(
        borderRadius:BorderRadius.circular(12),
        borderSide:BorderSide(color:scheme.outlineVariant),
      ),
    ),
    filledButtonTheme:FilledButtonThemeData(
      style:FilledButton.styleFrom(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
    ),
  );
  switch(style) {
    case 1: return base.copyWith(cardTheme:const CardThemeData(margin:EdgeInsets.symmetric(vertical:5),elevation:1));
    case 2: return base.copyWith(cardTheme:CardThemeData(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(22))));
    case 3: return base.copyWith(visualDensity:VisualDensity.compact,cardTheme:CardThemeData(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(6))));
    case 4: return base.copyWith(cardTheme:const CardThemeData(elevation:0),dividerTheme:const DividerThemeData(space:1));
    case 5: return base.copyWith(inputDecorationTheme:const InputDecorationTheme(filled:true));
    case 6: return base.copyWith(visualDensity:VisualDensity.comfortable);
    case 7: return base.copyWith(cardTheme:CardThemeData(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:BorderSide(color:base.colorScheme.outlineVariant))));
    case 8: return base.copyWith(cardTheme:const CardThemeData(elevation:3));
    default: return base;
  }
}


class _PinGate extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onAppSettingsChanged;
  final bool initiallyUnlocked;
  const _PinGate({required this.store, required this.onAppSettingsChanged, this.initiallyUnlocked=false});
  @override State<_PinGate> createState()=>_PinGateState();
}
class _PinGateState extends State<_PinGate> with WidgetsBindingObserver{
  bool unlocked=false;
  bool wasBackgrounded=false;
  DateTime? retryAfter, backgroundedAt;
  String? secureHash, secureSalt, secureAlgorithm;
  bool authReady=false, biometric=false, privacyHidden=false;
  final pin=TextEditingController();
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);unlocked=widget.initiallyUnlocked||!widget.store.pinEnabled;_loadAuth();}
  Future<void> _loadAuth() async {
    try{
      if(widget.store.pinEnabled){
        var v=await SecureAuth.readVerifier();
        if(v==null&&widget.store.pinHash!=null&&widget.store.pinSalt!=null){
          try{
            await SecureAuth.saveVerifier(widget.store.pinHash!,widget.store.pinSalt!,PinSecurity.legacyAlgorithm);
            v=await SecureAuth.readVerifier();
            if(v!=null)widget.store.migrateLegacyPinToSecureStorage();
          }catch(_){}
        } else if(v!=null&&(widget.store.pinHash?.isNotEmpty??false)) {
          widget.store.migrateLegacyPinToSecureStorage();
        }
        secureHash=v?['hash']??widget.store.pinHash;
        secureSalt=v?['salt']??widget.store.pinSalt;
        secureAlgorithm=v?['algorithm']??PinSecurity.legacyAlgorithm;
        retryAfter=await SecureAuth.pinRetryAfter();
        biometric=await SecureAuth.biometricAvailable();
      }
    }finally{
      if(mounted)setState(()=>authReady=true);
    }
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);pin.dispose();super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused||state==AppLifecycleState.inactive){
      wasBackgrounded=true; backgroundedAt=DateTime.now();
      if(widget.store.screenPrivacyEnabled&&mounted)setState(()=>privacyHidden=true);
      if(widget.store.lockTimeoutSeconds==0&&widget.store.pinEnabled){pin.clear();setState(()=>unlocked=false);}
    }
    if(state==AppLifecycleState.detached&&widget.store.pinEnabled&&widget.store.lockTimeoutSeconds<0){
      pin.clear(); if(mounted)setState(()=>unlocked=false);
    }
    if(state==AppLifecycleState.resumed){
      if(mounted)setState(()=>privacyHidden=false);
    }
    if(state==AppLifecycleState.resumed&&wasBackgrounded&&widget.store.pinEnabled){
      final timeout=widget.store.lockTimeoutSeconds;
      final elapsed=backgroundedAt==null?0:DateTime.now().difference(backgroundedAt!).inSeconds;
      if(timeout>0&&elapsed>=timeout){pin.clear();setState(()=>unlocked=false);}
      wasBackgrounded=false;
    }
  }
  Future<void> check() async {
    retryAfter=await SecureAuth.pinRetryAfter();
    if(retryAfter!=null&&DateTime.now().isBefore(retryAfter!)){
      final seconds=retryAfter!.difference(DateTime.now()).inSeconds+1;
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Try again in $seconds seconds.')));
      return;
    }
    final salt=secureSalt??widget.store.pinSalt, hash=secureHash??widget.store.pinHash;
    final algorithm=secureAlgorithm??PinSecurity.legacyAlgorithm;
    final ok=salt!=null&&hash!=null&&await PinSecurity.verify(pin.text.trim(),salt,hash,algorithm:algorithm);
    if(ok){
      if(algorithm==PinSecurity.legacyAlgorithm){
        final newSalt=PinSecurity.newSalt();
        final newHash=await PinSecurity.hashPin(pin.text.trim(),newSalt);
        await SecureAuth.saveVerifier(newHash,newSalt,PinSecurity.currentAlgorithm);
        secureHash=newHash;secureSalt=newSalt;secureAlgorithm=PinSecurity.currentAlgorithm;
        widget.store.migrateLegacyPinToSecureStorage();
      }
      await SecureAuth.clearPinFailures();
      retryAfter=null;
      if(mounted)setState(()=>unlocked=true);
    } else {
      retryAfter=await SecureAuth.recordFailedPinAttempt();
      if(!mounted)return;
      final message=retryAfter==null
        ? 'Incorrect PIN'
        : 'Incorrect PIN. Try again in ${retryAfter!.difference(DateTime.now()).inSeconds+1} seconds.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
    }
  }
  @override Widget build(BuildContext context){
    if(privacyHidden)return const Scaffold(body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.lock_outline,size:48),SizedBox(height:8),Text('Money Calendar')])));
    if(!authReady)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(unlocked)return MoneyCalendarHome(store:widget.store,onAppSettingsChanged:widget.onAppSettingsChanged);
    return Scaffold(body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:360),child:Card(margin:const EdgeInsets.all(24),child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.lock,size:48),Text('Money Calendar',style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:12),
      TextField(controller:pin,autofocus:true,obscureText:true,maxLength:6,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'PIN'),onSubmitted:(_)=>check()),
      SizedBox(width:double.infinity,child:FilledButton(onPressed:check,child:const Text('Unlock'))),
      if(biometric)TextButton.icon(onPressed:()async{if(await SecureAuth.authenticateBiometric()){await SecureAuth.clearPinFailures();if(mounted)setState(()=>unlocked=true);}},icon:const Icon(Icons.fingerprint),label:const Text('Use biometrics'))
    ]))))));
  }
}

class MoneyCalendarHome extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onAppSettingsChanged;
  const MoneyCalendarHome({super.key, required this.store, required this.onAppSettingsChanged});

  @override
  State<MoneyCalendarHome> createState() => _MoneyCalendarHomeState();
}

class _MoneyCalendarHomeState extends State<MoneyCalendarHome> {
  late DateTime selectedMonth;
  final GlobalKey<_ReconcileTabState> _balanceKey=GlobalKey<_ReconcileTabState>();
  final GlobalKey<_RecurringTabState> _recurringKey=GlobalKey<_RecurringTabState>();
  final GlobalKey<_DebtsTabState> _debtsKey=GlobalKey<_DebtsTabState>();
  int tab = 0;
  MonthProjection? projection;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month, 1);
    _refresh();
  }

  void _refresh() {
    setState(() {
      projection = projectMonth(
        year: selectedMonth.year,
        month: selectedMonth.month,
        thresholdCents: widget.store.lowBalanceThresholdCents,
        anchors: widget.store.anchors(),
        recurring: widget.store.recurringPayments(),
        oneOffs: widget.store.oneOffs(),
        debts: widget.store.debts(),
        paymentOccurrences: widget.store.paymentOccurrences(),
        holidays: holidaysForRange(DateTime(selectedMonth.year,selectedMonth.month,1),DateTime(selectedMonth.year,selectedMonth.month+1,0),widget.store.region,widget.store.holidays()),
      );
    });
  }

  void _openBalanceCheckFor(DateTime date){
    setState(()=>tab=2);
    WidgetsBinding.instance.addPostFrameCallback((_){
      _balanceKey.currentState?.beginForDate(date);
    });
  }

  void _openRecurringSource(int? id){
    setState(()=>tab=1);
    if(id==null)return;
    WidgetsBinding.instance.addPostFrameCallback((_){
      _recurringKey.currentState?.beginEditById(id);
    });
  }

  void _openDebtSource(int? id){
    setState(()=>tab=3);
    if(id==null)return;
    WidgetsBinding.instance.addPostFrameCallback((_){
      _debtsKey.currentState?.beginEditById(id);
    });
  }

  Future<void> _importExcel() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['xlsx']);
    if (file == null) return;
    setState(() => busy = true);
    String? safetyPath;
    try {
      final bytes = await file.readAsBytes();
      final preview=ExcelImporter.previewMoneyCalendar(bytes);
      if(!mounted)return;
      final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Import preview'),
        content:Text('Recurring payments: ${preview.recurring}\nBalance checks: ${preview.anchors}\nDebts: ${preview.debts}\nRepayments: ${preview.repayments}\nBank holidays: ${preview.holidays}\n\nImporting replaces the current financial records. A safety backup will be made first.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Import'))],
      ));
      if(ok!=true)return;
      safetyPath=(await BackupService.createSafetyBackup(widget.store,reason:'before-import')).path;
      final summary = ExcelImporter.importMoneyCalendar(bytes, widget.store);
      _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported ${summary.recurring} recurring payments, ${summary.anchors} balance checks, ${summary.repayments} repayments and ${summary.holidays} bank holidays.')));
    } catch (e) {
      if(safetyPath!=null){try{widget.store.restoreFromBackup(safetyPath!);}catch(_){}}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed; previous data was restored. $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imported = widget.store.hasImportedExcel || widget.store.recurringPayments().isNotEmpty || widget.store.anchors().isNotEmpty;
    final layout=moneyLayout(widget.store.layoutStyle);
    final wide=MediaQuery.sizeOf(context).width>=760;
    final useRail=imported&&layout.navigation==MoneyLayoutNav.rail&&wide;

    const navLabels=['Calendar','Recurring','Balance','Debts','Settings'];
    const navIcons=[Icons.calendar_month,Icons.repeat,Icons.account_balance_wallet,Icons.payments,Icons.settings];

    Widget mainPages=IndexedStack(index:tab,children:[
      _CalendarTab(
        store:widget.store,
        projection:projection!,
        selectedMonth:selectedMonth,
        onChanged:_refresh,
        onMonthChanged:(m){setState(()=>selectedMonth=m);_refresh();},
        onBalanceCheckRequested:_openBalanceCheckFor,
        onRecurringRequested:_openRecurringSource,
        onDebtRequested:_openDebtSource,
      ),
      _RecurringTab(key:_recurringKey,store:widget.store,onChanged:_refresh),
      _ReconcileTab(key:_balanceKey,store:widget.store,onChanged:_refresh),
      _DebtsTab(key:_debtsKey,store:widget.store,onChanged:_refresh),
      _SettingsTab(store:widget.store,onImport:_importExcel,onChanged:_refresh,onAppSettingsChanged:widget.onAppSettingsChanged),
    ]);

    Widget body;
    if(busy){
      body=const Center(child:CircularProgressIndicator());
    }else if(!imported){
      body=_Welcome(onImport:_importExcel,onStartFresh:(){widget.store.setImportedExcel();_refresh();});
    }else if(useRail){
      body=Row(children:[
        NavigationRail(
          selectedIndex:tab,
          onDestinationSelected:(i)=>setState(()=>tab=i),
          labelType:NavigationRailLabelType.all,
          destinations:[
            for(var i=0;i<navLabels.length;i)
              NavigationRailDestination(icon:Icon(navIcons[i]),label:Text(navLabels[i])),
          ],
        ),
        const VerticalDivider(width:1),
        Expanded(child:mainPages),
      ]);
    }else{
      body=mainPages;
    }

    PreferredSizeWidget? topNavigation;
    if(imported&&layout.navigation==MoneyLayoutNav.top){
      topNavigation=PreferredSize(
        preferredSize:const Size.fromHeight(54),
        child:Material(
          color:Theme.of(context).colorScheme.surface,
          child:Row(children:[
            for(var i=0;i<navLabels.length;i)
              Expanded(child:InkWell(
                onTap:()=>setState(()=>tab=i),
                child:Container(
                  height:54,
                  alignment:Alignment.center,
                  decoration:BoxDecoration(
                    border:Border(bottom:BorderSide(
                      color:tab==i?Theme.of(context).colorScheme.primary:Colors.transparent,
                      width:3,
                    )),
                  ),
                  child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                    Icon(navIcons[i],size:19,color:tab==i?Theme.of(context).colorScheme.primary:layout.muted),
                    const SizedBox(height:2),
                    Text(navLabels[i],style:TextStyle(
                      fontSize:10,
                      fontWeight:tab==i?FontWeight.w900:FontWeight.w600,
                      color:tab==i?Theme.of(context).colorScheme.primary:layout.muted,
                    )),
                  ]),
                ),
              )),
          ]),
        ),
      );
    }

    Widget? bottomNavigation;
    if(imported&&!useRail&&layout.navigation!=MoneyLayoutNav.top&&layout.navigation!=MoneyLayoutNav.drawer){
      final bar=NavigationBar(
        selectedIndex:tab,
        onDestinationSelected:(i)=>setState(()=>tab=i),
        destinations:[
          for(var i=0;i<navLabels.length;i)
            NavigationDestination(icon:Icon(navIcons[i]),label:navLabels[i]),
        ],
      );
      bottomNavigation=layout.navigation==MoneyLayoutNav.floating
        ? SafeArea(
            minimum:const EdgeInsets.fromLTRB(12,0,12,8),
            child:ClipRRect(
              borderRadius:BorderRadius.circular(layout.radius+8),
              child:bar,
            ),
          )
        : bar;
    }
    // Wide-first layouts fall back to familiar bottom navigation in portrait.
    if(imported&&layout.navigation==MoneyLayoutNav.rail&&!wide){
      bottomNavigation=NavigationBar(
        selectedIndex:tab,
        onDestinationSelected:(i)=>setState(()=>tab=i),
        destinations:[
          for(var i=0;i<navLabels.length;i)
            NavigationDestination(icon:Icon(navIcons[i]),label:navLabels[i]),
        ],
      );
    }

    return Scaffold(
      appBar:AppBar(
        toolbarHeight:82,
        titleSpacing:16,
        title:Column(
          crossAxisAlignment:CrossAxisAlignment.start,
          mainAxisSize:MainAxisSize.min,
          children:[
            const Text('Money Calendar',style:TextStyle(fontSize:25,fontWeight:FontWeight.w900,letterSpacing:-0.5)),
            const SizedBox(height:1),
            Text(
              'Plan today. A calmer tomorrow.',
              style:TextStyle(fontSize:11.5,fontWeight:FontWeight.w500,color:Theme.of(context).colorScheme.onSurface.withValues(alpha:0.68)),
            ),
          ],
        ),
        bottom:topNavigation,
        actions:[
          Container(
            margin:const EdgeInsets.fromLTRB(4,15,10,15),
            padding:const EdgeInsets.symmetric(horizontal:10),
            decoration:BoxDecoration(
              color:Theme.of(context).colorScheme.surface,
              borderRadius:BorderRadius.circular(layout.buttonRadius+8),
              border:Border.all(color:layout.secondary,width:1.2),
            ),
            child:Row(children:[
              Icon(Icons.bolt_rounded,size:15,color:layout.secondary),
              const SizedBox(width:4),
              Text('OFFLINE',style:TextStyle(fontSize:10.5,fontWeight:FontWeight.w900,color:layout.secondary)),
            ]),
          ),
        ],
      ),
      drawer:imported&&layout.navigation==MoneyLayoutNav.drawer
        ?NavigationDrawer(
            selectedIndex:tab,
            onDestinationSelected:(i){
              Navigator.of(context).pop();
              setState(()=>tab=i);
            },
            children:[
              const Padding(
                padding:EdgeInsets.fromLTRB(28,20,16,10),
                child:Text('Money Calendar',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
              ),
              for(var i=0;i<navLabels.length;i)
                NavigationDrawerDestination(icon:Icon(navIcons[i]),label:Text(navLabels[i])),
            ],
          )
        :null,
      body:body,
      bottomNavigationBar:bottomNavigation,
    );
  }
}

class _Welcome extends StatelessWidget {
  final VoidCallback onImport;
  final VoidCallback onStartFresh;
  const _Welcome({required this.onImport, required this.onStartFresh});

  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 560),
    child: Card(margin: const EdgeInsets.all(24), child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Private by design', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('Money Calendar stores its database only on this device. It has no server, account, telemetry or network requirement.'),
        const SizedBox(height: 20),
        FilledButton.icon(onPressed: onImport, icon: const Icon(Icons.file_open), label: const Text('Import existing Money Calendar.xlsx')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onStartFresh, child: const Text('Start with an empty calendar')),
      ]),
    )),
  ));
}

class _CalendarTab extends StatefulWidget {
  final LocalDatabase store;
  final MonthProjection projection;
  final DateTime selectedMonth;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onChanged;
  final ValueChanged<DateTime> onBalanceCheckRequested;
  final ValueChanged<int?> onRecurringRequested;
  final ValueChanged<int?> onDebtRequested;
  const _CalendarTab({
    required this.store,
    required this.projection,
    required this.selectedMonth,
    required this.onMonthChanged,
    required this.onChanged,
    required this.onBalanceCheckRequested,
    required this.onRecurringRequested,
    required this.onDebtRequested,
  });
  @override State<_CalendarTab> createState()=>_CalendarTabState();
}

class _CalendarTabState extends State<_CalendarTab> {
  DateTime? selectedDayDate;
  bool showingForecast=false;
  bool showingActivity=false;
  int forecastMonths=1;
  DateTime activityMonth=DateTime(DateTime.now().year,DateTime.now().month,1);
  String activitySearch='';
  String activityFilter='all';
  String activityCategory='All';
  String activityStatus='recorded';

  DayProjection? _selectedDay(){
    if(selectedDayDate!=null){
      for(final d in widget.projection.days)if(sameDay(d.date,selectedDayDate!))return d;
    }
    final now=DateTime.now();
    for(final d in widget.projection.days)if(sameDay(d.date,now))return d;
    return widget.projection.days.isEmpty?null:widget.projection.days.first;
  }

  DateTime _defaultAddDate(){
    if(selectedDayDate!=null)return selectedDayDate!;
    final now=day(DateTime.now());
    if(now.year==widget.selectedMonth.year&&now.month==widget.selectedMonth.month)return now;
    return widget.selectedMonth;
  }

  int? _startingBalance(DayProjection d){
    final i=widget.projection.days.indexWhere((x)=>sameDay(x.date,d.date));
    if(i<0)return null;
    if(i==0)return widget.projection.openingBalanceCents;
    return widget.projection.days[i-1].closingBalanceCents;
  }

  BalanceAnchor? _anchorFor(DateTime date){
    for(final a in widget.store.anchors()){
      if(sameDay(a.date,date))return a;
    }
    return null;
  }

  OneOffTransaction? _oneOffForEvent(MoneyEvent e){
    if(e.kind!='one_off'||e.sourceId==null)return null;
    for(final tx in widget.store.oneOffs()){
      if(tx.id==e.sourceId)return tx;
    }
    return null;
  }

  IconData _eventIcon(MoneyEvent e){
    switch(e.kind){
      case 'balance_anchor': return Icons.tune_rounded;
      case 'debt_repayment': return Icons.credit_card_rounded;
      default: return _paymentIcon(e.iconKey);
    }
  }

  String _eventStatus(MoneyEvent e){
    final today=day(DateTime.now());
    switch(e.kind){
      case 'balance_anchor':
        return 'Balance check • resets the running balance';
      case 'debt_repayment':
        return 'Planned debt payment';
      case 'debt_recorded':
        return 'Recorded debt payment';
      case 'debt_extra':
        return 'Recorded extra debt payment';
      case 'one_off':
        return e.date.isAfter(today)?'Planned one-off • ${e.category}':'Recorded one-off • ${e.category}';
      case 'actual_recurring':
        return 'Recorded recurring • ${e.category}';
      default:
        return e.date.isAfter(today)?'Planned recurring • ${e.category}':'Scheduled recurring • ${e.category}';
    }
  }

  Future<bool> _showOneOffEditor({
    required DateTime initialDate,
    String initialDirection='out',
    OneOffTransaction? existing,
  }) async {
    final name=TextEditingController(text:existing?.name??'');
    final amount=TextEditingController(text:existing==null?'':(existing.amountCents.abs()/100).toStringAsFixed(2));
    var txDate=existing?.date??initialDate;
    var direction=existing?.direction??initialDirection;
    var category=existing?.category??(direction=='in'?'Income':'Other');
    var iconKey=existing?.iconKey??(direction=='in'?'salary':'repeat');

    final saved=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text(existing==null?'Add one-off transaction':'Edit one-off transaction'),
        content:SizedBox(
          width:480,
          child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            DropdownButtonFormField<String>(
              value:direction,
              decoration:const InputDecoration(labelText:'Direction'),
              items:const[
                DropdownMenuItem(value:'in',child:Text('Money in')),
                DropdownMenuItem(value:'out',child:Text('Money out')),
              ],
              onChanged:(v){
                if(v==null)return;
                setD((){
                  direction=v;
                  if(direction=='in'&&category=='Other'){category='Income';iconKey='salary';}
                });
              },
            ),
            const SizedBox(height:10),
            TextField(controller:name,decoration:const InputDecoration(labelText:'Description'),autofocus:existing==null),
            const SizedBox(height:10),
            TextField(
              controller:amount,
              keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:false),
              decoration:InputDecoration(
                labelText:'Amount $_currencySymbol',
                helperText:'Enter a positive amount. Money Calendar applies ${direction=='in'?'+':'−'} automatically.',
              ),
            ),
            const SizedBox(height:10),
            Row(children:[
              Expanded(child:DropdownButtonFormField<String>(
                value:category,
                decoration:const InputDecoration(labelText:'Category'),
                items:[for(final c in _paymentCategories)DropdownMenuItem(value:c,child:Text(c))],
                onChanged:(v){if(v!=null)setD(()=>category=v);},
              )),
              const SizedBox(width:8),
              Expanded(child:DropdownButtonFormField<String>(
                value:iconKey,
                decoration:const InputDecoration(labelText:'Icon'),
                items:[
                  for(final e in _paymentIconLabels.entries)
                    DropdownMenuItem(value:e.key,child:Row(children:[
                      Icon(_paymentIcon(e.key),size:18),
                      const SizedBox(width:8),
                      Flexible(child:Text(e.value,overflow:TextOverflow.ellipsis)),
                    ]))
                ],
                onChanged:(v){if(v!=null)setD(()=>iconKey=v);},
              )),
            ]),
            const SizedBox(height:10),
            SizedBox(
              width:double.infinity,
              child:OutlinedButton.icon(
                onPressed:()async{
                  final x=await showDatePicker(
                    context:dialogContext,
                    firstDate:DateTime(2000),
                    lastDate:DateTime(2100),
                    initialDate:txDate,
                  );
                  if(x!=null)setD(()=>txDate=x);
                },
                icon:const Icon(Icons.calendar_today),
                label:Text(_dateText(txDate)),
              ),
            ),
          ])),
        ),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(
            onPressed:(){
              final value=double.tryParse(amount.text.trim());
              if(name.text.trim().isEmpty||value==null||value<=0){
                ScaffoldMessenger.of(this.context).showSnackBar(const SnackBar(content:Text('Enter a description and an amount greater than zero.')));
                return;
              }
              final tx=OneOffTransaction(
                id:existing?.id,
                date:txDate,
                name:name.text.trim(),
                amountCents:signedPaymentAmount((value*100).round(),direction),
                direction:direction,
                category:category,
                iconKey:iconKey,
              );
              if(existing==null)widget.store.addOneOff(tx);else widget.store.updateOneOff(tx);
              Navigator.pop(dialogContext,true);
            },
            child:Text(existing==null?'Add':'Save'),
          ),
        ],
      )),
    );
    name.dispose();
    amount.dispose();
    if(saved==true){
      selectedDayDate=txDate;
      widget.onChanged();
      if(mounted)setState((){});
      return true;
    }
    return false;
  }

  Future<void> _deleteOneOff(OneOffTransaction tx) async {
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text('Delete ${tx.name}?'),
        content:const Text('This removes the one-off transaction from the Calendar calculation.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Delete')),
        ],
      ),
    );
    if(ok!=true||tx.id==null)return;
    widget.store.deleteOneOff(tx.id!);
    widget.onChanged();
    if(mounted)setState((){});
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:const Text('Transaction deleted'),
      action:SnackBarAction(label:'Undo',onPressed:(){
        widget.store.addOneOff(OneOffTransaction(
          date:tx.date,name:tx.name,amountCents:tx.amountCents,direction:tx.direction,category:tx.category,iconKey:tx.iconKey,
        ));
        widget.onChanged();
        if(mounted)setState((){});
      }),
    ));
  }

  ForecastProjection _forecastProjection(){
    final start=day(DateTime.now());
    final end=forecastEndForMonths(start,forecastMonths);
    return projectForecast(
      start:start,
      end:end,
      thresholdCents:widget.store.lowBalanceThresholdCents,
      anchors:widget.store.anchors(),
      recurring:widget.store.recurringPayments(),
      oneOffs:widget.store.oneOffs(),
      debts:widget.store.debts(),
      paymentOccurrences:widget.store.paymentOccurrences(),
      holidays:holidaysForRange(start,end,widget.store.region,widget.store.holidays()),
    );
  }

  Future<void> _openForecastSource(MoneyEvent e) async {
    if(e.kind=='balance_anchor'){
      widget.onBalanceCheckRequested(e.date);
      return;
    }
    if(e.kind=='one_off'){
      final tx=_oneOffForEvent(e);
      if(tx!=null){
        await _showOneOffEditor(initialDate:tx.date,existing:tx);
      }
      return;
    }
    if(e.kind=='debt_repayment'||e.kind=='debt_recorded'||e.kind=='debt_extra'){
      widget.onDebtRequested(e.sourceId);
      return;
    }
    if(e.kind=='recurring'||e.kind=='actual_recurring'){
      widget.onRecurringRequested(e.sourceId);
      return;
    }
  }

  String _forecastRangeLabel(){
    if(forecastMonths==1)return 'Next month';
    return 'Next $forecastMonths months';
  }

  Widget _forecastModeSwitch(){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final switchRadius=layout.id==0?14.0:layout.buttonRadius.clamp(2.0,24.0).toDouble();
    return Padding(
      padding:EdgeInsets.fromLTRB(10,10,10,0),
      child:Container(
        padding:EdgeInsets.all(4),
        decoration:BoxDecoration(
          color:colors.surface,
          borderRadius:BorderRadius.circular(switchRadius),
          border:Border.all(color:colors.border),
        ),
        child:Row(children:[
          Expanded(child:!showingForecast&&!showingActivity
            ?FilledButton.tonalIcon(
              onPressed:()=>setState((){showingForecast=false;showingActivity=false;}),
              icon:Icon(Icons.calendar_month_rounded),
              label:Text('Calendar'),
            )
            :OutlinedButton.icon(
              onPressed:()=>setState((){showingForecast=false;showingActivity=false;}),
              icon:Icon(Icons.calendar_month_rounded),
              label:Text('Calendar'),
            )),
          SizedBox(width:5),
          Expanded(child:showingForecast
            ?FilledButton.tonalIcon(
              onPressed:()=>setState((){showingForecast=true;showingActivity=false;}),
              icon:Icon(Icons.show_chart_rounded),
              label:Text('Forecast'),
            )
            :OutlinedButton.icon(
              onPressed:()=>setState((){showingForecast=true;showingActivity=false;}),
              icon:Icon(Icons.show_chart_rounded),
              label:Text('Forecast'),
            )),
          SizedBox(width:5),
          Expanded(child:showingActivity
            ?FilledButton.tonalIcon(
              onPressed:()=>setState((){showingActivity=true;showingForecast=false;}),
              icon:Icon(Icons.history_rounded),
              label:Text('Activity'),
            )
            :OutlinedButton.icon(
              onPressed:()=>setState((){showingActivity=true;showingForecast=false;}),
              icon:Icon(Icons.history_rounded),
              label:Text('Activity'),
            )),
        ]),
      ),
    );
  }

  Widget _forecast(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final forecast=_forecastProjection();
    final upcoming=forecast.upcoming;
    final visible=upcoming.take(80).toList();
    final todayBalance=forecast.days.isEmpty?forecast.openingBalanceCents:forecast.days.first.closingBalanceCents;
    final firstLow=forecast.firstLowBalanceDate;
    final hasProjection=forecast.days.any((d)=>d.closingBalanceCents!=null);
    return ListView(
      padding:EdgeInsets.fromLTRB(10,10,10,28),
      children:[
        Row(children:[
          Expanded(child:Text(_forecastRangeLabel(),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),
          Wrap(spacing:5,children:[
            for(final m in [1,3,6,12])
              ChoiceChip(
                label:Text(m==1?'1M':'${m}M'),
                selected:forecastMonths==m,
                onSelected:(_)=>setState(()=>forecastMonths=m),
              ),
          ]),
        ]),
        SizedBox(height:10),
        Card(child:Padding(
          padding:EdgeInsets.all(14),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Projected available cash',style:TextStyle(color:colors.muted,fontWeight:FontWeight.w700)),
            SizedBox(height:4),
            Text(_money(todayBalance),style:TextStyle(fontSize:28,fontWeight:FontWeight.w900,color:Colors.white)),
            SizedBox(height:5),
            Text(
              'Projected close ${_dateText(forecast.end)}: ${_money(forecast.closingBalanceCents)}',
              style:TextStyle(color:colors.muted),
            ),
          ]),
        )),
        SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          _ForecastMetricCard(
            label:'Money in',
            value:_money(forecast.moneyInCents),
            icon:Icons.south_west_rounded,
            positive:true,
          ),
          _ForecastMetricCard(
            label:'Money out',
            value:_money(forecast.moneyOutCents),
            icon:Icons.north_east_rounded,
            positive:false,
          ),
          _ForecastMetricCard(
            label:'Net movement',
            value:'${forecast.netMovementCents>=0?'+':''}${_money(forecast.netMovementCents)}',
            icon:Icons.swap_vert_rounded,
            positive:forecast.netMovementCents>=0,
          ),
          _ForecastMetricCard(
            label:'Lowest balance',
            value:_money(forecast.lowestBalanceCents),
            icon:Icons.south_rounded,
            positive:forecast.lowestBalanceCents==null||forecast.lowestBalanceCents!>=forecast.thresholdCents,
            caption:forecast.lowestBalanceDate==null?null:_dateText(forecast.lowestBalanceDate!),
          ),
        ]),
        SizedBox(height:10),
        Container(
          padding:EdgeInsets.all(13),
          decoration:BoxDecoration(
            color:!hasProjection?colors.secondary.withValues(alpha:0.09):(firstLow==null?colors.positive.withValues(alpha:0.09):colors.negative.withValues(alpha:0.11)),
            borderRadius:BorderRadius.circular(14),
            border:Border.all(color:!hasProjection?colors.secondary:(firstLow==null?colors.positive:colors.negative)),
          ),
          child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(
              !hasProjection?Icons.account_balance_wallet_outlined:(firstLow==null?Icons.check_circle_outline:Icons.warning_amber_rounded),
              color:!hasProjection?colors.secondary:(firstLow==null?colors.positive:colors.negative),
            ),
            SizedBox(width:9),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(
                !hasProjection?'Balance check needed':(firstLow==null?'No projected low-balance date':'Projected low balance'),
                style:TextStyle(fontWeight:FontWeight.w900),
              ),
              SizedBox(height:2),
              Text(
                !hasProjection
                  ?'Add a balance check so Money Calendar has a trusted starting point for the forecast.'
                  :(firstLow==null
                    ?'Balance stays at or above ${_money(forecast.thresholdCents)} through ${_dateText(forecast.end)}.'
                    :'First below ${_money(forecast.thresholdCents)}: ${_dateText(firstLow)}.'),
                style:TextStyle(color:colors.muted,fontSize:11),
              ),
            ])),
          ]),
        ),
        SizedBox(height:10),
        Card(child:Padding(
          padding:EdgeInsets.fromLTRB(12,14,12,10),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Balance forecast',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),
            SizedBox(height:2),
            Text('Balance checks are marked where they reset the projection.',style:TextStyle(color:colors.muted,fontSize:11)),
            SizedBox(height:12),
            SizedBox(height:220,child:_ForecastBalanceChart(projection:forecast)),
          ]),
        )),
        SizedBox(height:10),
        Card(child:Padding(
          padding:EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              Expanded(child:Text('Upcoming',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900))),
              Text('${upcoming.length}',style:TextStyle(color:colors.muted,fontWeight:FontWeight.w800)),
            ]),
            SizedBox(height:3),
            Text('Tap an item to open its source.',style:TextStyle(color:colors.muted,fontSize:11)),
            if(visible.isEmpty)
              Padding(
                padding:EdgeInsets.symmetric(vertical:20),
                child:Center(child:Text('No scheduled movements in this period.',style:TextStyle(color:colors.muted))),
              )
            else
              for(final e in visible)ListTile(
                dense:true,
                contentPadding:EdgeInsets.zero,
                onTap:()=>_openForecastSource(e),
                leading:Container(
                  width:38,height:38,
                  decoration:BoxDecoration(
                    color:(e.kind=='balance_anchor'?colors.secondary:(e.amountCents>=0?colors.positive:colors.negative)).withValues(alpha:0.12),
                    borderRadius:BorderRadius.circular(10),
                  ),
                  child:Icon(
                    e.kind=='balance_anchor'?Icons.tune_rounded:_eventIcon(e),
                    size:20,
                    color:e.kind=='balance_anchor'?colors.secondary:(e.amountCents>=0?colors.positive:colors.negative),
                  ),
                ),
                title:Text(e.name,style:TextStyle(fontWeight:FontWeight.w800)),
                subtitle:Text('${_dateText(e.date)} • ${_eventStatus(e)}',style:TextStyle(color:colors.muted,fontSize:11)),
                trailing:e.kind=='balance_anchor'
                  ?Text('RESET',style:TextStyle(color:colors.secondary,fontSize:10,fontWeight:FontWeight.w900))
                  :Text(
                    '${e.amountCents>=0?'+':''}${_money(e.amountCents)}',
                    style:TextStyle(color:e.amountCents>=0?colors.positive:colors.negative,fontWeight:FontWeight.w900),
                  ),
              ),
            if(upcoming.length>visible.length)
              Padding(
                padding:EdgeInsets.only(top:8),
                child:Text('Showing first ${visible.length} of ${upcoming.length} items.',style:TextStyle(color:colors.muted,fontSize:11)),
              ),
          ]),
        )),
      ],
    );
  }

  List<MoneyEvent> _activityMonthEvents(){
    final start=DateTime(activityMonth.year,activityMonth.month,1);
    final end=DateTime(activityMonth.year,activityMonth.month+1,0);
    return activityEvents(
      start:start,
      end:end,
      asOf:DateTime.now(),
      anchors:widget.store.anchors(),
      recurring:widget.store.recurringPayments(),
      oneOffs:widget.store.oneOffs(),
      debts:widget.store.debts(),
      paymentOccurrences:widget.store.paymentOccurrences(),
      holidays:holidaysForRange(start,end,widget.store.region,widget.store.holidays()),
      includePlannedFuture:activityStatus!='recorded',
    );
  }

  BalanceAnchor? _activityAnchor(MoneyEvent event){
    for(final anchor in widget.store.anchors()){
      if(event.sourceId!=null&&anchor.id==event.sourceId)return anchor;
      if(sameDay(anchor.date,event.date))return anchor;
    }
    return null;
  }

  String _activityStatusText(MoneyEvent event){
    final planned=activityEventIsPlanned(event,DateTime.now());
    switch(event.kind){
      case 'balance_anchor':
        return planned?'Planned balance correction':'Balance correction';
      case 'debt_recorded':
        return 'Recorded debt payment';
      case 'debt_extra':
        return 'Recorded extra debt payment';
      case 'debt_repayment':
        return 'Planned debt payment';
      case 'actual_recurring':
        return 'Preserved recurring occurrence';
      case 'recurring':
        return 'Planned recurring • ${event.category}';
      case 'one_off':
        return planned?'Planned one-off • ${event.category}':'Entered one-off • ${event.category}';
      default:
        return event.category;
    }
  }

  bool _activityMatches(MoneyEvent event){
    final planned=activityEventIsPlanned(event,DateTime.now());
    if(activityStatus=='recorded'&&planned)return false;
    if(activityStatus=='planned'&&!planned)return false;
    if(activityCategory!='All'&&event.category!=activityCategory)return false;

    switch(activityFilter){
      case 'money_in':
        if(event.kind=='balance_anchor'||event.amountCents<=0)return false;
        break;
      case 'money_out':
        if(event.kind=='balance_anchor'||event.amountCents>=0)return false;
        break;
      case 'recurring':
        if(event.kind!='recurring'&&event.kind!='actual_recurring')return false;
        break;
      case 'one_off':
        if(event.kind!='one_off')return false;
        break;
      case 'debt':
        if(event.kind!='debt_repayment'&&event.kind!='debt_recorded'&&event.kind!='debt_extra')return false;
        break;
      case 'balance':
        if(event.kind!='balance_anchor')return false;
        break;
    }

    final q=activitySearch.trim().toLowerCase();
    if(q.isEmpty)return true;
    final hay='${event.name} ${event.category} ${_activityStatusText(event)} ${_dateText(event.date)}'.toLowerCase();
    return hay.contains(q);
  }

  Future<void> _openActivitySource(MoneyEvent event) async {
    if(event.kind=='balance_anchor'){
      final anchor=_activityAnchor(event);
      if(anchor!=null)await _showBalanceCorrectionEditor(anchor);
      return;
    }
    if(event.kind=='one_off'){
      final tx=_oneOffForEvent(event);
      if(tx!=null)await _showOneOffEditor(initialDate:tx.date,existing:tx);
      return;
    }
    if(event.kind=='debt_repayment'||event.kind=='debt_recorded'||event.kind=='debt_extra'){
      widget.onDebtRequested(event.sourceId);
      return;
    }
    if(event.kind=='recurring'||event.kind=='actual_recurring'){
      if(event.sourceId==null){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('The original recurring rule no longer exists; this historical occurrence is preserved.')));
        return;
      }
      widget.onRecurringRequested(event.sourceId);
    }
  }

  Future<void> _showBalanceCorrectionEditor(BalanceAnchor anchor) async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final correctionRadius=layout.id==0?12.0:layout.radius.clamp(4.0,28.0).toDouble();

    final entries=widget.store.accountEntriesForDate(anchor.date);
    final controllers=<TextEditingController>[
      for(final entry in entries)
        TextEditingController(text:(entry.amountCents.abs()/100).toStringAsFixed(2))
    ];
    final legacy=entries.isEmpty
      ?TextEditingController(text:(anchor.totalCents.abs()/100).toStringAsFixed(2))
      :null;
    var editDate=anchor.date;

    int? centsFor(int index){
      final value=double.tryParse(controllers[index].text.trim());
      if(value==null||value<0)return null;
      final cents=(value*100).round().abs();
      return entries[index].isLiability?-cents:cents;
    }

    int currentCash(){
      if(entries.isEmpty){
        final v=double.tryParse(legacy!.text.trim());
        return v==null?0:(v*100).round();
      }
      var total=0;
      for(var i=0;i<entries.length;i++){
        final value=centsFor(i);
        if(value!=null&&!entries[i].isLiability)total+=value;
      }
      return total;
    }

    int currentLiabilities(){
      var total=0;
      for(var i=0;i<entries.length;i++){
        final value=centsFor(i);
        if(value!=null&&entries[i].isLiability)total+=value.abs();
      }
      return total;
    }

    final result=await showDialog<String>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text('Balance correction'),
        content:SizedBox(
          width:520,
          child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            OutlinedButton.icon(
              onPressed:()async{
                final picked=await showDatePicker(
                  context:dialogContext,
                  firstDate:DateTime(2000),
                  lastDate:DateTime(2100),
                  initialDate:editDate,
                );
                if(picked!=null)setD(()=>editDate=picked);
              },
              icon:Icon(Icons.calendar_today),
              label:Text(_dateText(editDate)),
            ),
            SizedBox(height:10),
            if(entries.isEmpty)...[
              Text('This older correction has no stored account breakdown.',style:TextStyle(color:colors.muted,fontSize:11)),
              SizedBox(height:8),
              TextField(
                controller:legacy,
                keyboardType:TextInputType.numberWithOptions(decimal:true,signed:false),
                decoration:InputDecoration(labelText:'Available cash $_currencySymbol'),
                onChanged:(_)=>setD((){}),
              ),
            ]else...[
              for(var i=0;i<entries.length;i++)Padding(
                padding:EdgeInsets.only(bottom:9),
                child:TextField(
                  controller:controllers[i],
                  keyboardType:TextInputType.numberWithOptions(decimal:true,signed:false),
                  decoration:InputDecoration(
                    labelText:entries[i].accountName,
                    helperText:entries[i].isLiability?'Liability — enter amount owed as a positive number':'Available cash',
                  ),
                  onChanged:(_)=>setD((){}),
                ),
              ),
              Container(
                padding:EdgeInsets.all(11),
                decoration:BoxDecoration(color:colors.surfaceAlt,borderRadius:BorderRadius.circular(correctionRadius),border:Border.all(color:colors.border)),
                child:Column(children:[
                  Row(children:[Expanded(child:Text('Available cash')),Text(_money(currentCash()),style:TextStyle(color:colors.positive,fontWeight:FontWeight.w900))]),
                  SizedBox(height:4),
                  Row(children:[Expanded(child:Text('Liabilities')),Text(_money(currentLiabilities()),style:TextStyle(color:colors.negative,fontWeight:FontWeight.w900))]),
                  Divider(height:14),
                  Row(children:[Expanded(child:Text('Net position',style:TextStyle(fontWeight:FontWeight.w800))),_moneyValue(context,currentCash()-currentLiabilities(),positiveGreen:true)]),
                ]),
              ),
            ],
            SizedBox(height:10),
            Text(
              'Saving or deleting this correction immediately recalculates every later Calendar and Forecast balance.',
              style:TextStyle(color:colors.muted,fontSize:11),
            ),
          ])),
        ),
        actions:[
          TextButton(
            onPressed:()async{
              final ok=await showDialog<bool>(
                context:dialogContext,
                builder:(confirmContext)=>AlertDialog(
                  title:Text('Delete balance correction?'),
                  content:Text('Delete the correction on ${_dateText(anchor.date)}? Later projections will recalculate from the previous valid balance check.'),
                  actions:[
                    TextButton(onPressed:()=>Navigator.pop(confirmContext,false),child:Text('Cancel')),
                    FilledButton(onPressed:()=>Navigator.pop(confirmContext,true),child:Text('Delete')),
                  ],
                ),
              );
              if(ok==true){
                widget.store.deleteBalanceCheck(anchor.date);
                if(dialogContext.mounted)Navigator.pop(dialogContext,'deleted');
              }
            },
            child:Text('Delete'),
          ),
          TextButton(onPressed:()=>Navigator.pop(dialogContext),child:Text('Cancel')),
          FilledButton(
            onPressed:()async{
              if(entries.isEmpty){
                final value=double.tryParse(legacy!.text.trim());
                if(value==null||value<0)return;
              }else{
                for(var i=0;i<entries.length;i++){
                  if(centsFor(i)==null)return;
                }
              }

              if(!sameDay(editDate,anchor.date)&&widget.store.hasAnchorOn(editDate)){
                final replace=await showDialog<bool>(
                  context:dialogContext,
                  builder:(confirmContext)=>AlertDialog(
                    title:Text('Replace balance correction?'),
                    content:Text('A balance correction already exists on ${_dateText(editDate)}. Replace it with this one?'),
                    actions:[
                      TextButton(onPressed:()=>Navigator.pop(confirmContext,false),child:Text('Cancel')),
                      FilledButton(onPressed:()=>Navigator.pop(confirmContext,true),child:Text('Replace')),
                    ],
                  ),
                );
                if(replace!=true)return;
              }

              final updated=<BalanceAccountEntry>[
                for(var i=0;i<entries.length;i++)
                  BalanceAccountEntry(
                    accountId:entries[i].accountId,
                    date:editDate,
                    accountType:entries[i].accountType,
                    accountName:entries[i].accountName,
                    accountKind:entries[i].accountKind,
                    amountCents:centsFor(i)!,
                  )
              ];
              final legacyTotal=entries.isEmpty
                ?((double.parse(legacy!.text.trim())*100).round())
                :null;
              widget.store.replaceBalanceCheck(
                anchor.date,
                editDate,
                updated,
                legacyTotalCents:legacyTotal,
              );
              if(dialogContext.mounted)Navigator.pop(dialogContext,'saved');
            },
            child:Text('Save'),
          ),
        ],
      )),
    );

    for(final c in controllers)c.dispose();
    legacy?.dispose();
    if(result=='saved'||result=='deleted'){
      widget.onChanged();
      if(mounted)setState((){});
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result=='deleted'?'Balance correction deleted':'Balance correction updated')));
    }
  }

  Widget _activity(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final all=_activityMonthEvents();
    final start=DateTime(activityMonth.year,activityMonth.month,1);
    final end=DateTime(activityMonth.year,activityMonth.month+1,0);
    final recorded=activityEvents(
      start:start,
      end:end,
      asOf:DateTime.now(),
      anchors:widget.store.anchors(),
      recurring:widget.store.recurringPayments(),
      oneOffs:widget.store.oneOffs(),
      debts:widget.store.debts(),
      paymentOccurrences:widget.store.paymentOccurrences(),
      holidays:holidaysForRange(start,end,widget.store.region,widget.store.holidays()),
      includePlannedFuture:false,
    );
    final moneyIn=activityRecordedMoneyInCents(recorded,DateTime.now());
    final moneyOut=activityRecordedMoneyOutCents(recorded,DateTime.now());
    final net=moneyIn-moneyOut;
    final filtered=all.where(_activityMatches).toList()
      ..sort((a,b){
        final byDate=b.date.compareTo(a.date);
        return byDate!=0?byDate:a.name.compareTo(b.name);
      });
    final categoryNames={for(final e in all)e.category}.where((x)=>x.trim().isNotEmpty).toList()..sort();
    final categoryOptions=<String>['All',...categoryNames];
    final selectedCategory=categoryOptions.contains(activityCategory)?activityCategory:'All';

    return ListView(
      padding:EdgeInsets.fromLTRB(10,10,10,28),
      children:[
        Row(children:[
          IconButton(
            tooltip:'Previous month',
            onPressed:()=>setState(()=>activityMonth=DateTime(activityMonth.year,activityMonth.month-1,1)),
            icon:Icon(Icons.chevron_left),
          ),
          Expanded(child:Text(
            _monthName(activityMonth),
            textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900),
          )),
          IconButton(
            tooltip:'Next month',
            onPressed:()=>setState(()=>activityMonth=DateTime(activityMonth.year,activityMonth.month+1,1)),
            icon:Icon(Icons.chevron_right),
          ),
        ]),
        SizedBox(height:8),
        Card(child:Padding(
          padding:EdgeInsets.all(13),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Recorded movement',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900)),
            SizedBox(height:2),
            Text('Balance corrections and preserved recurring schedule history are shown below but are not counted as recorded income or spending.',style:TextStyle(color:colors.muted,fontSize:11)),
            SizedBox(height:10),
            Wrap(spacing:8,runSpacing:8,children:[
              _ForecastMetricCard(label:'Money in',value:_money(moneyIn),icon:Icons.south_west_rounded,positive:true),
              _ForecastMetricCard(label:'Money out',value:_money(moneyOut),icon:Icons.north_east_rounded,positive:false),
              _ForecastMetricCard(label:'Net movement',value:'${net>=0?'+':''}${_money(net)}',icon:Icons.swap_vert_rounded,positive:net>=0),
            ]),
          ]),
        )),
        SizedBox(height:10),
        Card(child:Padding(
          padding:EdgeInsets.all(12),
          child:Column(children:[
            TextField(
              decoration:InputDecoration(
                prefixIcon:Icon(Icons.search),
                labelText:'Search Activity',
                hintText:'Description, category or date',
              ),
              onChanged:(v)=>setState(()=>activitySearch=v),
            ),
            SizedBox(height:10),
            Wrap(spacing:8,runSpacing:8,children:[
              SizedBox(width:180,child:DropdownButtonFormField<String>(
                value:activityStatus,
                decoration:InputDecoration(labelText:'Status'),
                items:const[
                  DropdownMenuItem(value:'recorded',child:Text('Recorded')),
                  DropdownMenuItem(value:'planned',child:Text('Planned')),
                  DropdownMenuItem(value:'all',child:Text('Recorded + planned')),
                ],
                onChanged:(v){if(v!=null)setState(()=>activityStatus=v);},
              )),
              SizedBox(width:180,child:DropdownButtonFormField<String>(
                value:activityFilter,
                decoration:InputDecoration(labelText:'Type'),
                items:const[
                  DropdownMenuItem(value:'all',child:Text('All types')),
                  DropdownMenuItem(value:'money_in',child:Text('Money in')),
                  DropdownMenuItem(value:'money_out',child:Text('Money out')),
                  DropdownMenuItem(value:'recurring',child:Text('Recurring')),
                  DropdownMenuItem(value:'one_off',child:Text('One-off')),
                  DropdownMenuItem(value:'debt',child:Text('Debt payments')),
                  DropdownMenuItem(value:'balance',child:Text('Balance corrections')),
                ],
                onChanged:(v){if(v!=null)setState(()=>activityFilter=v);},
              )),
              SizedBox(width:190,child:DropdownButtonFormField<String>(
                value:selectedCategory,
                decoration:InputDecoration(labelText:'Category'),
                items:[for(final c in categoryOptions)DropdownMenuItem(value:c,child:Text(c))],
                onChanged:(v){if(v!=null)setState(()=>activityCategory=v);},
              )),
            ]),
          ]),
        )),
        SizedBox(height:10),
        Row(children:[
          Expanded(child:Text('Timeline',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900))),
          Text('${filtered.length} items',style:TextStyle(color:colors.muted,fontSize:11,fontWeight:FontWeight.w700)),
        ]),
        SizedBox(height:5),
        if(filtered.isEmpty)
          Card(child:Padding(
            padding:EdgeInsets.symmetric(vertical:24,horizontal:14),
            child:Center(child:Text('No Activity items match these filters.',style:TextStyle(color:colors.muted))),
          ))
        else
          for(final event in filtered)Card(
            margin:EdgeInsets.only(bottom:7),
            child:ListTile(
              onTap:()=>_openActivitySource(event),
              leading:Container(
                width:40,height:40,
                decoration:BoxDecoration(
                  color:(event.kind=='balance_anchor'?colors.secondary:(event.amountCents>=0?colors.positive:colors.negative)).withValues(alpha:0.12),
                  borderRadius:BorderRadius.circular(11),
                ),
                child:Icon(
                  event.kind=='balance_anchor'?Icons.tune_rounded:_eventIcon(event),
                  size:20,
                  color:event.kind=='balance_anchor'?colors.secondary:(event.amountCents>=0?colors.positive:colors.negative),
                ),
              ),
              title:Text(event.name,style:TextStyle(fontWeight:FontWeight.w800)),
              subtitle:Text(
                '${_dateText(event.date)} • ${_activityStatusText(event)}',
                style:TextStyle(color:colors.muted,fontSize:11),
              ),
              trailing:event.kind=='balance_anchor'
                ?Builder(builder:(context){
                    final anchor=_activityAnchor(event);
                    return Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
                      Text(_money(anchor?.totalCents),style:TextStyle(color:colors.secondary,fontWeight:FontWeight.w900)),
                      Text('AVAILABLE CASH',style:TextStyle(color:colors.muted,fontSize:8,fontWeight:FontWeight.w800)),
                    ]);
                  })
                :Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
                    Text(
                      '${event.amountCents>=0?'+':''}${_money(event.amountCents)}',
                      style:TextStyle(color:event.amountCents>=0?colors.positive:colors.negative,fontWeight:FontWeight.w900),
                    ),
                    Text(
                      activityEventIsPlanned(event,DateTime.now())?'PLANNED':'RECORDED',
                      style:TextStyle(
                        color:activityEventIsPlanned(event,DateTime.now())?colors.secondary:colors.muted,
                        fontSize:8,
                        fontWeight:FontWeight.w800,
                      ),
                    ),
                  ]),
            ),
          ),
      ],
    );
  }

  Future<void> _showAddMenu(DateTime date) async {
    final action=await showModalBottomSheet<String>(
      context:context,
      showDragHandle:true,
      builder:(sheetContext)=>SafeArea(child:Padding(
        padding:const EdgeInsets.fromLTRB(12,0,12,16),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          ListTile(
            leading:const CircleAvatar(child:Icon(Icons.north_east_rounded)),
            title:const Text('Money out'),
            subtitle:Text('One-off expense on ${_dateText(date)}'),
            onTap:()=>Navigator.pop(sheetContext,'out'),
          ),
          ListTile(
            leading:const CircleAvatar(child:Icon(Icons.south_west_rounded)),
            title:const Text('Money in'),
            subtitle:Text('One-off income on ${_dateText(date)}'),
            onTap:()=>Navigator.pop(sheetContext,'in'),
          ),
          ListTile(
            leading:const CircleAvatar(child:Icon(Icons.account_balance_wallet_rounded)),
            title:const Text('Balance check'),
            subtitle:Text('Set the real balance for ${_dateText(date)}'),
            onTap:()=>Navigator.pop(sheetContext,'balance'),
          ),
        ]),
      )),
    );
    if(action=='in'||action=='out'){
      await _showOneOffEditor(initialDate:date,initialDirection:action!);
    }else if(action=='balance'){
      widget.onBalanceCheckRequested(date);
    }
  }

  Widget _dayDetails(BuildContext context,DayProjection d){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final detailRadius=layout.id==0?14.0:layout.radius.clamp(4.0,28.0).toDouble();
    final start=_startingBalance(d);
    final end=d.closingBalanceCents;
    final movement=dayAdjustmentCents(d);
    final anchorAdjustment=balanceAnchorAdjustmentCents(d);
    final anchor=_anchorFor(d.date);
    return Padding(
      padding:EdgeInsets.all(4),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text(_dateText(d.date),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),
          IconButton(
            tooltip:'Add transaction',
            onPressed:()=>_showAddMenu(d.date),
            icon:Icon(Icons.add_circle_outline),
          ),
        ]),
        SizedBox(height:8),
        Container(
          padding:EdgeInsets.all(12),
          decoration:BoxDecoration(color:colors.surfaceAlt,borderRadius:BorderRadius.circular(detailRadius),border:Border.all(color:colors.border)),
          child:Row(children:[
            Icon(Icons.play_arrow_rounded,color:colors.muted),
            SizedBox(width:8),
            Expanded(child:Text('Starting balance',style:TextStyle(color:colors.muted,fontWeight:FontWeight.w700))),
            Text(_money(start),style:TextStyle(color:colors.onSurface,fontWeight:FontWeight.w900)),
          ]),
        ),
        SizedBox(height:10),
        if(d.events.where((e)=>e.kind!='balance_anchor').isEmpty)
          Padding(
            padding:EdgeInsets.symmetric(vertical:12),
            child:Text('No payments or one-off adjustments on this day.',style:TextStyle(color:colors.muted)),
          )
        else ...[
          Text('Payments & adjustments',style:TextStyle(fontWeight:FontWeight.w900)),
          SizedBox(height:4),
          for(final e in d.events.where((e)=>e.kind!='balance_anchor'))
            ListTile(
              dense:true,
              contentPadding:EdgeInsets.zero,
              leading:Container(
                width:38,height:38,
                decoration:BoxDecoration(
                  color:(e.amountCents>=0?colors.positive:colors.negative).withValues(alpha:0.12),
                  borderRadius:BorderRadius.circular(10),
                ),
                child:Icon(_eventIcon(e),size:20,color:e.amountCents>=0?colors.positive:colors.negative),
              ),
              title:Text(e.name,style:TextStyle(fontWeight:FontWeight.w700)),
              subtitle:Text(_eventStatus(e),style:TextStyle(color:colors.muted,fontSize:11)),
              trailing:Row(mainAxisSize:MainAxisSize.min,children:[
                Text(
                  '${e.amountCents>=0?'+':''}${_money(e.amountCents)}',
                  style:TextStyle(color:e.amountCents>=0?colors.positive:colors.negative,fontWeight:FontWeight.w900),
                ),
                if(e.kind=='one_off')...[
                  SizedBox(width:2),
                  PopupMenuButton<String>(
                    padding:EdgeInsets.zero,
                    tooltip:'Transaction actions',
                    onSelected:(v)async{
                      final tx=_oneOffForEvent(e);
                      if(tx==null)return;
                      if(v=='edit')await _showOneOffEditor(initialDate:tx.date,existing:tx);
                      if(v=='delete')await _deleteOneOff(tx);
                    },
                    itemBuilder:(context)=>const[
                      PopupMenuItem(value:'edit',child:Text('Edit')),
                      PopupMenuItem(value:'delete',child:Text('Delete')),
                    ],
                  ),
                ],
              ]),
            ),
        ],
        Divider(height:22),
        Row(children:[
          Expanded(child:Text('Total adjustment',style:TextStyle(color:colors.muted,fontWeight:FontWeight.w700))),
          Text(
            '${movement>=0?'+':''}${_money(movement)}',
            style:TextStyle(color:movement>=0?colors.positive:colors.negative,fontWeight:FontWeight.w900),
          ),
        ]),
        if(anchor!=null)...[
          SizedBox(height:10),
          Container(
            padding:EdgeInsets.all(12),
            decoration:BoxDecoration(
              color:colors.secondary.withValues(alpha:0.09),
              borderRadius:BorderRadius.circular(detailRadius),
              border:Border.all(color:colors.secondary.withValues(alpha:0.55)),
            ),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                Icon(Icons.tune_rounded,color:colors.secondary,size:19),
                SizedBox(width:7),
                Text('Balance check resets this day',style:TextStyle(fontWeight:FontWeight.w900)),
              ]),
              SizedBox(height:5),
              Text(
                'Payments above are shown for context. The saved balance check is the source of truth for this date, so they are not counted again after the reset.',
                style:TextStyle(color:colors.muted,fontSize:11),
              ),
              SizedBox(height:7),
              Row(children:[
                Expanded(child:Text('Saved balance',style:TextStyle(color:colors.muted,fontWeight:FontWeight.w700))),
                Text(_money(anchor.totalCents),style:TextStyle(color:colors.secondary,fontWeight:FontWeight.w900)),
              ]),
              if(anchorAdjustment!=null)Row(children:[
                Expanded(child:Text('Reconciliation difference',style:TextStyle(color:colors.muted,fontSize:11))),
                Text(
                  '${anchorAdjustment>=0?'+':''}${_money(anchorAdjustment)}',
                  style:TextStyle(color:anchorAdjustment>=0?colors.positive:colors.negative,fontWeight:FontWeight.w800),
                ),
              ]),
            ]),
          ),
        ],
        SizedBox(height:10),
        Container(
          padding:EdgeInsets.all(13),
          decoration:BoxDecoration(
            color:d.lowBalance?colors.negative.withValues(alpha:0.13):colors.positive.withValues(alpha:0.10),
            borderRadius:BorderRadius.circular(detailRadius),
            border:Border.all(color:d.lowBalance?colors.negative:colors.positive),
          ),
          child:Row(children:[
            Expanded(child:Text('End-of-day balance',style:TextStyle(fontWeight:FontWeight.w900))),
            Text(_money(end),style:TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:d.lowBalance?colors.negative:colors.positive)),
          ]),
        ),
      ]),
    );
  }

  Future<void> _showDayDialog(DayProjection d) async {
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Day breakdown'),
        content:SizedBox(width:480,child:SingleChildScrollView(child:_dayDetails(dialogContext,d))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Close')),
        ],
      ),
    );
  }

  Widget _calendar(BuildContext context,{required bool wide}){
    final projection=widget.projection, selectedMonth=widget.selectedMonth;
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final panelRadius=layout.id==0?18.0:(layout.radius+2).clamp(4.0,30.0).toDouble();
    final cellRadius=layout.id==0?12.0:(layout.radius*0.72).clamp(2.0,18.0).toDouble();
    final totalRadius=layout.id==0?6.0:(layout.buttonRadius*0.5).clamp(2.0,12.0).toDouble();
    final firstWeekday=DateTime(selectedMonth.year,selectedMonth.month,1).weekday;
    final now=DateTime.now();
    final currentMonth=selectedMonth.year==now.year&&selectedMonth.month==now.month;
    final content=ListView(padding:EdgeInsets.fromLTRB(10,10,10,86),children:[
      Container(
        padding:EdgeInsets.all(14),
        decoration:BoxDecoration(color:colors.surface,borderRadius:BorderRadius.circular(panelRadius),border:Border.all(color:colors.border)),
        child:Row(children:[
          Container(
            width:52,height:52,
            decoration:BoxDecoration(
              gradient:LinearGradient(colors:[
                layout.id==0?Color(0xFF0D4F61):Color.lerp(colors.surface,colors.secondary,0.28)!,
                layout.id==0?Color(0xFF0A2E50):Color.lerp(colors.canvas,colors.primary,0.18)!,
              ]),
              borderRadius:BorderRadius.circular(layout.id==0?15.0:(layout.buttonRadius+1).clamp(3.0,25.0).toDouble()),
              border:Border.all(color:colors.secondary.withValues(alpha:0.65)),
            ),
            child:Icon(Icons.account_balance_wallet_rounded,color:colors.positive,size:28),
          ),
          SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Opening balance',style:TextStyle(color:colors.muted,fontSize:12,fontWeight:FontWeight.w700)),
            Text(
              _money(projection.openingBalanceCents),
              maxLines:1,
              overflow:TextOverflow.ellipsis,
              style:TextStyle(color:colors.onSurface,fontSize:25,fontWeight:FontWeight.w900,letterSpacing:-0.5),
            ),
            if(projection.openingBalanceCents==null)
              Text('No balance entered yet',style:TextStyle(color:colors.muted,fontSize:10.5)),
          ])),
        ]),
      ),
      SizedBox(height:9),
      Container(
        padding:EdgeInsets.symmetric(horizontal:6,vertical:7),
        decoration:BoxDecoration(color:colors.surface,borderRadius:BorderRadius.circular(layout.id==0?16.0:layout.radius.clamp(3.0,28.0).toDouble()),border:Border.all(color:colors.border)),
        child:Row(children:[
          IconButton(
            onPressed:()=>widget.onMonthChanged(DateTime(selectedMonth.year,selectedMonth.month-1,1)),
            icon:Icon(Icons.chevron_left,color:colors.muted),
            tooltip:'Previous month',
          ),
          Expanded(child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
            Flexible(child:Text(
              _monthName(selectedMonth),
              textAlign:TextAlign.center,
              style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900,color:colors.onSurface),
            )),
            if(currentMonth)...[
              SizedBox(width:7),
              Container(
                padding:EdgeInsets.symmetric(horizontal:7,vertical:3),
                decoration:BoxDecoration(color:colors.secondary.withValues(alpha:0.14),borderRadius:BorderRadius.circular(20),border:Border.all(color:colors.secondary.withValues(alpha:0.5))),
                child:Text('CURRENT',style:TextStyle(fontSize:8,fontWeight:FontWeight.w900,color:colors.secondary)),
              ),
            ],
          ])),
          IconButton(
            onPressed:()=>widget.onMonthChanged(DateTime(selectedMonth.year,selectedMonth.month+1,1)),
            icon:Icon(Icons.chevron_right,color:colors.muted),
            tooltip:'Next month',
          ),
        ]),
      ),
      SizedBox(height:8),
      Row(children:[
        for(final x in ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'])
          Expanded(child:Padding(
            padding:EdgeInsets.symmetric(vertical:7),
            child:Text(x,textAlign:TextAlign.center,style:TextStyle(color:colors.muted,fontSize:10,fontWeight:FontWeight.w800)),
          )),
      ]),
      GridView.builder(
        shrinkWrap:true,
        physics:NeverScrollableScrollPhysics(),
        gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:7,
          childAspectRatio:wide?1.02:0.58,
          crossAxisSpacing:4,
          mainAxisSpacing:4,
        ),
        itemCount:(firstWeekday-1)+projection.days.length,
        itemBuilder:(context,index){
          if(index<firstWeekday-1)return SizedBox.shrink();
          final d=projection.days[index-(firstWeekday-1)];
          final today=sameDay(d.date,now);
          final selected=selectedDayDate!=null&&sameDay(d.date,selectedDayDate!);
          final low=d.lowBalance;
          final movement=dayAdjustmentCents(d);
          final hasAnchor=_anchorFor(d.date)!=null;
          return InkWell(
            borderRadius:BorderRadius.circular(cellRadius),
            onTap:(){
              setState(()=>selectedDayDate=d.date);
              if(!wide)_showDayDialog(d);
            },
            child:Container(
              padding:EdgeInsets.all(6),
              decoration:BoxDecoration(
                color:low?colors.negative.withValues(alpha:0.10):selected?colors.secondary.withValues(alpha:0.12):colors.surface,
                borderRadius:BorderRadius.circular(cellRadius),
                border:Border.all(
                  color:today||selected?colors.secondary:(low?colors.negative:colors.border),
                  width:today||selected?1.8:1,
                ),
                boxShadow:(today||selected)?[BoxShadow(color:colors.secondary.withValues(alpha:0.18),blurRadius:7)]:null,
              ),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Row(children:[
                  Text('${d.date.day}',style:TextStyle(fontSize:wide?13:11,fontWeight:FontWeight.w900,color:Colors.white)),
                  Spacer(),
                  if(hasAnchor)Icon(Icons.tune_rounded,size:10,color:colors.secondary),
                  if(low)...[SizedBox(width:3),Icon(Icons.circle,size:7,color:colors.negative)],
                ]),
                Spacer(),
                Text('Change',style:TextStyle(fontSize:7,color:colors.muted,fontWeight:FontWeight.w700)),
                Text(
                  '${movement>=0?'+':''}${_money(movement)}',
                  maxLines:1,
                  overflow:TextOverflow.ellipsis,
                  style:TextStyle(fontSize:wide?10.5:8,fontWeight:FontWeight.w900,color:movement>=0?colors.positive:colors.negative),
                ),
                SizedBox(height:4),
                Container(
                  width:double.infinity,
                  padding:EdgeInsets.symmetric(horizontal:wide?5:3,vertical:wide?4:3),
                  decoration:BoxDecoration(
                    color:low?layout.negative:layout.dayTotal,
                    borderRadius:BorderRadius.circular(totalRadius),
                  ),
                  child:Column(
                    crossAxisAlignment:CrossAxisAlignment.start,
                    mainAxisSize:MainAxisSize.min,
                    children:[
                      Text(
                        'EOD',
                        style:TextStyle(
                          fontSize:wide?7.5:6.5,
                          height:1,
                          color:Colors.white.withValues(alpha:0.78),
                          fontWeight:FontWeight.w800,
                        ),
                      ),
                      SizedBox(height:2),
                      Text(
                        _money(d.closingBalanceCents),
                        maxLines:1,
                        overflow:TextOverflow.ellipsis,
                        style:TextStyle(
                          fontSize:wide?10.5:8,
                          height:1,
                          fontWeight:FontWeight.w900,
                          color:Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          );
        },
      ),
      SizedBox(height:10),
      Container(
        padding:EdgeInsets.all(14),
        decoration:BoxDecoration(color:colors.surface,borderRadius:BorderRadius.circular(panelRadius),border:Border.all(color:colors.border)),
        child:Row(children:[
          Container(
            width:46,height:46,
            decoration:BoxDecoration(color:colors.secondary.withValues(alpha:0.10),borderRadius:BorderRadius.circular(13)),
            child:Icon(Icons.stacked_bar_chart_rounded,color:colors.secondary,size:26),
          ),
          SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Closing balance',style:TextStyle(fontWeight:FontWeight.w800,color:colors.onSurface)),
            if(projection.closingBalanceCents!=null)
              Text('At ${_dateText(DateTime(selectedMonth.year,selectedMonth.month+1,0))}',style:TextStyle(fontSize:10.5,color:colors.muted)),
          ])),
          Text(
            _money(projection.closingBalanceCents),
            style:TextStyle(fontSize:22,fontWeight:FontWeight.w900,color:projection.closingBalanceCents!=null&&projection.closingBalanceCents!<projection.thresholdCents?colors.negative:colors.positive),
          ),
        ]),
      ),
    ]);

    return Stack(children:[
      Positioned.fill(child:content),
      Positioned(
        right:18,bottom:18,
        child:FloatingActionButton(
          heroTag:wide?'calendar_add_wide':'calendar_add',
          tooltip:'Add',
          onPressed:()=>_showAddMenu(_defaultAddDate()),
          child:Icon(Icons.add),
        ),
      ),
    ]);
  }

  @override Widget build(BuildContext context){
    final wide=MediaQuery.sizeOf(context).width>=900;
    Widget body;
    if(showingActivity){
      body=_activity(context);
    }else if(showingForecast){
      body=_forecast(context);
    }else if(!wide){
      body=_calendar(context,wide:false);
    }else{
      final selected=_selectedDay();
      body=Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Expanded(flex:3,child:_calendar(context,wide:true)),
        SizedBox(
          width:380,
          child:Card(
            margin:const EdgeInsets.fromLTRB(4,10,10,10),
            child:selected==null
              ?const Center(child:Text('Select a day'))
              :SingleChildScrollView(padding:const EdgeInsets.all(12),child:_dayDetails(context,selected)),
          ),
        ),
      ]);
    }
    return Column(children:[
      _forecastModeSwitch(),
      Expanded(child:body),
    ]);
  }
}

class _ForecastMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final bool positive;
  final String? caption;

  const _ForecastMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.positive,
    this.caption,
  });

  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final accent=positive?scheme.tertiary:scheme.error;
    final muted=scheme.onSurfaceVariant;
    return SizedBox(
      width:170,
      child:Card(
        margin:EdgeInsets.zero,
        child:Padding(
          padding:EdgeInsets.all(11),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              Icon(icon,size:17,color:accent),
              SizedBox(width:6),
              Expanded(child:Text(label,style:TextStyle(color:muted,fontSize:11,fontWeight:FontWeight.w700))),
            ]),
            SizedBox(height:6),
            Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,color:accent)),
            if(caption!=null)...[
              SizedBox(height:2),
              Text(caption!,style:TextStyle(color:muted,fontSize:9.5)),
            ],
          ]),
        ),
      ),
    );
  }
}

class _ForecastBalanceChart extends StatelessWidget {
  final ForecastProjection projection;
  const _ForecastBalanceChart({required this.projection});

  @override Widget build(BuildContext context){
    final theme=Theme.of(context);
    final scheme=theme.colorScheme;
    final valid=projection.days.where((d)=>d.closingBalanceCents!=null).toList();
    if(valid.isEmpty){
      return Center(child:Text(
        'Add a balance check to start forecasting.',
        style:TextStyle(color:scheme.onSurfaceVariant),
      ));
    }
    return CustomPaint(
      painter:_ForecastBalancePainter(
        projection,
        border:theme.dividerColor,
        negative:scheme.error,
        secondary:scheme.secondary,
        positive:scheme.tertiary,
        muted:scheme.onSurfaceVariant,
      ),
      child:SizedBox.expand(),
    );
  }
}

class _ForecastBalancePainter extends CustomPainter {
  final ForecastProjection projection;
  final Color border;
  final Color negative;
  final Color secondary;
  final Color positive;
  final Color muted;

  _ForecastBalancePainter(
    this.projection, {
    required this.border,
    required this.negative,
    required this.secondary,
    required this.positive,
    required this.muted,
  });

  @override void paint(Canvas canvas,Size size){
    final valid=projection.days.where((d)=>d.closingBalanceCents!=null).toList();
    if(valid.isEmpty)return;

    var minValue=valid.first.closingBalanceCents!.toDouble();
    var maxValue=minValue;
    for(final d in valid.skip(1)){
      final v=d.closingBalanceCents!.toDouble();
      if(v<minValue)minValue=v;
      if(v>maxValue)maxValue=v;
    }
    final threshold=projection.thresholdCents.toDouble();
    if(threshold<minValue)minValue=threshold;
    if(threshold>maxValue)maxValue=threshold;
    if(maxValue==minValue){
      maxValue+=10000;
      minValue-=10000;
    }

    const left=8.0,right=8.0,top=10.0,bottom=18.0;
    final w=(size.width-left-right).clamp(1.0,double.infinity).toDouble();
    final h=(size.height-top-bottom).clamp(1.0,double.infinity).toDouble();
    double xFor(int index)=>left+(valid.length==1?0:w*index/(valid.length-1));
    double yFor(double value)=>top+h-(value-minValue)/(maxValue-minValue)*h;

    final grid=Paint()
      ..color=border.withValues(alpha:0.65)
      ..strokeWidth=1;
    for(var i=0;i<=4;i++){
      final y=top+h*i/4;
      canvas.drawLine(Offset(left,y),Offset(left+w,y),grid);
    }

    final thresholdPaint=Paint()
      ..color=negative.withValues(alpha:0.65)
      ..strokeWidth=1.2;
    final thresholdY=yFor(threshold);
    canvas.drawLine(Offset(left,thresholdY),Offset(left+w,thresholdY),thresholdPaint);

    final resetPaint=Paint()
      ..color=secondary.withValues(alpha:0.45)
      ..strokeWidth=1;
    for(var i=0;i<valid.length;i++){
      if(valid[i].events.any((e)=>e.kind=='balance_anchor')){
        final x=xFor(i);
        canvas.drawLine(Offset(x,top),Offset(x,top+h),resetPaint);
        canvas.drawCircle(Offset(x,yFor(valid[i].closingBalanceCents!.toDouble())),3.5,Paint()..color=secondary);
      }
    }

    final path=Path();
    for(var i=0;i<valid.length;i++){
      final point=Offset(xFor(i),yFor(valid[i].closingBalanceCents!.toDouble()));
      if(i==0)path.moveTo(point.dx,point.dy);else path.lineTo(point.dx,point.dy);
    }
    canvas.drawPath(path,Paint()
      ..color=positive
      ..strokeWidth=2.3
      ..style=PaintingStyle.stroke
      ..strokeCap=StrokeCap.round
      ..strokeJoin=StrokeJoin.round);

    final labelStyle=TextStyle(color:muted,fontSize:9,fontWeight:FontWeight.w600);
    final startPainter=TextPainter(
      text:TextSpan(text:_dateText(projection.start),style:labelStyle),
      textDirection:TextDirection.ltr,
    )..layout();
    startPainter.paint(canvas,Offset(left,size.height-startPainter.height));

    final endPainter=TextPainter(
      text:TextSpan(text:_dateText(projection.end),style:labelStyle),
      textDirection:TextDirection.ltr,
    )..layout();
    endPainter.paint(canvas,Offset(size.width-right-endPainter.width,size.height-endPainter.height));
  }

  @override bool shouldRepaint(covariant _ForecastBalancePainter oldDelegate){
    return oldDelegate.projection!=projection;
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  const _Metric(this.label, this.value);
  @override
  Widget build(BuildContext context) => SizedBox(width: 150, child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label), Text(value, style: Theme.of(context).textTheme.titleLarge)]))));
}

const _paymentCategories=['Income','Housing','Utilities','Food','Transport','Insurance','Subscriptions','Savings','Debt','Health','Education','Other'];
const _paymentIconLabels=<String,String>{
  'repeat':'General','salary':'Salary / work','home':'Home','electricity':'Electricity','wifi':'Internet / Wi-Fi',
  'phone':'Phone','car':'Car / transport','groceries':'Groceries','streaming':'Streaming','insurance':'Insurance',
  'savings':'Savings','health':'Health','education':'Education','subscription':'Subscription','debt':'Debt / credit'
};

IconData _paymentIcon(String key){
  switch(key){
    case 'salary': return Icons.work_rounded;
    case 'home': return Icons.home_rounded;
    case 'electricity': return Icons.bolt_rounded;
    case 'wifi': return Icons.wifi_rounded;
    case 'phone': return Icons.phone_android_rounded;
    case 'car': return Icons.directions_car_rounded;
    case 'groceries': return Icons.shopping_basket_rounded;
    case 'streaming': return Icons.play_circle_fill_rounded;
    case 'insurance': return Icons.shield_rounded;
    case 'savings': return Icons.savings_rounded;
    case 'health': return Icons.health_and_safety_rounded;
    case 'education': return Icons.school_rounded;
    case 'subscription': return Icons.subscriptions_rounded;
    case 'debt': return Icons.credit_card_rounded;
    default: return Icons.repeat_rounded;
  }
}

class _RecurringTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _RecurringTab({super.key, required this.store, required this.onChanged});
  @override State<_RecurringTab> createState() => _RecurringTabState();
}
class _RecurringTabState extends State<_RecurringTab> {
  void beginEditById(int id){
    for(final r in widget.store.recurringPayments()){
      if(r.id==id){
        edit(r);
        return;
      }
    }
  }

  final name=TextEditingController(), amount=TextEditingController(), customEvery=TextEditingController(text:'1'), search=TextEditingController();
  int dueDay=1;
  String frequency='monthly', rule='next_working_day', customUnit='days', sortBy='next';
  String direction='out', category='Other', iconKey='repeat';
  DateTime? startDate, endDate;
  int? editingId;
  bool editingActive=true;
  static const freqs={'weekly':'Weekly','every_2_weeks':'Every 2 weeks','monthly':'Monthly','every_4_weeks':'Every 4 weeks','quarterly':'Quarterly','yearly':'Yearly','custom':'Custom','other':'Other'};
  static const categories=_paymentCategories;
  static const icons=_paymentIconLabels;

  @override void dispose(){name.dispose();amount.dispose();customEvery.dispose();search.dispose();super.dispose();}

  void edit(RecurringPayment r){
    name.text=r.name; amount.text=(r.amountCents.abs()/100).toStringAsFixed(2); customEvery.text=(r.customEvery??1).toString();
    setState((){editingId=r.id;editingActive=r.active;dueDay=r.dueDay??1;frequency=r.frequency;rule=r.workingDayRule;customUnit=r.customUnit??'days';startDate=r.startDate;endDate=r.endDate;direction=r.direction;category=r.category;iconKey=r.iconKey;});
  }

  void duplicate(RecurringPayment r){
    name.text='${r.name} copy'; amount.text=(r.amountCents.abs()/100).toStringAsFixed(2); customEvery.text=(r.customEvery??1).toString();
    setState((){editingId=null;editingActive=true;dueDay=r.dueDay??1;frequency=r.frequency;direction=r.direction;category=r.category;iconKey=r.iconKey;rule=defaultWorkingDayRuleForDirection(r.direction);customUnit=r.customUnit??'days';startDate=DateTime.now();endDate=r.endDate;});
  }

  void reset(){name.clear();amount.clear();customEvery.text='1';setState((){editingId=null;editingActive=true;dueDay=1;frequency='monthly';direction='out';category='Other';iconKey='repeat';rule='next_working_day';customUnit='days';startDate=null;endDate=null;});}
  Future<void> cancelEdit() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),
      content:const Text('Changes made to this recurring payment have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(ok==true)reset();
  }

  Future<void> pickStart() async {
    final x=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime(2100),initialDate:startDate??DateTime.now());
    if(x!=null)setState(()=>startDate=x);
  }

  Future<void> pickEnd() async {
    final x=await showDatePicker(context:context,firstDate:startDate??DateTime.now(),lastDate:DateTime(2100),initialDate:endDate??startDate??DateTime.now());
    if(x!=null)setState(()=>endDate=x);
  }

  RecurringPayment? draftRule(){
    final p=double.tryParse(amount.text.trim()), ce=int.tryParse(customEvery.text.trim());
    if(name.text.trim().isEmpty||p==null||p<0) return null;
    if(frequency!='monthly'&&startDate==null) return null;
    if((frequency=='custom'||frequency=='other')&&(ce==null||ce<=0)) return null;
    return RecurringPayment(
      id:editingId,name:name.text.trim(),amountCents:signedPaymentAmount((p.abs()*100).round(),direction),
      direction:direction,category:category,iconKey:iconKey,frequency:frequency,
      dueDay:frequency=='monthly'?dueDay:null,startDate:frequency=='monthly'?(startDate??DateTime.now()):startDate,
      endDate:endDate,workingDayRule:rule,customEvery:(frequency=='custom'||frequency=='other')?ce:null,customUnit:(frequency=='custom'||frequency=='other')?customUnit:null,active:editingActive,
    );
  }

  List<DateTime> previewDates(RecurringPayment r,{int count=3}){
    final now=day(DateTime.now());
    final holidays=holidaysForRange(now,now.add(const Duration(days:1100)),widget.store.region,widget.store.holidays());
    final events=recurringOccurrences(r,now,now.add(const Duration(days:1100)),holidays);
    return events.take(count).map((e)=>e.date).toList();
  }

  DateTime freezeHistory(RecurringPayment r){
    final through=day(DateTime.now()).subtract(const Duration(days:1));
    final start=r.frozenThrough?.add(const Duration(days:1)) ?? r.startDate ?? DateTime(2000,1,1);
    if(start.isAfter(through)){
      widget.store.freezeRecurringHistory(r,const <PaymentOccurrence>[],through);
      return through;
    }
    final holidays=holidaysForRange(start,through,widget.store.region,widget.store.holidays());
    final events=recurringOccurrences(r,start,through,holidays);
    final snapshots=events.map((e)=>PaymentOccurrence(
      recurringPaymentId:r.id,date:e.date,name:r.name,amountCents:e.amountCents,
      direction:r.direction,category:r.category,iconKey:r.iconKey,
    ));
    widget.store.freezeRecurringHistory(r,snapshots,through);
    return through;
  }

  void save(){
    final item=draftRule();
    if(item==null){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Check the payment name, amount and schedule.')));
      return;
    }
    if(editingId==null){
      widget.store.addRecurring(item);
    }else{
      final old=widget.store.recurringPayments().firstWhere((r)=>r.id==editingId);
      final through=freezeHistory(old);
      widget.store.updateRecurring(item.copyWith(frozenThrough:through));
    }
    widget.onChanged(); reset();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Saved')));
  }

  Future<void> remove(RecurringPayment r) async {
    if(r.id==null)return;
    freezeHistory(r);
    widget.store.deleteRecurring(r.id!);
    widget.onChanged(); setState((){});
    final messenger=ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content:const Text('Recurring payment deleted'),
      action:SnackBarAction(label:'Undo',onPressed:(){
        widget.store.addRecurring(RecurringPayment(
          name:r.name,amountCents:r.amountCents,direction:r.direction,category:r.category,iconKey:r.iconKey,
          frequency:r.frequency,dueDay:r.dueDay,startDate:DateTime.now(),
          endDate:r.endDate,workingDayRule:r.workingDayRule,customEvery:r.customEvery,customUnit:r.customUnit,active:r.active,
        ));
        widget.onChanged();if(mounted)setState((){});
      }),
    ));
  }

  @override Widget build(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final itemRadius=layout.id==0?12.0:(layout.buttonRadius*0.72).clamp(2.0,18.0).toDouble();

    var rows=widget.store.recurringPayments().where((r)=>r.name.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
    DateTime? nextDate(RecurringPayment r){final p=previewDates(r,count:1);return p.isEmpty?null:p.first;}
    rows.sort((a,b){
      if(sortBy=='name') return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if(sortBy=='amount') return a.amountCents.abs().compareTo(b.amountCents.abs());
      final ad=nextDate(a),bd=nextDate(b);
      if(ad==null&&bd==null)return a.name.compareTo(b.name);
      if(ad==null)return 1;if(bd==null)return -1;return ad.compareTo(bd);
    });
    final draft=draftRule();
    final preview=draft==null?<DateTime>[]:previewDates(draft);
    return ListView(padding:EdgeInsets.all(12),children:[
      Card(child:Padding(padding:EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(editingId==null?'Add recurring payment':'Edit recurring payment',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold)),
        SizedBox(height:8),TextField(controller:name,decoration:InputDecoration(labelText:'Payment name'),onChanged:(_)=>setState((){})),
        SizedBox(height:8),
        DropdownButtonFormField<String>(
          value:direction,
          decoration:InputDecoration(labelText:'Payment direction'),
          items:const[
            DropdownMenuItem(value:'in',child:Text('Money in')),
            DropdownMenuItem(value:'out',child:Text('Money out')),
          ],
          onChanged:(v)=>setState((){
            direction=v!;
            rule=defaultWorkingDayRuleForDirection(direction);
            if(category=='Other'&&direction=='in'){category='Income';iconKey='salary';}
          }),
        ),
        SizedBox(height:8),
        TextField(controller:amount,keyboardType:TextInputType.numberWithOptions(decimal:true,signed:false),decoration:InputDecoration(labelText:'Amount $_currencySymbol',helperText:'Enter a positive amount. Money Calendar applies ${direction=='in'?'+':'−'} automatically.'),onChanged:(_)=>setState((){})),
        SizedBox(height:8),
        Row(children:[
          Expanded(child:DropdownButtonFormField<String>(
            value:category,
            decoration:InputDecoration(labelText:'Category'),
            items:[for(final c in categories)DropdownMenuItem(value:c,child:Text(c))],
            onChanged:(v)=>setState(()=>category=v!),
          )),
          SizedBox(width:8),
          Expanded(child:DropdownButtonFormField<String>(
            value:iconKey,
            decoration:InputDecoration(labelText:'Icon'),
            items:[for(final e in icons.entries)DropdownMenuItem(value:e.key,child:Row(children:[Icon(_paymentIcon(e.key),size:18),SizedBox(width:8),Flexible(child:Text(e.value,overflow:TextOverflow.ellipsis))]))],
            onChanged:(v)=>setState(()=>iconKey=v!),
          )),
        ]),
        SizedBox(height:8),DropdownButtonFormField<String>(value:frequency,decoration:InputDecoration(labelText:'Repeat'),items:[for(final e in freqs.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:(v)=>setState(()=>frequency=v!)),
        if(frequency=='monthly')DropdownButtonFormField<int>(value:dueDay,decoration:InputDecoration(labelText:'Due day'),items:[for(var i=1;i<=31;i++)DropdownMenuItem(value:i,child:Text('Day $i'))],onChanged:(v)=>setState(()=>dueDay=v!)),
        if(frequency!='monthly')OutlinedButton.icon(onPressed:pickStart,icon:Icon(Icons.calendar_today),label:Text(startDate==null?'Choose known / first payment date':'First payment: ${_dateText(startDate!)}')),
        if(frequency=='custom'||frequency=='other')...[
          SizedBox(height:8),
          Row(children:[Expanded(child:TextField(controller:customEvery,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:'Every'),onChanged:(_)=>setState((){}))),SizedBox(width:8),Expanded(child:DropdownButtonFormField<String>(value:customUnit,decoration:InputDecoration(labelText:'Unit'),items:const[DropdownMenuItem(value:'days',child:Text('Days')),DropdownMenuItem(value:'weeks',child:Text('Weeks')),DropdownMenuItem(value:'months',child:Text('Months'))],onChanged:(v)=>setState(()=>customUnit=v!)))])
        ],
        SizedBox(height:8),DropdownButtonFormField<String>(value:rule,decoration:InputDecoration(labelText:'Working-day rule',helperText:direction=='in'?'Default: previous working day':'Default: next working day'),items:const[
          DropdownMenuItem(value:'exact',child:Text('Exact date')),DropdownMenuItem(value:'next_working_day',child:Text('Next working day')),DropdownMenuItem(value:'previous_working_day',child:Text('Previous working day')),DropdownMenuItem(value:'first_working_day',child:Text('First working day')),DropdownMenuItem(value:'last_working_day',child:Text('Last working day'))
        ],onChanged:(v)=>setState(()=>rule=v!)),
        OutlinedButton.icon(onPressed:pickEnd,icon:Icon(Icons.event_busy),label:Text(endDate==null?'Optional end date':'Ends: ${_dateText(endDate!)}')),
        if(endDate!=null)TextButton(onPressed:()=>setState(()=>endDate=null),child:Text('Remove end date')),
        if(preview.isNotEmpty)Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Next dates: ${preview.map(_dateText).join(' • ')}')),
        SizedBox(height:8),FilledButton(onPressed:save,child:Text(editingId==null?'Add payment':'Save changes')),if(editingId!=null)TextButton(onPressed:cancelEdit,child:Text('Cancel'))
      ]))),
      Row(children:[
        Expanded(child:TextField(controller:search,decoration:InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search recurring payments'),onChanged:(_)=>setState((){}))),
        SizedBox(width:8),
        DropdownButton<String>(value:sortBy,items:const[
          DropdownMenuItem(value:'next',child:Text('Next date')),DropdownMenuItem(value:'name',child:Text('Name')),DropdownMenuItem(value:'amount',child:Text('Amount'))
        ],onChanged:(v)=>setState(()=>sortBy=v!))
      ]),
      for(final r in rows)Card(child:ListTile(
        leading:Container(
          width:42,height:42,
          decoration:BoxDecoration(
            color:(r.direction=='in'?colors.positive:colors.negative).withValues(alpha:0.12),
            borderRadius:BorderRadius.circular(itemRadius),
          ),
          child:Icon(_paymentIcon(r.iconKey),color:r.direction=='in'?colors.positive:colors.negative),
        ),
        title:Text(r.name,style:TextStyle(decoration:r.active?null:TextDecoration.lineThrough)),
        subtitle:Text('${r.direction=='in'?'Money in':'Money out'} • ${r.category}\n${_money(r.amountCents)} • ${_frequencyText(r)} • ${nextDate(r)==null?'No future payment':'Next ${_dateText(nextDate(r)!)}'}',style:TextStyle(color:r.active?null:colors.muted)),
        isThreeLine:true,
        trailing:PopupMenuButton<String>(
          onSelected:(v){
            if(v=='toggle'){
              final through=freezeHistory(r);
              widget.store.updateRecurring(r.copyWith(active:!r.active,frozenThrough:through));
              widget.onChanged();setState((){});
            }
            if(v=='edit')edit(r);if(v=='duplicate')duplicate(r);if(v=='delete')remove(r);
          },
          itemBuilder:(context)=>[
            PopupMenuItem(value:'toggle',child:Text(r.active?'Pause':'Resume')),
            PopupMenuItem(value:'edit',child:Text('Edit')),
            PopupMenuItem(value:'duplicate',child:Text('Duplicate')),
            PopupMenuItem(value:'delete',child:Text('Delete')),
          ],
        )
      ))
    ]);
  }
}

class _ReconcileTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _ReconcileTab({super.key, required this.store, required this.onChanged});
  @override State<_ReconcileTab> createState()=>_ReconcileTabState();
}

class _ReconcileTabState extends State<_ReconcileTab>{
  DateTime date=day(DateTime.now());
  final Map<int,TextEditingController> _values={};

  @override void initState(){
    super.initState();
    _loadForDate(date,notify:false);
  }

  @override void dispose(){
    for(final c in _values.values)c.dispose();
    super.dispose();
  }

  String _kindForType(String type) =>
      const {'credit_card','loan','other_liability'}.contains(type)?'liability':'cash';

  String _typeLabel(String type){
    switch(type){
      case 'current': return 'Current account';
      case 'savings': return 'Savings';
      case 'cash': return 'Cash';
      case 'credit_card': return 'Credit card';
      case 'loan': return 'Loan';
      case 'other_asset': return 'Other cash / asset';
      case 'other_liability': return 'Other liability';
      default: return 'Other';
    }
  }

  IconData _accountIcon(FinanceAccount account){
    switch(account.accountType){
      case 'savings': return Icons.savings_rounded;
      case 'cash': return Icons.payments_rounded;
      case 'credit_card': return Icons.credit_card_rounded;
      case 'loan': return Icons.account_balance_rounded;
      default: return account.isLiability?Icons.receipt_long_rounded:Icons.account_balance_wallet_rounded;
    }
  }

  TextEditingController _controllerFor(FinanceAccount account){
    final id=account.id!;
    return _values.putIfAbsent(id,()=>TextEditingController());
  }

  int? _signedCents(FinanceAccount account){
    if(account.id==null)return null;
    final raw=double.tryParse(_controllerFor(account).text.trim());
    if(raw==null||raw<0)return null;
    final cents=(raw*100).round().abs();
    return account.isLiability?-cents:cents;
  }

  int get _availableCash => widget.store.balanceAccounts()
      .where((a)=>!a.isLiability)
      .fold<int>(0,(sum,a)=>sum+(_signedCents(a)??0));

  int get _liabilities => widget.store.balanceAccounts()
      .where((a)=>a.isLiability)
      .fold<int>(0,(sum,a)=>sum+(_signedCents(a)?.abs()??0));

  int get _netPosition => _availableCash-_liabilities;

  String? _debtName(int? id){
    if(id==null)return null;
    for(final d in widget.store.debts()){
      if(d.id==id)return d.name;
    }
    return null;
  }

  void _loadForDate(DateTime d,{bool notify=true}){
    date=day(d);
    final entries=widget.store.accountEntriesForDate(date);
    final byId=<int,BalanceAccountEntry>{
      for(final e in entries)if(e.accountId!=null)e.accountId!:e
    };
    final debts=widget.store.debts();
    for(final account in widget.store.balanceAccounts()){
      if(account.id==null)continue;
      final c=_controllerFor(account);
      final entry=byId[account.id!];
      if(entry!=null){
        c.text=(entry.amountCents.abs()/100).toStringAsFixed(2);
      }else{
        c.clear();
        if(account.isLiability&&account.linkedDebtId!=null&&sameDay(date,DateTime.now())){
          for(final debt in debts){
            if(debt.id==account.linkedDebtId){
              c.text=(debtOutstandingAt(debt,date)/100).toStringAsFixed(2);
              break;
            }
          }
        }
      }
    }
    if(notify&&mounted)setState((){});
  }

  void beginForDate(DateTime d)=>_loadForDate(d);

  Future<void> editAccount([FinanceAccount? existing]) async {
    final name=TextEditingController(text:existing?.name??'');
    var type=existing?.accountType??'current';
    var kind=existing?.accountKind??_kindForType(type);
    var debtChoice=existing?.linkedDebtId?.toString()??'none';
    final debts=widget.store.debts();

    final saved=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text(existing==null?'Add account':'Edit account'),
        content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:name,decoration:const InputDecoration(labelText:'Account name'),autofocus:existing==null),
          const SizedBox(height:10),
          DropdownButtonFormField<String>(
            value:type,
            decoration:const InputDecoration(labelText:'Account type'),
            items:const[
              DropdownMenuItem(value:'current',child:Text('Current account')),
              DropdownMenuItem(value:'savings',child:Text('Savings')),
              DropdownMenuItem(value:'cash',child:Text('Cash')),
              DropdownMenuItem(value:'credit_card',child:Text('Credit card')),
              DropdownMenuItem(value:'loan',child:Text('Loan')),
              DropdownMenuItem(value:'other_asset',child:Text('Other cash / asset')),
              DropdownMenuItem(value:'other_liability',child:Text('Other liability')),
            ],
            onChanged:(v){
              if(v==null)return;
              setD((){
                type=v;
                kind=_kindForType(v);
                if(kind=='cash')debtChoice='none';
              });
            },
          ),
          const SizedBox(height:10),
          ListTile(
            contentPadding:EdgeInsets.zero,
            leading:Icon(kind=='liability'?Icons.remove_circle_outline:Icons.add_circle_outline),
            title:Text(kind=='liability'?'Liability':'Available cash'),
            subtitle:Text(kind=='liability'
              ?'Entered as a positive amount owed; Money Calendar handles the sign.'
              :'Included in the cash balance used by the Calendar.'),
          ),
          if(kind=='liability')DropdownButtonFormField<String>(
            value:debtChoice,
            decoration:const InputDecoration(labelText:'Linked debt (optional)'),
            items:[
              const DropdownMenuItem(value:'none',child:Text('Not linked')),
              for(final d in debts)
                if(d.id!=null)DropdownMenuItem(value:d.id.toString(),child:Text(d.name)),
            ],
            onChanged:(v){if(v!=null)setD(()=>debtChoice=v);},
          ),
        ]))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(
            onPressed:(){
              final trimmed=name.text.trim();
              if(trimmed.isEmpty)return;
              final linked=debtChoice=='none'?null:int.tryParse(debtChoice);
              if(linked!=null&&widget.store.balanceAccounts().any((a)=>a.id!=existing?.id&&a.linkedDebtId==linked)){
                ScaffoldMessenger.of(this.context).showSnackBar(const SnackBar(content:Text('That debt is already linked to another account.')));
                return;
              }
              final account=FinanceAccount(
                id:existing?.id,
                name:trimmed,
                accountType:type,
                accountKind:kind,
                linkedDebtId:kind=='liability'?linked:null,
                active:true,
              );
              if(existing==null){
                widget.store.insertBalanceAccount(account);
              }else{
                widget.store.updateBalanceAccount(account);
              }
              Navigator.pop(dialogContext,true);
            },
            child:Text(existing==null?'Add':'Save'),
          ),
        ],
      )),
    );
    name.dispose();
    if(saved==true){
      _loadForDate(date,notify:false);
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Future<void> archiveAccount(FinanceAccount account) async {
    if(account.id==null)return;
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text('Remove ${account.name}?'),
        content:const Text('The account will stop appearing in new balance checks. Its historical balance-check entries will be kept.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Remove account')),
        ],
      ),
    );
    if(ok==true){
      widget.store.archiveBalanceAccount(account.id!);
      final c=_values.remove(account.id!);
      c?.dispose();
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Future<void> showDetails(BalanceAnchor anchor) async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final entries=widget.store.accountEntriesForDate(anchor.date);
    final cash=widget.store.availableCashForDate(anchor.date);
    final liabilities=widget.store.liabilitiesForDate(anchor.date);
    final net=widget.store.netPositionForDate(anchor.date);
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text('Balance check • ${_dateText(anchor.date)}'),
        content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          if(entries.isEmpty)Text('No individual account details were stored for this older balance.'),
          for(final e in entries)ListTile(
            dense:true,
            leading:Icon(e.isLiability?Icons.remove_circle_outline:Icons.account_balance_wallet_outlined),
            title:Text(e.accountName),
            subtitle:Text(e.isLiability?'Liability • ${_typeLabel(e.accountType)}':'Available cash • ${_typeLabel(e.accountType)}'),
            trailing:Text(
              _money(e.amountCents.abs()),
              style:TextStyle(fontWeight:FontWeight.w800,color:e.isLiability?colors.negative:colors.positive),
            ),
          ),
          Divider(),
          ListTile(title:Text('Available cash'),trailing:_moneyValue(context,cash,positiveGreen:true)),
          ListTile(title:Text('Liabilities'),trailing:Text(_money(liabilities),style:TextStyle(color:colors.negative,fontWeight:FontWeight.w800))),
          ListTile(title:Text('Net position'),trailing:_moneyValue(context,net,positiveGreen:true)),
          Padding(
            padding:EdgeInsets.only(top:6),
            child:Text('The Calendar uses Available cash as the balance anchor.',style:TextStyle(fontSize:11,color:colors.muted)),
          ),
        ]))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext),child:Text('Close')),
          if(entries.isNotEmpty)FilledButton(
            onPressed:(){Navigator.pop(dialogContext);_loadForDate(anchor.date);},
            child:Text('Edit balance check'),
          ),
        ],
      ),
    );
  }

  Future<void> save() async {
    final accounts=widget.store.balanceAccounts();
    if(accounts.isEmpty){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Add at least one account first.')));
      return;
    }
    if(accounts.any((a)=>_signedCents(a)==null)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a valid positive balance or amount owed for every account.')));
      return;
    }
    if(widget.store.hasAnchorOn(date)){
      final ok=await showDialog<bool>(
        context:context,
        builder:(dialogContext)=>AlertDialog(
          title:const Text('Replace balance check?'),
          content:Text('A balance check already exists for ${_dateText(date)}. Replace it with these figures?'),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Replace')),
          ],
        ),
      );
      if(ok!=true)return;
    }

    widget.store.saveBalanceCheck(date,[
      for(final account in accounts)
        BalanceAccountEntry(
          accountId:account.id,
          date:date,
          accountType:account.accountType,
          accountName:account.name,
          accountKind:account.accountKind,
          amountCents:_signedCents(account)!,
        )
    ]);
    widget.onChanged();
    if(mounted){
      setState((){});
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Balance check saved')));
    }
  }

  @override Widget build(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final panelRadius=layout.id==0?14.0:layout.radius.clamp(4.0,28.0).toDouble();
    final itemRadius=layout.id==0?12.0:(layout.buttonRadius*0.72).clamp(2.0,18.0).toDouble();

    final accounts=widget.store.balanceAccounts();
    return ListView(padding:EdgeInsets.all(12),children:[
      Text('Accounts & Balance',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w900)),
      SizedBox(height:4),
      Text('Keep your spendable cash separate from money you owe.',style:TextStyle(color:colors.muted)),
      SizedBox(height:12),

      Card(child:Padding(padding:EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text('Saved accounts',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900))),
          FilledButton.tonalIcon(onPressed:()=>editAccount(),icon:Icon(Icons.add),label:Text('Add account')),
        ]),
        if(accounts.isEmpty)
          Padding(
            padding:EdgeInsets.symmetric(vertical:18),
            child:Text('Add your current account, savings, cash, credit cards or loans once. They will then appear automatically in every balance check.',textAlign:TextAlign.center,style:TextStyle(color:colors.muted)),
          ),
        for(final account in accounts)ListTile(
          contentPadding:EdgeInsets.zero,
          leading:Container(
            width:42,height:42,
            decoration:BoxDecoration(
              color:(account.isLiability?colors.negative:colors.positive).withValues(alpha:0.12),
              borderRadius:BorderRadius.circular(itemRadius),
            ),
            child:Icon(_accountIcon(account),color:account.isLiability?colors.negative:colors.positive),
          ),
          title:Text(account.name,style:TextStyle(fontWeight:FontWeight.w800)),
          subtitle:Text(
            account.isLiability
              ?'Liability • ${_typeLabel(account.accountType)}${account.linkedDebtId==null?'':' • linked to ${_debtName(account.linkedDebtId)??'debt'}'}'
              :'Available cash • ${_typeLabel(account.accountType)}',
          ),
          trailing:PopupMenuButton<String>(
            onSelected:(v){if(v=='edit')editAccount(account);if(v=='remove')archiveAccount(account);},
            itemBuilder:(context)=>const[
              PopupMenuItem(value:'edit',child:Text('Edit account')),
              PopupMenuItem(value:'remove',child:Text('Remove account')),
            ],
          ),
        ),
      ]))),
      SizedBox(height:10),

      Card(child:Padding(padding:EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Balance check',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
        SizedBox(height:3),
        Text('Update the real amounts. Liabilities are entered as positive amounts owed.',style:TextStyle(color:colors.muted)),
        SizedBox(height:10),
        OutlinedButton.icon(
          onPressed:()async{
            final x=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime(2100),initialDate:date);
            if(x!=null)_loadForDate(x);
          },
          icon:Icon(Icons.calendar_today),
          label:Text(_dateText(date)),
        ),
        if(accounts.isEmpty)
          Padding(padding:EdgeInsets.all(18),child:Text('Add a saved account above to start a balance check.',textAlign:TextAlign.center))
        else
          for(final account in accounts)Card(
            child:Padding(
              padding:EdgeInsets.all(10),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Row(children:[
                  Icon(_accountIcon(account),size:19,color:account.isLiability?colors.negative:colors.positive),
                  SizedBox(width:7),
                  Expanded(child:Text(account.name,style:TextStyle(fontWeight:FontWeight.w800))),
                  Text(account.isLiability?'LIABILITY':'CASH',style:TextStyle(fontSize:9,fontWeight:FontWeight.w900,color:account.isLiability?colors.negative:colors.positive)),
                ]),
                SizedBox(height:8),
                TextField(
                  controller:_controllerFor(account),
                  keyboardType:TextInputType.numberWithOptions(decimal:true,signed:false),
                  decoration:InputDecoration(
                    labelText:account.isLiability?'Amount owed $_currencySymbol':'Current balance $_currencySymbol',
                    helperText:account.isLiability?'Enter the amount owed as a positive number.':null,
                  ),
                  onChanged:(_)=>setState((){}),
                ),
              ]),
            ),
          ),
        if(accounts.isNotEmpty)...[
          SizedBox(height:8),
          Container(
            padding:EdgeInsets.all(12),
            decoration:BoxDecoration(color:colors.surfaceAlt,borderRadius:BorderRadius.circular(panelRadius),border:Border.all(color:colors.border)),
            child:Column(children:[
              Row(children:[Expanded(child:Text('Available cash',style:TextStyle(fontWeight:FontWeight.w800))),Text(_money(_availableCash),style:TextStyle(color:colors.positive,fontWeight:FontWeight.w900))]),
              SizedBox(height:6),
              Row(children:[Expanded(child:Text('Liabilities',style:TextStyle(fontWeight:FontWeight.w800))),Text(_money(_liabilities),style:TextStyle(color:colors.negative,fontWeight:FontWeight.w900))]),
              Divider(height:18),
              Row(children:[Expanded(child:Text('Net position',style:TextStyle(fontWeight:FontWeight.w900))),_moneyValue(context,_netPosition,positiveGreen:true)]),
              SizedBox(height:5),
              Align(alignment:Alignment.centerLeft,child:Text('Calendar projections start from Available cash, not from Net position.',style:TextStyle(fontSize:10.5,color:colors.muted))),
            ]),
          ),
          SizedBox(height:10),
          FilledButton.icon(onPressed:save,icon:Icon(Icons.check),label:Text('Save balance check')),
        ],
      ]))),
      SizedBox(height:12),

      Text('Balance check history',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w900)),
      for(final anchor in widget.store.anchors().reversed)ListTile(
        onTap:()=>showDetails(anchor),
        leading:Icon(Icons.history),
        title:Text(_dateText(anchor.date)),
        subtitle:Text('Available cash anchor • tap for account details'),
        trailing:_moneyValue(context,anchor.totalCents,positiveGreen:true),
      ),
    ]);
  }
}

class _DebtsTab extends StatefulWidget{
  final LocalDatabase store; final VoidCallback onChanged;
  const _DebtsTab({super.key, required this.store, required this.onChanged});
  @override State<_DebtsTab> createState()=>_DebtsTabState();
}
class _DebtsTabState extends State<_DebtsTab>{
  void beginEditById(int id){
    for(final d in widget.store.debts()){
      if(d.id==id){
        editDebt(d);
        return;
      }
    }
  }

  final name=TextEditingController(), total=TextEditingController(), payment=TextEditingController();
  String frequency='monthly'; DateTime first=DateTime.now(); int? editingId;

  void reset(){
    name.clear(); total.clear(); payment.clear();
    setState((){frequency='monthly';first=DateTime.now();editingId=null;});
  }
  Future<void> cancelDebtEdit() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),content:const Text('Changes made to this debt have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(ok==true)reset();
  }

  void editDebt(Debt d){
    name.text=d.name;
    total.text=(d.originalBalanceCents/100).toStringAsFixed(2);
    payment.text=(d.defaultPaymentCents/100).toStringAsFixed(2);
    setState((){frequency=d.paymentFrequency;first=d.paymentStartDate;editingId=d.id;});
  }

  void saveDebt(){
    final t=double.tryParse(total.text),p=double.tryParse(payment.text);
    if(name.text.trim().isEmpty||t==null||p==null||t<=0||p<=0){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Enter a debt name, total owed and a default payment greater than zero.')));
      return;
    }
    if(editingId==null){
      widget.store.insertDebt(name.text.trim(),(t*100).round(),(p*100).round(),paymentFrequency:frequency,paymentStartDate:first);
    } else {
      final old=widget.store.debts().firstWhere((d)=>d.id==editingId);
      widget.store.updateDebt(Debt(
        id:old.id,
        name:name.text.trim(),
        originalBalanceCents:(t*100).round(),
        defaultPaymentCents:(p*100).round(),
        paymentFrequency:frequency,
        paymentStartDate:first,
        customEvery:old.customEvery,
        customUnit:old.customUnit,
        active:old.active,
        repayments:old.repayments,
        paymentChanges:old.paymentChanges,
        balanceAnchors:old.balanceAnchors,
      ));
    }
    widget.onChanged(); reset();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Saved')));
  }

  Future<void> deleteDebt(Debt d) async {
    if(d.id==null)return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('Delete ${d.name}?'),
      content:const Text('This also deletes its recorded payments, future payment changes and debt balance corrections.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Delete'))
      ]
    ));
    if(ok==true){
      widget.store.deleteDebt(d.id!);widget.onChanged();if(editingId==d.id)reset();setState((){});
      final messenger=ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content:const Text('Debt deleted'),action:SnackBarAction(label:'Undo',onPressed:(){
        final newId=widget.store.insertDebt(d.name,d.originalBalanceCents,d.defaultPaymentCents,paymentFrequency:d.paymentFrequency,paymentStartDate:d.paymentStartDate,customEvery:d.customEvery,customUnit:d.customUnit);
        for(final p in d.repayments)widget.store.insertRepayment(newId,p.date,p.amountCents,status:p.status);
        for(final c in d.paymentChanges)widget.store.upsertDebtPaymentChange(newId,c.effectiveDate,c.paymentCents);
        for(final a in d.balanceAnchors)widget.store.upsertDebtBalanceAnchor(newId,a.date,a.balanceCents,note:a.note);
        widget.onChanged();if(mounted)setState((){});
      })));
    }
  }

  Future<void> recordDebtPayment(Debt d,{bool extra=false}) async {
    if(d.id==null)return;
    var paymentDate=day(DateTime.now());
    final amount=TextEditingController(
      text:extra?'':(d.defaultPaymentCents/100).toStringAsFixed(2),
    );
    final saved=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text(extra?'Record extra payment • ${d.name}':'Record payment • ${d.name}'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(
            controller:amount,
            keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:false),
            decoration:InputDecoration(
              labelText:'Amount $_currencySymbol',
              helperText:extra
                ?'This is an actual extra payment and will reduce all later projections.'
                :'Only recorded payments reduce the current debt balance.',
            ),
          ),
          const SizedBox(height:10),
          SizedBox(
            width:double.infinity,
            child:OutlinedButton.icon(
              onPressed:()async{
                final x=await showDatePicker(
                  context:dialogContext,
                  firstDate:DateTime(2000),
                  lastDate:day(DateTime.now()),
                  initialDate:paymentDate,
                );
                if(x!=null)setD(()=>paymentDate=x);
              },
              icon:const Icon(Icons.calendar_today),
              label:Text(_dateText(paymentDate)),
            ),
          ),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(
            onPressed:(){
              final value=double.tryParse(amount.text.trim());
              if(value==null||value<=0)return;
              widget.store.upsertRepayment(
                d.id!,
                paymentDate,
                (value*100).round(),
                status:extra?'extra':'recorded',
              );
              Navigator.pop(dialogContext,true);
            },
            child:const Text('Record'),
          ),
        ],
      )),
    );
    amount.dispose();
    if(saved==true){
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Future<void> changeFutureDebtPayment(Debt d) async {
    if(d.id==null)return;
    final plan=plannedDebtPayments(d,DateTime.now());
    if(plan.isEmpty){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('There are no future payments to change.')));
      return;
    }
    final choices=plan.take(24).toList();
    var effectiveDate=choices.first.date;
    final amount=TextEditingController(text:(choices.first.amountCents/100).toStringAsFixed(2));
    final saved=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text('Change future payment • ${d.name}'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          DropdownButtonFormField<DateTime>(
            value:effectiveDate,
            decoration:const InputDecoration(labelText:'Apply from payment date'),
            items:[
              for(final p in choices)
                DropdownMenuItem(value:p.date,child:Text('${_dateText(p.date)} • ${_money(p.amountCents)}'))
            ],
            onChanged:(v){
              if(v==null)return;
              setD((){
                effectiveDate=v;
                final selected=choices.firstWhere((x)=>sameDay(x.date,v));
                amount.text=(selected.amountCents/100).toStringAsFixed(2);
              });
            },
          ),
          const SizedBox(height:10),
          TextField(
            controller:amount,
            keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:false),
            decoration:InputDecoration(
              labelText:'New regular payment $_currencySymbol',
              helperText:'This amount applies from the selected date onward. Recorded earlier payments are unchanged.',
            ),
          ),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          if(d.paymentChanges.any((c)=>sameDay(c.effectiveDate,effectiveDate)))
            TextButton(
              onPressed:(){
                widget.store.deleteDebtPaymentChange(d.id!,effectiveDate);
                Navigator.pop(dialogContext,true);
              },
              child:const Text('Remove change'),
            ),
          FilledButton(
            onPressed:(){
              final value=double.tryParse(amount.text.trim());
              if(value==null||value<=0)return;
              widget.store.upsertDebtPaymentChange(d.id!,effectiveDate,(value*100).round());
              Navigator.pop(dialogContext,true);
            },
            child:const Text('Apply'),
          ),
        ],
      )),
    );
    amount.dispose();
    if(saved==true){
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Future<void> updateDebtBalance(Debt d) async {
    if(d.id==null)return;
    var balanceDate=day(DateTime.now());
    final current=debtOutstandingAt(d,balanceDate);
    final amount=TextEditingController(text:(current/100).toStringAsFixed(2));
    final saved=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setD)=>AlertDialog(
        title:Text('Update current balance • ${d.name}'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(
            controller:amount,
            keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:false),
            decoration:InputDecoration(
              labelText:'Amount currently owed $_currencySymbol',
              helperText:'Use the lender’s real balance. This resets the debt calculation from this date.',
            ),
          ),
          const SizedBox(height:10),
          SizedBox(
            width:double.infinity,
            child:OutlinedButton.icon(
              onPressed:()async{
                final x=await showDatePicker(
                  context:dialogContext,
                  firstDate:DateTime(2000),
                  lastDate:day(DateTime.now()),
                  initialDate:balanceDate,
                );
                if(x!=null)setD(()=>balanceDate=x);
              },
              icon:const Icon(Icons.calendar_today),
              label:Text(_dateText(balanceDate)),
            ),
          ),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(
            onPressed:(){
              final value=double.tryParse(amount.text.trim());
              if(value==null||value<0)return;
              widget.store.upsertDebtBalanceAnchor(
                d.id!,
                balanceDate,
                (value*100).round(),
                note:'Manual current balance',
              );
              Navigator.pop(dialogContext,true);
            },
            child:const Text('Update balance'),
          ),
        ],
      )),
    );
    amount.dispose();
    if(saved==true){
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Future<void> deleteRecordedDebtPayment(Debt d,DebtRepayment p) async {
    if(d.id==null)return;
    final ok=await showDialog<bool>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:const Text('Delete recorded payment?'),
        content:Text('${_dateText(p.date)} • ${_money(p.amountCents)}'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Delete')),
        ],
      ),
    );
    if(ok==true){
      widget.store.deleteRepayment(d.id!,p.date);
      widget.onChanged();
      if(mounted)setState((){});
    }
  }

  Widget debtCard(Debt d){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final now=DateTime.now();
    final p=projectDebt(d,now);
    final recorded=recordedDebtPayments(d,now).reversed.toList();
    final last=p.futurePayments.isEmpty?0:p.futurePayments.last.amountCents;
    final repaid=(d.originalBalanceCents-p.outstandingCents).clamp(0,d.originalBalanceCents).toInt();
    final latestAnchor=latestDebtBalanceAnchor(d,now);
    return Card(child:Padding(padding:EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(d.name,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold))),
        IconButton(icon:Icon(Icons.edit_outlined),tooltip:'Edit debt',onPressed:()=>editDebt(d)),
        IconButton(icon:Icon(Icons.delete_outline),tooltip:'Delete debt',onPressed:()=>deleteDebt(d)),
      ]),
      if(p.outstandingCents==0)Chip(label:Text('Paid off')),
      Row(children:[Text('Current amount owed: '),_moneyValue(context,p.outstandingCents)]),
      if(latestAnchor!=null)
        Text('Balance last corrected ${_dateText(latestAnchor.date)}',style:TextStyle(fontSize:11,color:colors.muted)),
      Padding(
        padding:EdgeInsets.symmetric(vertical:6),
        child:LinearProgressIndicator(
          value:d.originalBalanceCents<=0?0.0:(repaid/d.originalBalanceCents).clamp(0.0,1.0).toDouble(),
        ),
      ),
      Row(children:[_moneyValue(context,repaid),Text(' recorded reduction from ${_money(d.originalBalanceCents)}')]),
      SizedBox(height:4),
      Row(children:[Text('Base regular payment: '),_moneyValue(context,d.defaultPaymentCents),Text(' • ${_debtFrequencyText(d.paymentFrequency)}')]),
      Text('Future planned payments: ${p.futurePayments.length}'),
      Text('Estimated payoff: ${p.payoffDate==null?'—':'${_payoffDuration(p.payoffDate!)} • ${_dateText(p.payoffDate!)}'}'),
      Row(children:[Text('Estimated final payment: '),_moneyValue(context,last)]),
      SizedBox(height:5),
      Text(
        'Estimate uses principal only and excludes future interest and fees.',
        style:TextStyle(fontSize:11,color:colors.muted),
      ),
      SizedBox(height:10),
      if(p.outstandingCents>0)Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.tonalIcon(
          onPressed:()=>recordDebtPayment(d),
          icon:Icon(Icons.check_circle_outline),
          label:Text('Record payment'),
        ),
        OutlinedButton.icon(
          onPressed:()=>recordDebtPayment(d,extra:true),
          icon:Icon(Icons.add_card),
          label:Text('Extra payment'),
        ),
        OutlinedButton.icon(
          onPressed:()=>changeFutureDebtPayment(d),
          icon:Icon(Icons.edit_calendar_outlined),
          label:Text('Change future payment'),
        ),
        OutlinedButton.icon(
          onPressed:()=>updateDebtBalance(d),
          icon:Icon(Icons.sync_alt),
          label:Text('Update current balance'),
        ),
      ]),
      if(recorded.isNotEmpty)ExpansionTile(
        title:Text('Recorded payments (${recorded.length})'),
        children:[
          for(final x in recorded)ListTile(
            dense:true,
            leading:Icon(x.isExtra?Icons.add_circle_outline:Icons.check_circle_outline,size:18,color:colors.positive),
            title:Text(_dateText(x.date)),
            subtitle:Text(x.isExtra?'Extra payment':'Recorded payment'),
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              _moneyValue(context,x.amountCents),
              PopupMenuButton<String>(
                onSelected:(v){if(v=='delete')deleteRecordedDebtPayment(d,x);},
                itemBuilder:(context)=>const[
                  PopupMenuItem(value:'delete',child:Text('Delete recorded payment')),
                ],
              ),
            ]),
          )
        ],
      ),
      ExpansionTile(title:Text('Future payments (${p.futurePayments.length})'),children:[
        for(final x in p.futurePayments)ListTile(
          dense:true,
          leading:Icon(x.overridden?Icons.edit_calendar_outlined:Icons.schedule,size:18),
          title:Text(_dateText(x.date)),
          subtitle:x.overridden?Text('Future payment rule changed'):Text('Planned'),
          trailing:_moneyValue(context,x.amountCents)
        )
      ])
    ])));
  }

  @override Widget build(BuildContext context){
    final ds=widget.store.debts();
    final active=ds.where((d)=>projectDebt(d,DateTime.now()).outstandingCents>0).toList();
    final paid=ds.where((d)=>projectDebt(d,DateTime.now()).outstandingCents==0).toList();
    return ListView(padding:const EdgeInsets.all(12),children:[
      Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(editingId==null?'Add a debt':'Edit debt',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.bold)),
        const SizedBox(height:8),
        TextField(controller:name,decoration:const InputDecoration(labelText:'Debt name')),
        const SizedBox(height:8),
        TextField(controller:total,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'Total amount owed $_currencySymbol')),
        const SizedBox(height:8),
        TextField(controller:payment,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'Default payment $_currencySymbol')),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:frequency,decoration:const InputDecoration(labelText:'Default payment frequency'),items:const[
          DropdownMenuItem(value:'weekly',child:Text('Weekly')),
          DropdownMenuItem(value:'every_2_weeks',child:Text('Every 2 weeks')),
          DropdownMenuItem(value:'monthly',child:Text('Monthly')),
          DropdownMenuItem(value:'every_4_weeks',child:Text('Every 4 weeks')),
          DropdownMenuItem(value:'quarterly',child:Text('Quarterly')),
          DropdownMenuItem(value:'yearly',child:Text('Yearly'))
        ],onChanged:(v)=>setState(()=>frequency=v!)),
        OutlinedButton.icon(onPressed:()async{
          final x=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime(2100),initialDate:first);
          if(x!=null)setState(()=>first=x);
        },icon:const Icon(Icons.calendar_today),label:Text('First payment: ${_dateText(first)}')),
        FilledButton(onPressed:saveDebt,child:Text(editingId==null?'Add debt':'Save debt')),
        if(editingId!=null)TextButton(onPressed:cancelDebtEdit,child:const Text('Cancel editing'))
      ]))),
      for(final d in active)debtCard(d),
      if(paid.isNotEmpty)ExpansionTile(
        initiallyExpanded:false,
        title:Text('Paid off debts (${paid.length})',style:const TextStyle(fontWeight:FontWeight.bold)),
        children:[for(final d in paid)debtCard(d)]
      )
    ]);
  }
}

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
      title:Text(confirm?'Protect transfer file':'Transfer passphrase'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(confirm
          ? 'Use a passphrase of at least 8 characters. You will need the same passphrase on the other device.'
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
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Restore backup?'),
      content:Text('Modified: ${_dateText(preview.modified)}\nRecurring payments: ${preview.recurring}\nBalance checks: ${preview.balances}\nDebts: ${preview.debts}\nRepayments: ${preview.repayments}\n\nA safety backup of the current data will be created first.'),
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
    if(mounted){setState((){});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Backup/transfer file imported.')));}
  }

  Future<void> resetData() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Reset financial data?'),
      content:const Text('Recurring payments, balances, debts and imported holidays will be cleared. A safety backup will be created first.'),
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
        'Backup & sync: automatic, safety and normal database backups are encrypted. Portable transfer files use a passphrase and do not carry your app PIN.'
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
          child:Text('12 layouts • previews use demo data only.',style:TextStyle(fontSize:11)),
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
          final c=TextEditingController(text:(widget.store.lowBalanceThresholdCents/100).toStringAsFixed(2));
          final v=await showDialog<double>(context:context,builder:(d)=>AlertDialog(
            title:const Text('Low balance threshold'),
            content:TextField(
              controller:c,
              keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
              decoration:InputDecoration(labelText:'Amount $_currencySymbol'),
            ),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Cancel')),
              FilledButton(onPressed:()=>Navigator.pop(d,double.tryParse(c.text.trim())),child:const Text('Save')),
            ],
          ));
          c.dispose();
          if(v!=null){
            widget.store.setLowBalanceThresholdCents((v*100).round());
            widget.onChanged();
            if(mounted)setState((){});
          }
        },child:const Text('Change')),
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
        subtitle:const Text('Blocks Android screenshots/screen recording where supported and masks financial details in app previews.'),
        value:widget.store.screenPrivacyEnabled,
        onChanged:(value)async{
          widget.store.setScreenPrivacyEnabled(value);
          await ScreenPrivacy.setSecure(value);
          if(mounted)setState((){});
        },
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

  Future<void> _showBackupSettings() async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final last=widget.store.lastBackupAt;
    await _showSettingsSection('Backup & sync',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(
        leading:Icon(Icons.wifi_rounded),
        title:Text('Home Wi-Fi sync'),
        subtitle:Text('Planned. Pairing and conflict-safe local Wi-Fi sync will be enabled only when the sync engine is ready.'),
        trailing:Chip(label:Text('PLANNED')),
      ),
      DropdownButtonFormField<int>(
        value:widget.store.backupReminderDays,
        decoration:InputDecoration(labelText:'Backup reminder'),
        items:const[
          DropdownMenuItem(value:7,child:Text('Every 7 days')),
          DropdownMenuItem(value:14,child:Text('Every 14 days')),
          DropdownMenuItem(value:30,child:Text('Every 30 days')),
          DropdownMenuItem(value:60,child:Text('Every 60 days')),
          DropdownMenuItem(value:90,child:Text('Every 90 days')),
          DropdownMenuItem(value:0,child:Text('Off')),
        ],
        onChanged:(v){if(v!=null){widget.store.setBackupReminderDays(v);if(mounted)setState((){});}},
      ),
      SizedBox(height:10),
      Card(child:ListTile(
        leading:Icon(Icons.cloud_done_outlined),
        title:Text('Last backup'),
        subtitle:Text(last==null?'No recorded backup yet':'${_dateText(last)} at ${_timeText(last)}'),
        trailing:Text(last==null?'—':'Recorded',style:TextStyle(color:colors.positive,fontWeight:FontWeight.w800)),
      )),
      SizedBox(height:8),
      SizedBox(
        width:double.infinity,
        child:FilledButton.icon(
          onPressed:()async{
            await BackupService.createSafetyBackup(widget.store,reason:'manual');
            if(mounted){
              setState((){});
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Encrypted backup created')));
            }
          },
          icon:Icon(Icons.backup),
          label:Text('Back up now'),
        ),
      ),
      Divider(height:26),
      ListTile(
        leading:Icon(Icons.upload_file),
        title:Text('Create transfer file'),
        subtitle:Text('Export a passphrase-encrypted file to move your data'),
        trailing:Icon(Icons.chevron_right),
        onTap:()async{
          final passphrase=await _transferPassphrase(confirm:true);
          if(passphrase==null)return;
          final uri=await BackupService.exportPortableDatabase(widget.store,passphrase);
          if(context.mounted&&uri!=null){
            widget.store.setLastSync(DateTime.now(),'Created encrypted transfer file');
            if(mounted)setState((){});
          }
        },
      ),
      ListTile(
        leading:Icon(Icons.download),
        title:Text('Import transfer file'),
        subtitle:Text('Import data from another Money Calendar device'),
        trailing:Icon(Icons.chevron_right),
        onTap:()=>restore(asSync:true),
      ),
      ListTile(
        leading:Icon(Icons.save_alt),
        title:Text('Export local backup'),
        subtitle:Text('Save an encrypted device backup somewhere you choose'),
        trailing:Icon(Icons.chevron_right),
        onTap:()async{await BackupService.exportDatabase(widget.store);if(mounted)setState((){});},
      ),
    ]));
  }

  Future<void> _showUpdates() async {
    await _showSettingsSection('Updates',Column(mainAxisSize:MainAxisSize.min,children:[
      const ListTile(
        leading:Icon(Icons.verified_outlined),
        title:Text('Money Calendar v0.5.3 review build'),
        subtitle:Text('Private Android and Windows development build.'),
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
        title:const Text('Install downloaded update'),
        subtitle:const Text('Creates a safety backup first.'),
        onTap:()async{
          await BackupService.createSafetyBackup(widget.store,reason:'before-update');
          final file=await FilePicker.pickFile(type:FileType.custom,allowedExtensions:['apk','exe','msix']);
          if(file?.path!=null){
            final result=await OpenFilex.open(file!.path!);
            if(context.mounted&&result.type!=ResultType.done){
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not open installer: ${result.message}')));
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
        subtitle:const Text('Runs locally and shows an import summary before applying it.'),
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

  Future<void> _showHelpAbout() async {
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);

    final health=widget.store.verifyIntegrity();
    final sizeMb=widget.store.databaseSizeBytes/(1024*1024);
    await _showSettingsSection('Help, diagnostics & about',Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(leading:Icon(Icons.help_outline),title:Text('Offline help'),onTap:showHelp),
      ListTile(
        leading:Icon(health=='ok'?Icons.favorite:Icons.warning_amber_rounded,color:health=='ok'?colors.positive:colors.negative),
        title:Text('App health'),
        subtitle:Text(health=='ok'?'Everything looks good':'Database check needs attention: ${health}'),
        trailing:Text(health=='ok'?'Good':'Check',style:TextStyle(color:health=='ok'?colors.positive:colors.negative,fontWeight:FontWeight.w800)),
      ),
      ListTile(
        leading:Icon(Icons.description_outlined),
        title:Text('Export diagnostic report'),
        subtitle:Text('Technical information only — no financial values, PINs or encryption keys'),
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
        title:Text('Offline-first'),
        subtitle:Text('Financial data stays local. No analytics, advertising trackers, telemetry or cloud database.'),
      ),
      ListTile(
        leading:Icon(Icons.info_outline),
        title:Text('Money Calendar v0.5.3 review build'),
        subtitle:Text('Android and Windows • private local-first build'),
      ),
    ]));
  }


  @override Widget build(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final statusRadius=layout.id==0?18.0:(layout.radius+2).clamp(4.0,30.0).toDouble();
    final statusIconRadius=layout.id==0?14.0:(layout.buttonRadius+1).clamp(3.0,24.0).toDouble();

    final reminder=widget.store.backupReminderDays;
    final lastBackup=widget.store.lastBackupAt;
    final backupDue=reminder>0&&(lastBackup==null||DateTime.now().difference(lastBackup).inDays>=reminder);
    final backupLabel=reminder==0
      ? 'Reminder off'
      : lastBackup==null
        ? 'No backup recorded'
        : 'Last backup ${DateTime.now().difference(lastBackup).inDays} days ago • Reminder ${reminder} days';
    final appearance='${widget.store.themeMode[0].toUpperCase()}${widget.store.themeMode.substring(1)} • Brightness ${widget.store.brightnessLevel} • ${widget.store.textSize} text • ${widget.store.currencySymbol}';
    final calendar='Daily totals • Low balance ${_money(widget.store.lowBalanceThresholdCents)} • ${_regionLabel(widget.store.region)}';
    final security='${widget.store.pinEnabled?'PIN on':'PIN off'} • ${widget.store.screenPrivacyEnabled?'Screen privacy':'Screen privacy off'}';
    final updates='v0.5.3 review build • ${widget.store.updateChannel=='test'?'Test channel':'Stable channel'}';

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
              Text('Your app is secure and up to date.',style:TextStyle(fontWeight:FontWeight.w800)),
              Text('Key status at a glance',style:TextStyle(fontSize:11,color:colors.muted)),
            ])),
          ]),
          SizedBox(height:12),
          Wrap(spacing:8,runSpacing:8,children:[
            Chip(avatar:Icon(Icons.lock,size:15),label:Text('Encrypted')),
            Chip(avatar:Icon(widget.store.pinEnabled?Icons.dialpad:Icons.lock_open,size:15),label:Text(widget.store.pinEnabled?'PIN on':'PIN off')),
            Chip(avatar:Icon(backupDue?Icons.warning_amber_rounded:Icons.cloud_done_outlined,size:15),label:Text(lastBackup==null?'Backup needed':'Backup ${DateTime.now().difference(lastBackup).inDays}d ago')),
          ]),
        ]),
      ),
      SizedBox(height:12),
      _settingsButton(Icons.palette_outlined,'Appearance & display',appearance,_showAppearance),
      _settingsButton(Icons.calendar_month_outlined,'Calendar & planning',calendar,_showCalendarSettings),
      _settingsButton(Icons.security_outlined,'Security & privacy',security,_showSecuritySettings),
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

String _money(int? cents) {
  if (cents == null) return '${_currencySymbol}0.00';
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  final value=(abs/100).toStringAsFixed(2);
  final parts=value.split('.');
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
