import 'package:flutter/material.dart';

enum MoneyLayoutNav { bottom, top, drawer, floating, rail }
enum MoneyCalendarStructure { classic, summaryFirst, calendarFirst, ledger, dashboard, wide }

class MoneyLayoutSpec {
  final int id;
  final String name;
  final String description;
  final bool dark;
  final bool wideFocused;
  final MoneyLayoutNav navigation;
  final MoneyCalendarStructure calendarStructure;
  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color positive;
  final Color negative;
  final Color muted;
  final Color dayTotal;
  final double radius;
  final double buttonRadius;
  final double cardElevation;

  const MoneyLayoutSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.dark,
    required this.wideFocused,
    required this.navigation,
    required this.calendarStructure,
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.positive,
    required this.negative,
    required this.muted,
    required this.dayTotal,
    required this.radius,
    required this.buttonRadius,
    required this.cardElevation,
  });
}

const moneyLayouts = <MoneyLayoutSpec>[
  MoneyLayoutSpec(
    id:0,name:'Money Calendar Classic',
    description:'The approved navy and teal Money Calendar design.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.bottom,calendarStructure:MoneyCalendarStructure.classic,
    canvas:Color(0xFF061827),surface:Color(0xFF0B2234),surfaceAlt:Color(0xFF102B40),
    primary:Color(0xFF20E6A1),secondary:Color(0xFF22CFF3),border:Color(0xFF21465F),
    positive:Color(0xFF20E6A1),negative:Color(0xFFFF6B73),muted:Color(0xFFA8BED3),dayTotal:Color(0xFF123C63),
    radius:16,buttonRadius:14,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:1,name:'Ocean Flow',
    description:'Deep ocean layers, turquoise controls and a floating navigation dock.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.floating,calendarStructure:MoneyCalendarStructure.summaryFirst,
    canvas:Color(0xFF031B2B),surface:Color(0xFF082C3D),surfaceAlt:Color(0xFF0A3A4C),
    primary:Color(0xFF35E0C1),secondary:Color(0xFF55C7F3),border:Color(0xFF17627A),
    positive:Color(0xFF39E6A7),negative:Color(0xFFFF7C75),muted:Color(0xFF9EC7D3),dayTotal:Color(0xFF0B5770),
    radius:24,buttonRadius:24,cardElevation:1,
  ),
  MoneyLayoutSpec(
    id:2,name:'Sunrise',
    description:'Bright, warm and optimistic with compact rounded controls.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.bottom,calendarStructure:MoneyCalendarStructure.summaryFirst,
    canvas:Color(0xFFFFF8EA),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFFFEEC9),
    primary:Color(0xFFF2A93B),secondary:Color(0xFF3E88C7),border:Color(0xFFE7C98B),
    positive:Color(0xFF258A54),negative:Color(0xFFC94B45),muted:Color(0xFF746853),dayTotal:Color(0xFFE49A28),
    radius:20,buttonRadius:22,cardElevation:1,
  ),
  MoneyLayoutSpec(
    id:3,name:'Ledger',
    description:'A modern workbook layout with strong lines and finance-first hierarchy.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.ledger,
    canvas:Color(0xFFF3F7FA),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFEAF2F7),
    primary:Color(0xFF174D73),secondary:Color(0xFF2A728B),border:Color(0xFF9DB8C8),
    positive:Color(0xFF247A49),negative:Color(0xFFB63C3C),muted:Color(0xFF526B79),dayTotal:Color(0xFF174D73),
    radius:6,buttonRadius:6,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:4,name:'Metro',
    description:'Flat, efficient blocks with direct top-level controls.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.calendarFirst,
    canvas:Color(0xFF171A1E),surface:Color(0xFF22262B),surfaceAlt:Color(0xFF2B3036),
    primary:Color(0xFF52B6FF),secondary:Color(0xFFF6C85F),border:Color(0xFF454C54),
    positive:Color(0xFF5DDA8C),negative:Color(0xFFFF6B67),muted:Color(0xFFAEB6BE),dayTotal:Color(0xFF245F89),
    radius:2,buttonRadius:2,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:5,name:'Forest',
    description:'Soft organic cards in forest, sage and cream.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.floating,calendarStructure:MoneyCalendarStructure.dashboard,
    canvas:Color(0xFFF1F5EC),surface:Color(0xFFFCFFF8),surfaceAlt:Color(0xFFE2ECD9),
    primary:Color(0xFF356B45),secondary:Color(0xFF9A7A36),border:Color(0xFFB8C8AD),
    positive:Color(0xFF2B7A45),negative:Color(0xFFB34B43),muted:Color(0xFF667360),dayTotal:Color(0xFF315F3E),
    radius:26,buttonRadius:18,cardElevation:1,
  ),
  MoneyLayoutSpec(
    id:6,name:'Aurora',
    description:'Layered midnight panels with cyan, violet and green highlights.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.floating,calendarStructure:MoneyCalendarStructure.dashboard,
    canvas:Color(0xFF101126),surface:Color(0xFF1A1B38),surfaceAlt:Color(0xFF24264A),
    primary:Color(0xFF8B7CFF),secondary:Color(0xFF49D8FF),border:Color(0xFF3C3E69),
    positive:Color(0xFF52E0A2),negative:Color(0xFFFF748D),muted:Color(0xFFB0B2D1),dayTotal:Color(0xFF4F46A7),
    radius:22,buttonRadius:18,cardElevation:2,
  ),
  MoneyLayoutSpec(
    id:7,name:'Minimal',
    description:'Light, quiet and spacious with the fewest visual distractions.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.bottom,calendarStructure:MoneyCalendarStructure.calendarFirst,
    canvas:Color(0xFFF7F8FA),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFF0F2F4),
    primary:Color(0xFF315D7A),secondary:Color(0xFF6A7D89),border:Color(0xFFD8DEE3),
    positive:Color(0xFF287A4B),negative:Color(0xFFB94747),muted:Color(0xFF697782),dayTotal:Color(0xFF315D7A),
    radius:12,buttonRadius:10,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:8,name:'Control Centre',
    description:'Dense dashboard controls for fast access to balances, actions and planning.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.drawer,calendarStructure:MoneyCalendarStructure.dashboard,
    canvas:Color(0xFF111820),surface:Color(0xFF19242E),surfaceAlt:Color(0xFF22313D),
    primary:Color(0xFF42C7D9),secondary:Color(0xFFFFC857),border:Color(0xFF36505E),
    positive:Color(0xFF55D68A),negative:Color(0xFFFF6C6C),muted:Color(0xFFA6B6C1),dayTotal:Color(0xFF22596B),
    radius:10,buttonRadius:8,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:9,name:'Cards',
    description:'Friendly modular cards with strong separation between tasks.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.bottom,calendarStructure:MoneyCalendarStructure.summaryFirst,
    canvas:Color(0xFFF0F4FA),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFE7EEF8),
    primary:Color(0xFF5968C5),secondary:Color(0xFF2E91A3),border:Color(0xFFC9D3E3),
    positive:Color(0xFF2D8A58),negative:Color(0xFFC44F59),muted:Color(0xFF69748B),dayTotal:Color(0xFF4E5DAE),
    radius:28,buttonRadius:20,cardElevation:2,
  ),
  MoneyLayoutSpec(
    id:10,name:'Horizon Wide',
    description:'A landscape-first workspace with permanent navigation and contextual details.',
    dark:true,wideFocused:true,navigation:MoneyLayoutNav.rail,calendarStructure:MoneyCalendarStructure.wide,
    canvas:Color(0xFF071724),surface:Color(0xFF0D2638),surfaceAlt:Color(0xFF12354B),
    primary:Color(0xFF39D4C6),secondary:Color(0xFF5DBAF4),border:Color(0xFF234A62),
    positive:Color(0xFF47D890),negative:Color(0xFFFF7373),muted:Color(0xFFA1B9C8),dayTotal:Color(0xFF164E6B),
    radius:14,buttonRadius:12,cardElevation:0,
  ),
  MoneyLayoutSpec(
    id:11,name:'Command Wide',
    description:'A Windows and tablet command workspace with a stronger navigation rail.',
    dark:false,wideFocused:true,navigation:MoneyLayoutNav.rail,calendarStructure:MoneyCalendarStructure.wide,
    canvas:Color(0xFFEFF3F6),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFE4EBF0),
    primary:Color(0xFF2D5D7B),secondary:Color(0xFF557A91),border:Color(0xFFBCCBD4),
    positive:Color(0xFF27754B),negative:Color(0xFFB74646),muted:Color(0xFF5F717D),dayTotal:Color(0xFF2D5D7B),
    radius:8,buttonRadius:6,cardElevation:0,
  ),
];

MoneyLayoutSpec moneyLayout(int index) =>
    moneyLayouts[index.clamp(0,moneyLayouts.length-1).toInt()];

class MoneyLayoutColors {
  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color positive;
  final Color negative;
  final Color muted;
  final Color dayTotal;
  final Color onSurface;

  const MoneyLayoutColors({
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.positive,
    required this.negative,
    required this.muted,
    required this.dayTotal,
    required this.onSurface,
  });
}

/// Resolves a layout palette against the user's current light/dark preference.
/// Native layout colors are preserved when possible; opposite-brightness modes
/// use Material surface/text colors while retaining the layout's identity.
MoneyLayoutColors moneyLayoutColors(BuildContext context,MoneyLayoutSpec layout){
  final theme=Theme.of(context);
  final scheme=theme.colorScheme;
  final nativeBrightness=layout.dark==(theme.brightness==Brightness.dark);
  return MoneyLayoutColors(
    canvas:nativeBrightness?layout.canvas:theme.scaffoldBackgroundColor,
    surface:nativeBrightness?layout.surface:scheme.surface,
    surfaceAlt:nativeBrightness?layout.surfaceAlt:scheme.surfaceContainerHigh,
    primary:scheme.primary,
    secondary:nativeBrightness?layout.secondary:scheme.secondary,
    border:nativeBrightness?layout.border:scheme.outlineVariant,
    positive:layout.positive,
    negative:scheme.error,
    muted:nativeBrightness?layout.muted:scheme.onSurfaceVariant,
    dayTotal:nativeBrightness?layout.dayTotal:scheme.primary,
    onSurface:scheme.onSurface,
  );
}

ThemeData moneyLayoutTheme({
  required MoneyLayoutSpec layout,
  required Brightness brightness,
  required Color accent,
  required bool compact,
  required bool highContrast,
  required int brightnessLevel,
}) {
  final isDark = brightness==Brightness.dark;
  final nativeBrightness = layout.dark==isDark;
  final seeded=ColorScheme.fromSeed(seedColor:accent,brightness:brightness);
  final primary = accent;
  Color tone(Color value){
    final amount=(brightnessLevel.clamp(1,3)-1)*0.045;
    return Color.lerp(value,Colors.white,amount)!;
  }
  final canvas = tone(nativeBrightness
      ? layout.canvas
      : (isDark ? const Color(0xFF0B1520) : seeded.surfaceContainerLowest));
  final surface = tone(nativeBrightness ? layout.surface : seeded.surface);
  final surfaceAlt = tone(nativeBrightness
      ? layout.surfaceAlt
      : (isDark ? seeded.surfaceContainerHigh : seeded.surfaceContainerLow));
  final secondary = nativeBrightness ? layout.secondary : seeded.secondary;
  final baseBorder = nativeBrightness ? layout.border : seeded.outlineVariant;
  final border = highContrast
      ? (isDark ? Colors.white70 : const Color(0xFF40515B))
      : baseBorder;
  final onSurface = isDark ? Colors.white : const Color(0xFF14222B);
  final onPrimary = ThemeData.estimateBrightnessForColor(primary)==Brightness.dark
      ? Colors.white
      : const Color(0xFF071820);
  final scheme = isDark
      ? ColorScheme.dark(
          primary:primary,secondary:secondary,tertiary:layout.positive,surface:surface,
          error:layout.negative,onPrimary:onPrimary,onSecondary:const Color(0xFF071820),
          onSurface:onSurface,onError:Colors.white,
        )
      : ColorScheme.light(
          primary:primary,secondary:secondary,tertiary:layout.positive,surface:surface,
          error:layout.negative,onPrimary:onPrimary,onSecondary:Colors.white,
          onSurface:onSurface,onError:Colors.white,
        );
  return ThemeData(
    colorScheme:scheme,
    brightness:brightness,
    useMaterial3:true,
    visualDensity:compact?VisualDensity.compact:VisualDensity.comfortable,
    scaffoldBackgroundColor:canvas,
    canvasColor:canvas,
    dividerColor:border,
    appBarTheme:AppBarTheme(
      backgroundColor:layout.navigation==MoneyLayoutNav.top ? surface : canvas,
      foregroundColor:onSurface,elevation:layout.cardElevation,scrolledUnderElevation:0,
      titleTextStyle:TextStyle(fontSize:20,fontWeight:FontWeight.w900,color:onSurface),
    ),
    cardTheme:CardThemeData(
      color:surface,elevation:layout.cardElevation,margin:const EdgeInsets.symmetric(vertical:5),
      shape:RoundedRectangleBorder(
        borderRadius:BorderRadius.circular(layout.radius),
        side:BorderSide(color:border,width:highContrast?1.5:1),
      ),
    ),
    navigationBarTheme:NavigationBarThemeData(
      backgroundColor:surface,
      indicatorColor:primary.withValues(alpha:isDark?0.18:0.13),
      iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(
        color:states.contains(WidgetState.selected)?primary:layout.muted,
      )),
      labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(
        fontSize:11,fontWeight:states.contains(WidgetState.selected)?FontWeight.w900:FontWeight.w600,
        color:states.contains(WidgetState.selected)?primary:layout.muted,
      )),
    ),
    navigationRailTheme:NavigationRailThemeData(
      backgroundColor:surface,
      indicatorColor:primary.withValues(alpha:isDark?0.18:0.13),
      selectedIconTheme:IconThemeData(color:primary),
      unselectedIconTheme:IconThemeData(color:layout.muted),
      selectedLabelTextStyle:TextStyle(color:primary,fontWeight:FontWeight.w900),
      unselectedLabelTextStyle:TextStyle(color:layout.muted),
    ),
    drawerTheme:DrawerThemeData(backgroundColor:surface),
    inputDecorationTheme:InputDecorationTheme(
      filled:true,fillColor:surfaceAlt,labelStyle:TextStyle(color:layout.muted),hintStyle:TextStyle(color:layout.muted),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
      enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(layout.buttonRadius),borderSide:BorderSide(color:border)),
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(layout.buttonRadius),borderSide:BorderSide(color:primary,width:1.5)),
    ),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      backgroundColor:primary,foregroundColor:onPrimary,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      foregroundColor:primary,side:BorderSide(color:border),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    floatingActionButtonTheme:FloatingActionButtonThemeData(
      backgroundColor:primary,foregroundColor:onPrimary,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius+4)),
    ),
    chipTheme:ChipThemeData(
      backgroundColor:surfaceAlt,selectedColor:primary.withValues(alpha:isDark?0.22:0.16),
      labelStyle:TextStyle(color:onSurface),side:BorderSide(color:border),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    ),
    listTileTheme:ListTileThemeData(iconColor:primary,textColor:onSurface),
    dialogTheme:DialogThemeData(
      backgroundColor:surface,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.radius+2)),
    ),
    snackBarTheme:SnackBarThemeData(
      backgroundColor:surfaceAlt,
      contentTextStyle:TextStyle(color:onSurface),
    ),
  );
}

class MoneyLayoutPicker extends StatefulWidget {
  final int current;
  const MoneyLayoutPicker({super.key,required this.current});
  @override State<MoneyLayoutPicker> createState()=>_MoneyLayoutPickerState();
}

class _MoneyLayoutPickerState extends State<MoneyLayoutPicker> {
  late int selected;
  @override void initState(){super.initState();selected=widget.current.clamp(0,moneyLayouts.length-1).toInt();}

  @override Widget build(BuildContext context){
    return AlertDialog(
      title:const Text('Choose app layout'),
      content:SizedBox(
        width:760,
        child:ConstrainedBox(
          constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*0.72),
          child:LayoutBuilder(builder:(context,constraints){
            final columns=constraints.maxWidth>=680?3:constraints.maxWidth>=440?2:1;
            return GridView.builder(
              shrinkWrap:true,itemCount:moneyLayouts.length,
              gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:columns,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.12,
              ),
              itemBuilder:(context,index){
                final layout=moneyLayouts[index],active=selected==index;
                return InkWell(
                  borderRadius:BorderRadius.circular(16),
                  onTap:()=>setState(()=>selected=index),
                  child:Container(
                    padding:const EdgeInsets.all(8),
                    decoration:BoxDecoration(
                      color:layout.canvas,borderRadius:BorderRadius.circular(16),
                      border:Border.all(color:active?layout.primary:layout.border,width:active?3:1),
                    ),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Expanded(child:_MiniCalendar(layout:layout)),
                      const SizedBox(height:7),
                      Row(children:[
                        Expanded(child:Text(layout.name,maxLines:1,overflow:TextOverflow.ellipsis,
                          style:TextStyle(color:layout.dark?Colors.white:const Color(0xFF14222B),fontWeight:FontWeight.w900))),
                        if(layout.wideFocused)Container(
                          padding:const EdgeInsets.symmetric(horizontal:5,vertical:2),
                          decoration:BoxDecoration(color:layout.secondary.withValues(alpha:0.18),borderRadius:BorderRadius.circular(8)),
                          child:Text('WIDE',style:TextStyle(color:layout.secondary,fontSize:8,fontWeight:FontWeight.w900)),
                        ),
                      ]),
                      Text(layout.description,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:layout.muted,fontSize:9)),
                      Align(alignment:Alignment.centerRight,child:TextButton(
                        onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>MoneyLayoutPreview(layout:layout))),
                        child:const Text('Open preview'),
                      )),
                    ]),
                  ),
                );
              },
            );
          }),
        ),
      ),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,selected),child:const Text('Select')),
      ],
    );
  }
}

class MoneyLayoutPreview extends StatefulWidget {
  final MoneyLayoutSpec layout;
  const MoneyLayoutPreview({super.key,required this.layout});
  @override State<MoneyLayoutPreview> createState()=>_MoneyLayoutPreviewState();
}

class _MoneyLayoutPreviewState extends State<MoneyLayoutPreview> {
  int page=0;
  static const labels=['Calendar','Recurring','Balance','Debts','Settings'];
  static const icons=[Icons.calendar_month,Icons.repeat,Icons.account_balance_wallet,Icons.payments,Icons.settings];

  Widget _topDestination(int i,MoneyLayoutSpec l){
    final selected=page==i;
    return InkWell(
      onTap:()=>setState(()=>page=i),
      child:Container(
        alignment:Alignment.center,
        decoration:BoxDecoration(
          border:Border(bottom:BorderSide(color:selected?l.primary:Colors.transparent,width:3)),
        ),
        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
          Icon(icons[i],size:18,color:selected?l.primary:l.muted),
          const SizedBox(height:2),
          Text(labels[i],style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.w900:FontWeight.w600,color:selected?l.primary:l.muted)),
        ]),
      ),
    );
  }

  @override Widget build(BuildContext context){
    final l=widget.layout;
    final theme=moneyLayoutTheme(
      layout:l,
      brightness:l.dark?Brightness.dark:Brightness.light,
      accent:l.primary,
      compact:false,
      highContrast:false,
      brightnessLevel:1,
    );
    final topNav=l.navigation==MoneyLayoutNav.top
      ?PreferredSize(
          preferredSize:const Size.fromHeight(48),
          child:Row(children:[
            for(var i=0;i<labels.length;i)Expanded(child:_topDestination(i,l)),
          ]),
        )
      :null;

    Widget? bottomNav;
    if(l.navigation==MoneyLayoutNav.bottom){
      bottomNav=NavigationBar(
        selectedIndex:page,onDestinationSelected:(i)=>setState(()=>page=i),
        destinations:[for(var i=0;i<labels.length;i)NavigationDestination(icon:Icon(icons[i]),label:labels[i])],
      );
    }else if(l.navigation==MoneyLayoutNav.floating){
      bottomNav=SafeArea(
        minimum:const EdgeInsets.fromLTRB(14,0,14,10),
        child:ClipRRect(
          borderRadius:BorderRadius.circular(l.radius+8),
          child:NavigationBar(
            selectedIndex:page,onDestinationSelected:(i)=>setState(()=>page=i),
            destinations:[for(var i=0;i<labels.length;i)NavigationDestination(icon:Icon(icons[i]),label:labels[i])],
          ),
        ),
      );
    }

    return Theme(
      data:theme,
      child:Scaffold(
        appBar:AppBar(
          title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(l.name),
            Text('Demo preview • no real financial data',style:TextStyle(fontSize:10,color:l.muted)),
          ]),
          bottom:topNav,
        ),
        drawer:l.navigation==MoneyLayoutNav.drawer
          ?NavigationDrawer(
              selectedIndex:page,
              onDestinationSelected:(i){Navigator.of(context).pop();setState(()=>page=i);},
              children:[
                const Padding(
                  padding:EdgeInsets.fromLTRB(28,20,16,10),
                  child:Text('Money Calendar',style:TextStyle(fontWeight:FontWeight.w900)),
                ),
                for(var i=0;i<labels.length;i)NavigationDrawerDestination(icon:Icon(icons[i]),label:Text(labels[i])),
              ],
            )
          :null,
        body:SafeArea(child:_previewBody(l)),
        bottomNavigationBar:bottomNav,
      ),
    );
  }

  Widget _previewBody(MoneyLayoutSpec l){
    final content=page==0?_DemoCalendar(layout:l)
      :page==1?_DemoList(layout:l,title:'Recurring payments',rows:const ['Salary  +£2,450.00','Mortgage  -£825.00','Energy  -£118.00'])
      :page==2?_DemoList(layout:l,title:'Balance',rows:const ['Current account  £1,482.20','Savings  £2,100.00','Available cash  £3,582.20'])
      :page==3?_DemoList(layout:l,title:'Debts',rows:const ['Credit card  £760.00','Loan  £4,250.00','Next payment  £180.00'])
      :_DemoList(layout:l,title:'Settings',rows:const ['Appearance & display','Calendar & planning','Security & privacy','Backup & sync']);
    if(l.navigation!=MoneyLayoutNav.rail)return content;
    return Row(children:[
      NavigationRail(
        selectedIndex:page,onDestinationSelected:(i)=>setState(()=>page=i),labelType:NavigationRailLabelType.all,
        destinations:[for(var i=0;i<labels.length;i)NavigationRailDestination(icon:Icon(icons[i]),label:Text(labels[i]))],
      ),
      const VerticalDivider(width:1),Expanded(child:content),
    ]);
  }
}

class _MiniCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _MiniCalendar({required this.layout});

  Widget _tinyNav(){
    return Row(children:[
      for(var i=0;i<5;i)Expanded(child:Container(
        margin:const EdgeInsets.symmetric(horizontal:1),
        height:i==0?5:3,
        decoration:BoxDecoration(
          color:i==0?layout.primary:layout.muted.withValues(alpha:0.45),
          borderRadius:BorderRadius.circular(3),
        ),
      )),
    ]);
  }

  @override Widget build(BuildContext context){
    final sideNav=layout.navigation==MoneyLayoutNav.rail||layout.navigation==MoneyLayoutNav.drawer;
    final topNav=layout.navigation==MoneyLayoutNav.top;
    final bottomNav=layout.navigation==MoneyLayoutNav.bottom||layout.navigation==MoneyLayoutNav.floating;
    final grid=GridView.count(
      physics:const NeverScrollableScrollPhysics(),
      crossAxisCount:7,crossAxisSpacing:2,mainAxisSpacing:2,
      children:[for(var i=0;i<28;i)Container(
        decoration:BoxDecoration(
          color:layout.surfaceAlt,
          borderRadius:BorderRadius.circular(layout.calendarStructure==MoneyCalendarStructure.ledger?1:3),
          border:Border.all(color:layout.border,width:.5),
        ),
        child:Align(alignment:Alignment.bottomCenter,child:Container(height:4,color:i%8==0?layout.negative:layout.dayTotal)),
      )],
    );
    return Container(
      decoration:BoxDecoration(color:layout.surface,borderRadius:BorderRadius.circular(layout.radius.clamp(6,18).toDouble())),
      padding:const EdgeInsets.all(6),
      child:Column(children:[
        Row(children:[
          Container(width:28,height:7,decoration:BoxDecoration(color:layout.primary,borderRadius:BorderRadius.circular(4))),
          const Spacer(),
          Container(width:18,height:7,decoration:BoxDecoration(color:layout.secondary,borderRadius:BorderRadius.circular(4))),
        ]),
        if(topNav)...[const SizedBox(height:4),_tinyNav()],
        const SizedBox(height:5),
        Expanded(child:Row(children:[
          if(sideNav)...[
            Container(width:7,decoration:BoxDecoration(color:layout.primary.withValues(alpha:0.22),borderRadius:BorderRadius.circular(4))),
            const SizedBox(width:4),
          ],
          Expanded(child:grid),
        ])),
        if(bottomNav)...[
          const SizedBox(height:4),
          if(layout.navigation==MoneyLayoutNav.floating)
            Padding(
              padding:const EdgeInsets.symmetric(horizontal:12),
              child:Container(
                padding:const EdgeInsets.all(3),
                decoration:BoxDecoration(color:layout.surfaceAlt,borderRadius:BorderRadius.circular(10)),
                child:_tinyNav(),
              ),
            )
          else _tinyNav(),
        ],
      ]),
    );
  }
}

class _DemoCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _DemoCalendar({required this.layout});
  @override Widget build(BuildContext context){
    const balances=['£1,320','£1,268','£1,150','£2,040','£1,998','£1,912','£1,840'];
    return ListView(padding:const EdgeInsets.all(12),children:[
      Wrap(spacing:8,runSpacing:8,children:[
        _demoMetric(layout,'Opening balance','£1,320.00',Icons.account_balance_wallet),
        _demoMetric(layout,'Closing balance','£1,840.00',Icons.flag),
      ]),
      const SizedBox(height:10),
      Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
        Row(children:[const Icon(Icons.chevron_left),const Spacer(),Text('September 2026',style:TextStyle(fontWeight:FontWeight.w900)),const Spacer(),const Icon(Icons.chevron_right)]),
        const SizedBox(height:8),
        GridView.count(
          shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:7,crossAxisSpacing:4,mainAxisSpacing:4,
          children:[for(var i=0;i<28;i)Container(
            padding:const EdgeInsets.fromLTRB(5,5,5,0),
            decoration:BoxDecoration(color:layout.surfaceAlt,borderRadius:BorderRadius.circular(layout.radius.clamp(4,12).toDouble()),border:Border.all(color:i==17?layout.negative:layout.border)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${i+1}',style:const TextStyle(fontSize:10,fontWeight:FontWeight.w800)),
              const Spacer(),
              Container(
                width:double.infinity,padding:const EdgeInsets.symmetric(vertical:3),
                color:i==17?layout.negative:layout.dayTotal,
                child:Text('EOD ${balances[i%balances.length]}',textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:6.2,fontWeight:FontWeight.w900)),
              ),
            ]),
          )],
        ),
      ]))),
    ]);
  }

  Widget _demoMetric(MoneyLayoutSpec l,String label,String value,IconData icon)=>SizedBox(
    width:210,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
      Icon(icon,color:l.primary),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(label,style:TextStyle(fontSize:10,color:l.muted)),Text(value,style:const TextStyle(fontWeight:FontWeight.w900)),
      ])),
    ]))),
  );
}

class _DemoList extends StatelessWidget {
  final MoneyLayoutSpec layout;
  final String title;
  final List<String> rows;
  const _DemoList({required this.layout,required this.title,required this.rows});
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(14),children:[
    Text(title,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w900)),
    const SizedBox(height:10),
    for(final row in rows)Card(child:ListTile(leading:Icon(Icons.circle,size:12,color:layout.primary),title:Text(row),trailing:const Icon(Icons.chevron_right))),
    const SizedBox(height:8),
    FilledButton.icon(onPressed:null,icon:const Icon(Icons.add),label:const Text('Demo action')),
  ]);
}
