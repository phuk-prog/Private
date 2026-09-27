import 'package:flutter/material.dart';

import 'app/app_destination.dart';
import 'app/route_policy.dart';

enum MoneyLayoutNav { bottom, top, drawer, floating, rail, side }
enum MoneyCalendarStructure { classic, summaryFirst, calendarFirst, ledger, dashboard, wide, bento, planner, glass, minimal, insights }
enum MoneyAddPlacement { floatingRight, floatingCenter, openingCard, monthBar, closingCard }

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
  final IconData motifIcon;
  final Color backdropStart;
  final Color backdropEnd;
  final double backdropOpacity;
  final double buttonHeight;
  final double navExtent;
  final MoneyAddPlacement addPlacement;
  final bool glassSurface;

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
    this.motifIcon=Icons.auto_awesome_rounded,
    this.backdropStart=Colors.transparent,
    this.backdropEnd=Colors.transparent,
    this.backdropOpacity=0.08,
    this.buttonHeight=42,
    this.navExtent=64,
    this.addPlacement=MoneyAddPlacement.floatingRight,
    this.glassSurface=false,
  });
}

class MoneyLayoutTokens {
  final double pagePadding;
  final double sectionGap;
  final double titleSize;
  final double bodySize;
  final double iconSize;
  final double borderWidth;
  final double controlHorizontalPadding;

  const MoneyLayoutTokens({
    required this.pagePadding,
    required this.sectionGap,
    required this.titleSize,
    required this.bodySize,
    required this.iconSize,
    required this.borderWidth,
    required this.controlHorizontalPadding,
  });
}

extension MoneyLayoutDesignTokens on MoneyLayoutSpec {
  MoneyLayoutTokens get tokens => switch(calendarStructure) {
    MoneyCalendarStructure.ledger => const MoneyLayoutTokens(
        pagePadding:10,sectionGap:6,titleSize:19,bodySize:13,
        iconSize:20,borderWidth:1.2,controlHorizontalPadding:12,
      ),
    MoneyCalendarStructure.minimal => const MoneyLayoutTokens(
        pagePadding:12,sectionGap:8,titleSize:20,bodySize:13.5,
        iconSize:20,borderWidth:1,controlHorizontalPadding:14,
      ),
    MoneyCalendarStructure.dashboard ||
    MoneyCalendarStructure.bento ||
    MoneyCalendarStructure.insights => const MoneyLayoutTokens(
        pagePadding:16,sectionGap:12,titleSize:22,bodySize:14,
        iconSize:22,borderWidth:1,controlHorizontalPadding:18,
      ),
    MoneyCalendarStructure.wide => const MoneyLayoutTokens(
        pagePadding:18,sectionGap:12,titleSize:22,bodySize:14,
        iconSize:22,borderWidth:1,controlHorizontalPadding:18,
      ),
    MoneyCalendarStructure.planner ||
    MoneyCalendarStructure.summaryFirst => const MoneyLayoutTokens(
        pagePadding:14,sectionGap:10,titleSize:21,bodySize:13.5,
        iconSize:21,borderWidth:1,controlHorizontalPadding:16,
      ),
    MoneyCalendarStructure.glass => const MoneyLayoutTokens(
        pagePadding:14,sectionGap:10,titleSize:21,bodySize:13.5,
        iconSize:21,borderWidth:0.9,controlHorizontalPadding:16,
      ),
    MoneyCalendarStructure.calendarFirst ||
    MoneyCalendarStructure.classic => const MoneyLayoutTokens(
        pagePadding:12,sectionGap:8,titleSize:20,bodySize:13.5,
        iconSize:20,borderWidth:1,controlHorizontalPadding:14,
      ),
  };
}

const moneyLayouts = <MoneyLayoutSpec>[
  MoneyLayoutSpec(
    id:0,name:'Ocean Tide',
    description:'Airy coastal glass with a permanent side rail and wave-inspired surfaces.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.side,calendarStructure:MoneyCalendarStructure.glass,
    canvas:Color(0xFFEAF7FC),surface:Color(0xFFF7FCFF),surfaceAlt:Color(0xFFDDF3FA),
    primary:Color(0xFF087CB8),secondary:Color(0xFF19A9C5),border:Color(0xFF9DD6E5),
    positive:Color(0xFF16845A),negative:Color(0xFFC54848),muted:Color(0xFF4D7282),dayTotal:Color(0xFF0A6E9B),
    radius:22,buttonRadius:18,cardElevation:1,
    motifIcon:Icons.water_rounded,backdropStart:Color(0xFFCDEFFC),backdropEnd:Color(0xFFF4FBFE),backdropOpacity:0.12,
    buttonHeight:44,navExtent:72,addPlacement:MoneyAddPlacement.monthBar,glassSurface:true,
  ),
  MoneyLayoutSpec(
    id:1,name:'Sun Glow',
    description:'Warm sunrise dashboard with generous cards and a large centre add action.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.bottom,calendarStructure:MoneyCalendarStructure.dashboard,
    canvas:Color(0xFFFFF3DA),surface:Color(0xFFFFFBF1),surfaceAlt:Color(0xFFFFE8B9),
    primary:Color(0xFFF28B22),secondary:Color(0xFFE0A42D),border:Color(0xFFE9BF78),
    positive:Color(0xFF37834C),negative:Color(0xFFC34E42),muted:Color(0xFF775D3E),dayTotal:Color(0xFFD66E18),
    radius:20,buttonRadius:22,cardElevation:2,
    motifIcon:Icons.wb_sunny_rounded,backdropStart:Color(0xFFFFD980),backdropEnd:Color(0xFFFFF8E8),backdropOpacity:0.14,
    buttonHeight:48,navExtent:72,addPlacement:MoneyAddPlacement.floatingCenter,
  ),
  MoneyLayoutSpec(
    id:2,name:'Forest Cabin',
    description:'Deep woodland planner with sturdy side controls and natural card textures.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.side,calendarStructure:MoneyCalendarStructure.planner,
    canvas:Color(0xFF102419),surface:Color(0xFF183524),surfaceAlt:Color(0xFF244A33),
    primary:Color(0xFF62C77B),secondary:Color(0xFFC69B4A),border:Color(0xFF3E6548),
    positive:Color(0xFF6ED58C),negative:Color(0xFFFF8177),muted:Color(0xFFB4C7B4),dayTotal:Color(0xFF245F39),
    radius:14,buttonRadius:12,cardElevation:1,
    motifIcon:Icons.forest_rounded,backdropStart:Color(0xFF0A1D12),backdropEnd:Color(0xFF25472D),backdropOpacity:0.13,
    buttonHeight:42,navExtent:78,addPlacement:MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id:3,name:'Desert Ledger',
    description:'Structured finance-book layout with square controls and desert warmth.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.ledger,
    canvas:Color(0xFFF6E5C7),surface:Color(0xFFFFF5E3),surfaceAlt:Color(0xFFF2D5A7),
    primary:Color(0xFF9A4C1E),secondary:Color(0xFFC7802D),border:Color(0xFFCB9E68),
    positive:Color(0xFF4F7E45),negative:Color(0xFFB54438),muted:Color(0xFF765D47),dayTotal:Color(0xFF8B451F),
    radius:3,buttonRadius:3,cardElevation:0,
    motifIcon:Icons.landscape_rounded,backdropStart:Color(0xFFE7B66F),backdropEnd:Color(0xFFFFF1D8),backdropOpacity:0.11,
    buttonHeight:38,navExtent:54,addPlacement:MoneyAddPlacement.closingCard,
  ),
  MoneyLayoutSpec(
    id:4,name:'Sakura Pastel',
    description:'Notebook-like cherry blossom theme with soft side navigation and rounded controls.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.side,calendarStructure:MoneyCalendarStructure.planner,
    canvas:Color(0xFFFFF2F7),surface:Color(0xFFFFFBFD),surfaceAlt:Color(0xFFFFE2EE),
    primary:Color(0xFFD85B96),secondary:Color(0xFFAE78D3),border:Color(0xFFE8B8CD),
    positive:Color(0xFF43805A),negative:Color(0xFFC84E67),muted:Color(0xFF806778),dayTotal:Color(0xFFB4497C),
    radius:18,buttonRadius:18,cardElevation:1,
    motifIcon:Icons.local_florist_rounded,backdropStart:Color(0xFFFFDDEB),backdropEnd:Color(0xFFF5E8FF),backdropOpacity:0.12,
    buttonHeight:44,navExtent:70,addPlacement:MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id:5,name:'Tropical Bento',
    description:'Bright modular finance tiles, strong colour blocks and large top-level actions.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.bento,
    canvas:Color(0xFFEAF9EF),surface:Color(0xFFFBFFFC),surfaceAlt:Color(0xFFDDF5E4),
    primary:Color(0xFF159447),secondary:Color(0xFF19A6C7),border:Color(0xFFA9D7B4),
    positive:Color(0xFF17864A),negative:Color(0xFFD05044),muted:Color(0xFF4F755F),dayTotal:Color(0xFF137B57),
    radius:24,buttonRadius:14,cardElevation:2,
    motifIcon:Icons.eco_rounded,backdropStart:Color(0xFFCFF3D5),backdropEnd:Color(0xFFFFF4C7),backdropOpacity:0.13,
    buttonHeight:50,navExtent:76,addPlacement:MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id:6,name:'Aurora Glass',
    description:'Translucent violet-blue panels over an aurora-inspired midnight background.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.side,calendarStructure:MoneyCalendarStructure.glass,
    canvas:Color(0xFF10152E),surface:Color(0xFF1C2444),surfaceAlt:Color(0xFF28345F),
    primary:Color(0xFF8D72FF),secondary:Color(0xFF3DD9E8),border:Color(0xFF48547A),
    positive:Color(0xFF56D9A0),negative:Color(0xFFFF7F92),muted:Color(0xFFB6BEDA),dayTotal:Color(0xFF4B46A5),
    radius:24,buttonRadius:20,cardElevation:2,
    motifIcon:Icons.auto_awesome_rounded,backdropStart:Color(0xFF24105C),backdropEnd:Color(0xFF063A55),backdropOpacity:0.16,
    buttonHeight:46,navExtent:74,addPlacement:MoneyAddPlacement.floatingRight,glassSurface:true,
  ),
  MoneyLayoutSpec(
    id:7,name:'Mountain Scenic',
    description:'Quiet alpine layout with restrained monochrome controls and scenic breathing room.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.minimal,
    canvas:Color(0xFFF2F6F8),surface:Color(0xFFFFFFFF),surfaceAlt:Color(0xFFE8EFF3),
    primary:Color(0xFF315C73),secondary:Color(0xFF6D8796),border:Color(0xFFC6D4DC),
    positive:Color(0xFF387654),negative:Color(0xFFB84C4C),muted:Color(0xFF60727D),dayTotal:Color(0xFF315C73),
    radius:8,buttonRadius:8,cardElevation:0,
    motifIcon:Icons.terrain_rounded,backdropStart:Color(0xFFDDEAF0),backdropEnd:Color(0xFFF9FBFC),backdropOpacity:0.10,
    buttonHeight:38,navExtent:48,addPlacement:MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id:8,name:'Midnight Neon',
    description:'High-energy city-night dashboard with glowing dock controls and a centre action.',
    dark:true,wideFocused:false,navigation:MoneyLayoutNav.floating,calendarStructure:MoneyCalendarStructure.dashboard,
    canvas:Color(0xFF070817),surface:Color(0xFF11142B),surfaceAlt:Color(0xFF1B2042),
    primary:Color(0xFF8C3DFF),secondary:Color(0xFF00D8FF),border:Color(0xFF343A67),
    positive:Color(0xFF24E6A3),negative:Color(0xFFFF567C),muted:Color(0xFFA7AFD0),dayTotal:Color(0xFF31228C),
    radius:18,buttonRadius:28,cardElevation:3,
    motifIcon:Icons.location_city_rounded,backdropStart:Color(0xFF13003E),backdropEnd:Color(0xFF00283E),backdropOpacity:0.16,
    buttonHeight:50,navExtent:78,addPlacement:MoneyAddPlacement.floatingCenter,glassSurface:true,
  ),
  MoneyLayoutSpec(
    id:9,name:'Coastal Breeze',
    description:'Landscape-first coastal workspace with permanent navigation and day details.',
    dark:false,wideFocused:true,navigation:MoneyLayoutNav.rail,calendarStructure:MoneyCalendarStructure.wide,
    canvas:Color(0xFFEAF5FA),surface:Color(0xFFFAFDFF),surfaceAlt:Color(0xFFDCEEF6),
    primary:Color(0xFF2C83B8),secondary:Color(0xFF40A8C4),border:Color(0xFFABD0DF),
    positive:Color(0xFF2D8058),negative:Color(0xFFC24A45),muted:Color(0xFF567486),dayTotal:Color(0xFF216B92),
    radius:16,buttonRadius:12,cardElevation:1,
    motifIcon:Icons.sailing_rounded,backdropStart:Color(0xFFCFEAF6),backdropEnd:Color(0xFFF7FCFF),backdropOpacity:0.10,
    buttonHeight:42,navExtent:68,addPlacement:MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id:10,name:'Sunset Copper',
    description:'Copper sunset finance dashboard with a strong side menu and insight-heavy cards.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.drawer,calendarStructure:MoneyCalendarStructure.insights,
    canvas:Color(0xFFF8E1C5),surface:Color(0xFFFFF3E4),surfaceAlt:Color(0xFFF1C89E),
    primary:Color(0xFFB85A24),secondary:Color(0xFF8C5A32),border:Color(0xFFD09E70),
    positive:Color(0xFF4F7D47),negative:Color(0xFFB5443C),muted:Color(0xFF785B43),dayTotal:Color(0xFF9A4B24),
    radius:12,buttonRadius:10,cardElevation:1,
    motifIcon:Icons.wb_twilight_rounded,backdropStart:Color(0xFFECA85B),backdropEnd:Color(0xFFFFE8C7),backdropOpacity:0.13,
    buttonHeight:44,navExtent:66,addPlacement:MoneyAddPlacement.closingCard,
  ),
  MoneyLayoutSpec(
    id:11,name:'Garden Mint',
    description:'Fresh botanical layout with oversized round controls and soft mint cards.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.floating,calendarStructure:MoneyCalendarStructure.bento,
    canvas:Color(0xFFEEF8EC),surface:Color(0xFFFCFFFA),surfaceAlt:Color(0xFFDFF1DC),
    primary:Color(0xFF3C9561),secondary:Color(0xFF63A5B5),border:Color(0xFFB8D7B7),
    positive:Color(0xFF328457),negative:Color(0xFFC4524C),muted:Color(0xFF5D7660),dayTotal:Color(0xFF347A54),
    radius:30,buttonRadius:30,cardElevation:2,
    motifIcon:Icons.yard_rounded,backdropStart:Color(0xFFD8F0D4),backdropEnd:Color(0xFFF7F2D3),backdropOpacity:0.13,
    buttonHeight:52,navExtent:82,addPlacement:MoneyAddPlacement.floatingCenter,
  ),
  MoneyLayoutSpec(
    id:12,name:'Arctic Blue',
    description:'Icy sidebar card stack with crisp blue totals and compact planning controls.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.side,calendarStructure:MoneyCalendarStructure.calendarFirst,
    canvas:Color(0xFFEAF4FB),surface:Color(0xFFF9FCFF),surfaceAlt:Color(0xFFDDEBF7),
    primary:Color(0xFF2777B8),secondary:Color(0xFF5CA8D3),border:Color(0xFFAAC9E0),
    positive:Color(0xFF307D58),negative:Color(0xFFC24C4C),muted:Color(0xFF557086),dayTotal:Color(0xFF245F9A),
    radius:14,buttonRadius:12,cardElevation:1,
    motifIcon:Icons.ac_unit_rounded,backdropStart:Color(0xFFD7ECFA),backdropEnd:Color(0xFFF8FCFF),backdropOpacity:0.12,
    buttonHeight:42,navExtent:74,addPlacement:MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id:13,name:'Vintage Ledger',
    description:'Retro finance-book styling with compact rectangular controls and paper warmth.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.drawer,calendarStructure:MoneyCalendarStructure.ledger,
    canvas:Color(0xFFF0DFC1),surface:Color(0xFFFFF3D7),surfaceAlt:Color(0xFFE8D0A8),
    primary:Color(0xFF7B4C25),secondary:Color(0xFF9A6B39),border:Color(0xFFB79367),
    positive:Color(0xFF557444),negative:Color(0xFFA84A3D),muted:Color(0xFF6F5A45),dayTotal:Color(0xFF70431F),
    radius:4,buttonRadius:4,cardElevation:0,
    motifIcon:Icons.menu_book_rounded,backdropStart:Color(0xFFE2C28F),backdropEnd:Color(0xFFFFEED0),backdropOpacity:0.11,
    buttonHeight:38,navExtent:60,addPlacement:MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id:14,name:'Lavender Mist',
    description:'Soft lavender interface with pill controls, airy spacing and calm rounded panels.',
    dark:false,wideFocused:false,navigation:MoneyLayoutNav.top,calendarStructure:MoneyCalendarStructure.summaryFirst,
    canvas:Color(0xFFF6F0FC),surface:Color(0xFFFFFBFF),surfaceAlt:Color(0xFFEDE0F7),
    primary:Color(0xFF8B63C7),secondary:Color(0xFFD175B0),border:Color(0xFFD5C1E5),
    positive:Color(0xFF4A815F),negative:Color(0xFFC35368),muted:Color(0xFF74667E),dayTotal:Color(0xFF7655AE),
    radius:26,buttonRadius:28,cardElevation:1,
    motifIcon:Icons.spa_rounded,backdropStart:Color(0xFFE8D8F6),backdropEnd:Color(0xFFFFEFF7),backdropOpacity:0.12,
    buttonHeight:46,navExtent:62,addPlacement:MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id:15,name:'Slate Executive',
    description:'Dark landscape executive workspace with restrained gold accents and strong panels.',
    dark:true,wideFocused:true,navigation:MoneyLayoutNav.rail,calendarStructure:MoneyCalendarStructure.wide,
    canvas:Color(0xFF11171D),surface:Color(0xFF1A222A),surfaceAlt:Color(0xFF242E38),
    primary:Color(0xFFD3AA52),secondary:Color(0xFF7CA6BF),border:Color(0xFF3C4B57),
    positive:Color(0xFF63C990),negative:Color(0xFFFF7470),muted:Color(0xFFAAB5BE),dayTotal:Color(0xFF2B4658),
    radius:8,buttonRadius:6,cardElevation:1,
    motifIcon:Icons.business_center_rounded,backdropStart:Color(0xFF0C1116),backdropEnd:Color(0xFF202B34),backdropOpacity:0.10,
    buttonHeight:40,navExtent:66,addPlacement:MoneyAddPlacement.closingCard,
  ),
];

MoneyLayoutSpec moneyLayout(int index) =>
    moneyLayouts[index.clamp(0,moneyLayouts.length-1).toInt()];

class MoneyThemeBackdrop extends StatelessWidget {
  final MoneyLayoutSpec layout;
  final Widget child;
  const MoneyThemeBackdrop({super.key,required this.layout,required this.child});

  @override Widget build(BuildContext context){
    return LayoutBuilder(builder:(context,constraints){
      final motifSize=(constraints.maxWidth*0.70).clamp(120.0,420.0).toDouble();
      return DecoratedBox(
        decoration:BoxDecoration(
          gradient:LinearGradient(
            begin:Alignment.topLeft,
            end:Alignment.bottomRight,
            colors:[layout.backdropStart,layout.canvas,layout.backdropEnd],
          ),
        ),
        child:Stack(fit:StackFit.expand,children:[
          Positioned(
            right:-motifSize*0.18,
            top:-motifSize*0.16,
            child:IgnorePointer(child:Icon(
              layout.motifIcon,
              size:motifSize,
              color:layout.primary.withValues(alpha:layout.backdropOpacity),
            )),
          ),
          Positioned(
            left:-motifSize*0.28,
            bottom:-motifSize*0.34,
            child:IgnorePointer(child:Icon(
              layout.motifIcon,
              size:motifSize*0.72,
              color:layout.secondary.withValues(alpha:layout.backdropOpacity*0.72),
            )),
          ),
          child,
        ]),
      );
    });
  }
}

double moneyContrastRatio(Color a,Color b){
  final aLum=a.computeLuminance();
  final bLum=b.computeLuminance();
  final lighter=aLum>bLum?aLum:bLum;
  final darker=aLum>bLum?bLum:aLum;
  return (lighter+0.05)/(darker+0.05);
}

Color moneyReadableForeground(Color background){
  const dark=Color(0xFF071820);
  const light=Colors.white;
  return moneyContrastRatio(dark,background)>=moneyContrastRatio(light,background)
      ?dark
      :light;
}

/// Keeps a preset's hue but forces highlights away from similarly bright
/// surfaces. Light backgrounds receive darker accents; dark backgrounds
/// receive lighter accents. This is deliberately shared by every preset so
/// user-selected colours can never turn important controls into low-contrast
/// decoration.
Color moneyReadableHighlight(
  Color requested,
  Color background,{
  Color? alternateBackground,
  double minimumRatio=4.5,
}){
  bool passes(Color candidate)=>
      moneyContrastRatio(candidate,background)>=minimumRatio &&
      (alternateBackground==null ||
       moneyContrastRatio(candidate,alternateBackground)>=minimumRatio);
  if(passes(requested))return requested;

  final backgrounds=<Color>[background,if(alternateBackground!=null)alternateBackground];
  final averageLuminance=
      backgrounds.fold<double>(0,(sum,color)=>sum+color.computeLuminance())/backgrounds.length;
  final lighten=averageLuminance<0.35;
  final hsl=HSLColor.fromColor(requested);
  final targetLightness=lighten?0.96:0.10;

  for(var step=1;step<=32;step++){
    final t=step/32.0;
    final next=hsl.lightness+(targetLightness-hsl.lightness)*t;
    final candidate=hsl.withLightness(next.clamp(0.0,1.0).toDouble()).toColor();
    if(passes(candidate))return candidate;
  }

  const darkFallback=Color(0xFF071820);
  const lightFallback=Colors.white;
  if(passes(lightFallback))return lightFallback;
  if(passes(darkFallback))return darkFallback;
  return moneyContrastRatio(lightFallback,background)>=
          moneyContrastRatio(darkFallback,background)
      ?lightFallback
      :darkFallback;
}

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
  final Color onDayTotal;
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
    required this.onDayTotal,
    required this.onSurface,
  });
}

/// Resolves a layout palette against the user's current light/dark preference.
/// Every semantic highlight is contrast-checked against the surfaces where it
/// is used, rather than trusting the raw preset swatch.
MoneyLayoutColors moneyLayoutColors(BuildContext context,MoneyLayoutSpec layout){
  final theme=Theme.of(context);
  final scheme=theme.colorScheme;
  final nativeBrightness=layout.dark==(theme.brightness==Brightness.dark);
  final canvas=nativeBrightness?layout.canvas:theme.scaffoldBackgroundColor;
  final surface=nativeBrightness?layout.surface:scheme.surface;
  final surfaceAlt=nativeBrightness?layout.surfaceAlt:scheme.surfaceContainerHigh;
  final primary=moneyReadableHighlight(
    scheme.primary,
    surface,
    alternateBackground:canvas,
  );
  final secondary=moneyReadableHighlight(
    nativeBrightness?layout.secondary:scheme.secondary,
    surface,
    alternateBackground:surfaceAlt,
  );
  final border=moneyReadableHighlight(
    nativeBrightness?layout.border:theme.dividerColor,
    surface,
    alternateBackground:canvas,
    minimumRatio:3,
  );
  final positive=moneyReadableHighlight(
    scheme.tertiary,
    surface,
    alternateBackground:surfaceAlt,
  );
  final negative=moneyReadableHighlight(
    scheme.error,
    surface,
    alternateBackground:surfaceAlt,
  );
  final muted=moneyReadableHighlight(
    nativeBrightness?layout.muted:scheme.onSurfaceVariant,
    surface,
    alternateBackground:surfaceAlt,
  );
  final dayTotal=moneyReadableHighlight(
    nativeBrightness?layout.dayTotal:primary,
    surfaceAlt,
    alternateBackground:surface,
  );
  return MoneyLayoutColors(
    canvas:canvas,
    surface:surface,
    surfaceAlt:surfaceAlt,
    primary:primary,
    secondary:secondary,
    border:border,
    positive:positive,
    negative:negative,
    muted:muted,
    dayTotal:dayTotal,
    onDayTotal:moneyReadableForeground(dayTotal),
    onSurface:moneyReadableForeground(surface),
  );
}

class MoneyNoTransitionsPageTransitionsBuilder extends PageTransitionsBuilder {
  const MoneyNoTransitionsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

ThemeData moneyLayoutTheme({
  required MoneyLayoutSpec layout,
  required Brightness brightness,
  required Color accent,
  required bool compact,
  required bool highContrast,
  required int brightnessLevel,
  required bool reduceAnimation,
}) {
  final isDark=brightness==Brightness.dark;
  final nativeBrightness=layout.dark==isDark;
  final seeded=ColorScheme.fromSeed(seedColor:accent,brightness:brightness);

  Color tone(Color value){
    final amount=(brightnessLevel.clamp(1,3)-1)*0.045;
    return Color.lerp(value,Colors.white,amount)!;
  }

  final canvas=tone(nativeBrightness
      ?layout.canvas
      :(isDark?const Color(0xFF0B1520):seeded.surfaceContainerLowest));
  final surface=tone(nativeBrightness?layout.surface:seeded.surface);
  final surfaceAlt=tone(nativeBrightness
      ?layout.surfaceAlt
      :(isDark?seeded.surfaceContainerHigh:seeded.surfaceContainerLow));

  final primary=moneyReadableHighlight(
    accent,
    surface,
    alternateBackground:canvas,
  );
  final secondary=moneyReadableHighlight(
    nativeBrightness?layout.secondary:seeded.secondary,
    surface,
    alternateBackground:surfaceAlt,
  );
  final positive=moneyReadableHighlight(
    nativeBrightness?layout.positive:seeded.tertiary,
    surface,
    alternateBackground:surfaceAlt,
  );
  final negative=moneyReadableHighlight(
    nativeBrightness?layout.negative:seeded.error,
    surface,
    alternateBackground:surfaceAlt,
  );
  final muted=moneyReadableHighlight(
    nativeBrightness?layout.muted:seeded.onSurfaceVariant,
    surface,
    alternateBackground:surfaceAlt,
  );
  final baseBorder=nativeBrightness?layout.border:seeded.outlineVariant;
  final border=moneyReadableHighlight(
    highContrast
        ?(isDark?Colors.white70:const Color(0xFF40515B))
        :baseBorder,
    surface,
    alternateBackground:canvas,
    minimumRatio:highContrast?4.5:3,
  );
  final onSurface=moneyReadableForeground(surface);
  final onPrimary=moneyReadableForeground(primary);
  final onSecondary=moneyReadableForeground(secondary);
  final onPositive=moneyReadableForeground(positive);
  final onNegative=moneyReadableForeground(negative);
  final tokens=layout.tokens;
  final baseTextTheme=ThemeData(
    brightness:brightness,
    useMaterial3:true,
  ).textTheme;
  final presetTextTheme=baseTextTheme.copyWith(
    bodyMedium:baseTextTheme.bodyMedium?.copyWith(fontSize:tokens.bodySize),
    titleMedium:baseTextTheme.titleMedium?.copyWith(
      fontSize:tokens.titleSize-2,
      fontWeight:FontWeight.w800,
    ),
    titleLarge:baseTextTheme.titleLarge?.copyWith(
      fontSize:tokens.titleSize,
      fontWeight:FontWeight.w900,
    ),
  );

  final scheme=seeded.copyWith(
    primary:primary,
    onPrimary:onPrimary,
    secondary:secondary,
    onSecondary:onSecondary,
    tertiary:positive,
    onTertiary:onPositive,
    error:negative,
    onError:onNegative,
    surface:surface,
    onSurface:onSurface,
    onSurfaceVariant:muted,
    outline:border,
    outlineVariant:border,
  );

  const noTransitions=MoneyNoTransitionsPageTransitionsBuilder();
  final transitionTheme=reduceAnimation
      ?const PageTransitionsTheme(
          builders:<TargetPlatform,PageTransitionsBuilder>{
            TargetPlatform.android:noTransitions,
            TargetPlatform.fuchsia:noTransitions,
            TargetPlatform.iOS:noTransitions,
            TargetPlatform.linux:noTransitions,
            TargetPlatform.macOS:noTransitions,
            TargetPlatform.windows:noTransitions,
          },
        )
      :const PageTransitionsTheme();

  return ThemeData(
    colorScheme:scheme,
    brightness:brightness,
    useMaterial3:true,
    pageTransitionsTheme:transitionTheme,
    materialTapTargetSize:MaterialTapTargetSize.padded,
    visualDensity:compact?VisualDensity.compact:VisualDensity.comfortable,
    textTheme:presetTextTheme,
    iconTheme:IconThemeData(size:tokens.iconSize,color:onSurface),
    scaffoldBackgroundColor:canvas,
    canvasColor:canvas,
    dividerColor:border,
    appBarTheme:AppBarTheme(
      backgroundColor:layout.navigation==MoneyLayoutNav.top?surface:canvas,
      foregroundColor:onSurface,
      elevation:layout.cardElevation,
      scrolledUnderElevation:0,
      titleTextStyle:TextStyle(fontSize:tokens.titleSize,fontWeight:FontWeight.w900,color:onSurface),
    ),
    cardTheme:CardThemeData(
      color:surface,
      elevation:layout.cardElevation,
      margin:EdgeInsets.symmetric(vertical:tokens.sectionGap/2),
      shape:RoundedRectangleBorder(
        borderRadius:BorderRadius.circular(layout.radius),
        side:BorderSide(
          color:border,
          width:highContrast?tokens.borderWidth+0.5:tokens.borderWidth,
        ),
      ),
    ),
    navigationBarTheme:NavigationBarThemeData(
      backgroundColor:surface,
      indicatorColor:primary.withValues(alpha:isDark?0.24:0.18),
      iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(
        color:states.contains(WidgetState.selected)?primary:muted,
      )),
      labelTextStyle:WidgetStateProperty.resolveWith((states)=>TextStyle(
        fontSize:11,
        fontWeight:states.contains(WidgetState.selected)?FontWeight.w900:FontWeight.w600,
        color:states.contains(WidgetState.selected)?primary:muted,
      )),
    ),
    navigationRailTheme:NavigationRailThemeData(
      backgroundColor:surface,
      indicatorColor:primary.withValues(alpha:isDark?0.24:0.18),
      selectedIconTheme:IconThemeData(color:primary),
      unselectedIconTheme:IconThemeData(color:muted),
      selectedLabelTextStyle:TextStyle(color:primary,fontWeight:FontWeight.w900),
      unselectedLabelTextStyle:TextStyle(color:muted,fontWeight:FontWeight.w600),
    ),
    drawerTheme:DrawerThemeData(backgroundColor:surface),
    inputDecorationTheme:InputDecorationTheme(
      filled:true,
      fillColor:surfaceAlt,
      labelStyle:TextStyle(color:muted),
      hintStyle:TextStyle(color:muted),
      border:OutlineInputBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
      enabledBorder:OutlineInputBorder(
        borderRadius:BorderRadius.circular(layout.buttonRadius),
        borderSide:BorderSide(color:border),
      ),
      focusedBorder:OutlineInputBorder(
        borderRadius:BorderRadius.circular(layout.buttonRadius),
        borderSide:BorderSide(color:primary,width:2),
      ),
    ),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      backgroundColor:primary,
      foregroundColor:onPrimary,
      minimumSize:Size(0,layout.buttonHeight),
      padding:EdgeInsets.symmetric(horizontal:tokens.controlHorizontalPadding),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      foregroundColor:primary,
      side:BorderSide(color:primary,width:1.2),
      minimumSize:Size(0,layout.buttonHeight),
      padding:EdgeInsets.symmetric(horizontal:tokens.controlHorizontalPadding),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(
      foregroundColor:primary,
      minimumSize:const Size(48,48),
      padding:const EdgeInsets.symmetric(horizontal:12),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    iconButtonTheme:IconButtonThemeData(style:IconButton.styleFrom(
      foregroundColor:primary,
      minimumSize:const Size(48,48),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    )),
    popupMenuTheme:PopupMenuThemeData(
      color:surface,
      textStyle:TextStyle(color:onSurface),
      shape:RoundedRectangleBorder(
        borderRadius:BorderRadius.circular(layout.buttonRadius),
        side:BorderSide(color:border),
      ),
    ),
    dropdownMenuTheme:DropdownMenuThemeData(
      textStyle:TextStyle(color:onSurface),
      inputDecorationTheme:InputDecorationTheme(
        filled:true,
        fillColor:surfaceAlt,
        border:OutlineInputBorder(
          borderRadius:BorderRadius.circular(layout.buttonRadius),
        ),
      ),
      menuStyle:MenuStyle(
        backgroundColor:WidgetStatePropertyAll(surface),
        shape:WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius:BorderRadius.circular(layout.buttonRadius),
            side:BorderSide(color:border),
          ),
        ),
      ),
    ),
    switchTheme:SwitchThemeData(
      thumbColor:WidgetStateProperty.resolveWith(
        (states)=>states.contains(WidgetState.selected)?onPrimary:muted,
      ),
      trackColor:WidgetStateProperty.resolveWith(
        (states)=>states.contains(WidgetState.selected)
            ?primary
            :border.withValues(alpha:0.72),
      ),
      trackOutlineColor:WidgetStatePropertyAll(border),
    ),
    segmentedButtonTheme:SegmentedButtonThemeData(
      style:ButtonStyle(
        foregroundColor:WidgetStateProperty.resolveWith(
          (states)=>states.contains(WidgetState.selected)?onPrimary:onSurface,
        ),
        backgroundColor:WidgetStateProperty.resolveWith(
          (states)=>states.contains(WidgetState.selected)?primary:surfaceAlt,
        ),
        side:WidgetStatePropertyAll(BorderSide(color:border)),
        shape:WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius:BorderRadius.circular(layout.buttonRadius),
          ),
        ),
        minimumSize:const WidgetStatePropertyAll(Size(48,48)),
      ),
    ),
    datePickerTheme:DatePickerThemeData(
      backgroundColor:surface,
      foregroundColor:onSurface,
      shape:RoundedRectangleBorder(
        borderRadius:BorderRadius.circular(layout.radius+2),
        side:BorderSide(color:border),
      ),
    ),
    floatingActionButtonTheme:FloatingActionButtonThemeData(
      backgroundColor:primary,
      foregroundColor:onPrimary,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius+4)),
    ),
    chipTheme:ChipThemeData(
      backgroundColor:surfaceAlt,
      selectedColor:primary.withValues(alpha:isDark?0.26:0.20),
      labelStyle:TextStyle(color:onSurface),
      side:BorderSide(color:border),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.buttonRadius)),
    ),
    listTileTheme:ListTileThemeData(
      iconColor:primary,
      textColor:onSurface,
      contentPadding:EdgeInsets.symmetric(horizontal:tokens.pagePadding),
    ),
    dialogTheme:DialogThemeData(
      backgroundColor:surface,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(layout.radius+2)),
    ),
    snackBarTheme:SnackBarThemeData(
      backgroundColor:primary,
      contentTextStyle:TextStyle(color:onPrimary,fontWeight:FontWeight.w700),
      actionTextColor:onPrimary,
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
            return FocusTraversalGroup(
              policy:OrderedTraversalPolicy(),
              child:GridView.builder(
                shrinkWrap:true,itemCount:moneyLayouts.length,
                gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount:columns,crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.12,
                ),
                itemBuilder:(context,index){
                  final layout=moneyLayouts[index],active=selected==index;
                  final primary=moneyReadableHighlight(
                    layout.primary,
                    layout.surface,
                    alternateBackground:layout.canvas,
                  );
                  final secondary=moneyReadableHighlight(
                    layout.secondary,
                    layout.canvas,
                    alternateBackground:layout.surface,
                  );
                  final muted=moneyReadableHighlight(
                    layout.muted,
                    layout.canvas,
                    alternateBackground:layout.surface,
                  );
                  final border=moneyReadableHighlight(
                    layout.border,
                    layout.canvas,
                    alternateBackground:layout.surface,
                    minimumRatio:3,
                  );
                  final onCanvas=moneyReadableForeground(layout.canvas);
                  return Container(
                    padding:const EdgeInsets.all(8),
                    decoration:BoxDecoration(
                      color:layout.canvas,
                      borderRadius:BorderRadius.circular(16),
                      border:Border.all(color:active?primary:border,width:active?3:1),
                    ),
                    child:Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      children:[
                        Expanded(
                          child:FocusTraversalOrder(
                            order:NumericFocusOrder(index*2.0),
                            child:Semantics(
                              button:true,
                              selected:active,
                              label:'${layout.name} layout preset',
                              hint:'Activate to select this preset.',
                              child:InkWell(
                                canRequestFocus:true,
                                focusColor:primary.withValues(alpha:0.16),
                                borderRadius:BorderRadius.circular(12),
                                onTap:()=>setState(()=>selected=index),
                                child:ConstrainedBox(
                                  constraints:const BoxConstraints(
                                    minWidth:48,
                                    minHeight:48,
                                  ),
                                  child:Column(
                                    crossAxisAlignment:CrossAxisAlignment.start,
                                    children:[
                                      Expanded(child:_MiniCalendar(layout:layout)),
                                      const SizedBox(height:7),
                                      Row(children:[
                                        Expanded(child:Text(layout.name,maxLines:1,overflow:TextOverflow.ellipsis,
                                          style:TextStyle(color:onCanvas,fontWeight:FontWeight.w900))),
                                        if(layout.wideFocused)Container(
                                          padding:const EdgeInsets.symmetric(horizontal:5,vertical:2),
                                          decoration:BoxDecoration(color:secondary.withValues(alpha:0.18),borderRadius:BorderRadius.circular(8)),
                                          child:Text('WIDE',style:TextStyle(color:secondary,fontSize:8,fontWeight:FontWeight.w900)),
                                        ),
                                      ]),
                                      Text(layout.description,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:muted,fontSize:9)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment:Alignment.centerRight,
                          child:FocusTraversalOrder(
                            order:NumericFocusOrder(index*2.0+1),
                            child:TextButton(
                              onPressed:()=>Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder:(_)=>MoneyLayoutPreview(layout:layout),
                                ),
                              ),
                              child:const Text('Open preview'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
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
  AppDestination page=AppDestination.calendar;

  Widget _topDestination(AppDestination target,Color primary,Color muted){
    final selected=page==target;
    return Semantics(
      button:true,
      selected:selected,
      label:'${target.label} preview tab',
      excludeSemantics:true,
      child:InkWell(
        canRequestFocus:true,
        focusColor:primary.withValues(alpha:0.16),
        onTap:()=>setState(()=>page=target),
        child:ConstrainedBox(
          constraints:const BoxConstraints(minWidth:48,minHeight:48),
          child:Container(
            alignment:Alignment.center,
            decoration:BoxDecoration(
              border:Border(bottom:BorderSide(color:selected?primary:Colors.transparent,width:3)),
            ),
            child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
              Icon(target.icon,size:18,color:selected?primary:muted),
              const SizedBox(height:2),
              Text(target.label,style:TextStyle(fontSize:9,fontWeight:selected?FontWeight.w900:FontWeight.w600,color:selected?primary:muted)),
            ]),
          ),
        ),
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
      reduceAnimation:false,
    );
    final previewMuted=moneyReadableHighlight(
      l.muted,
      theme.colorScheme.surface,
      alternateBackground:theme.scaffoldBackgroundColor,
    );
    final topNav=l.navigation==MoneyLayoutNav.top
      ?PreferredSize(
          preferredSize:Size.fromHeight(l.navExtent.clamp(48.0,82.0).toDouble()),
          child:Row(children:[
            for(final target in AppDestination.values)Expanded(child:_topDestination(target,theme.colorScheme.primary,previewMuted)),
          ]),
        )
      :null;

    Widget? bottomNav;
    if(l.navigation==MoneyLayoutNav.bottom){
      bottomNav=NavigationBar(
        height:l.navExtent.clamp(58.0,86.0).toDouble(),
        selectedIndex:page.index,onDestinationSelected:(i)=>setState(()=>page=AppDestination.values[i]),
        destinations:[for(final target in AppDestination.values)NavigationDestination(icon:Icon(target.icon),label:target.label)],
      );
    }else if(l.navigation==MoneyLayoutNav.floating){
      bottomNav=SafeArea(
        minimum:const EdgeInsets.fromLTRB(14,0,14,10),
        child:ClipRRect(
          borderRadius:BorderRadius.circular(l.radius+8),
          child:NavigationBar(
            height:l.navExtent.clamp(58.0,88.0).toDouble(),
            selectedIndex:page.index,onDestinationSelected:(i)=>setState(()=>page=AppDestination.values[i]),
            destinations:[for(final target in AppDestination.values)NavigationDestination(icon:Icon(target.icon),label:target.label)],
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
            Text('Demo preview • no real financial data',style:TextStyle(fontSize:10,color:previewMuted)),
          ]),
          bottom:topNav,
        ),
        drawer:l.navigation==MoneyLayoutNav.drawer
          ?NavigationDrawer(
              selectedIndex:page.index,
              onDestinationSelected:(i){Navigator.of(context).pop();setState(()=>page=AppDestination.values[i]);},
              children:[
                const Padding(
                  padding:EdgeInsets.fromLTRB(28,20,16,10),
                  child:Text('Money Calendar',style:TextStyle(fontWeight:FontWeight.w900)),
                ),
                for(final target in AppDestination.values)NavigationDrawerDestination(icon:Icon(target.icon),label:Text(target.label)),
              ],
            )
          :null,
        body:MoneyThemeBackdrop(layout:l,child:SafeArea(child:_previewBody(l))),
        bottomNavigationBar:bottomNav,
      ),
    );
  }

  Widget _previewBody(MoneyLayoutSpec l){
    final baseContent=page==AppDestination.calendar?_DemoCalendar(layout:l)
      :page==AppDestination.recurring?_DemoList(layout:l,title:'Recurring payments',rows:const ['Salary  +£2,450.00','Mortgage  -£825.00','Energy  -£118.00'])
      :page==AppDestination.balance?_DemoList(layout:l,title:'Balance',rows:const ['Current account  £1,482.20','Savings  £2,100.00','Available cash  £3,582.20'])
      :page==AppDestination.debts?_DemoList(layout:l,title:'Debts',rows:const ['Credit card  £760.00','Loan  £4,250.00','Next payment  £180.00'])
      :_DemoList(layout:l,title:'Settings',rows:const ['Appearance & display','Calendar & planning','Security & privacy','Backup & sync']);

    Widget content=baseContent;
    if(l.wideFocused&&page==AppDestination.calendar){
      content=LayoutBuilder(
        builder:(context,constraints){
          if(constraints.maxWidth<620)return baseContent;
          return Row(children:[
            Expanded(flex:2,child:baseContent),
            SizedBox(
              width:220,
              child:_DemoList(
                layout:l,
                title:'Pinned day details',
                rows:const[
                  'Starting balance  £1,320.00',
                  'Salary  +£2,450.00',
                  'Energy  -£118.00',
                  'End of day  £3,652.00',
                ],
              ),
            ),
          ]);
        },
      );
    }

    if(l.navigation!=MoneyLayoutNav.rail&&l.navigation!=MoneyLayoutNav.side)return content;
    return FocusTraversalGroup(
      policy:ReadingOrderTraversalPolicy(),
      child:Row(children:[
        NavigationRail(
          minWidth:l.navExtent.clamp(64.0,92.0).toDouble(),
          selectedIndex:page.index,onDestinationSelected:(i)=>setState(()=>page=AppDestination.values[i]),labelType:NavigationRailLabelType.all,
          destinations:[for(final target in AppDestination.values)NavigationRailDestination(icon:Icon(target.icon),label:Text(target.label))],
        ),
        const VerticalDivider(width:1),Expanded(child:content),
      ]),
    );
  }
}

class _MiniCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _MiniCalendar({required this.layout});

  Widget _tinyNav(Color primary,Color muted){
    return Row(children:[
      for(final target in AppDestination.values)Expanded(child:Container(
        margin:const EdgeInsets.symmetric(horizontal:1),
        height:target==AppDestination.calendar?5:3,
        decoration:BoxDecoration(
          color:target==AppDestination.calendar?primary:muted.withValues(alpha:0.55),
          borderRadius:BorderRadius.circular(3),
        ),
      )),
    ]);
  }

  @override Widget build(BuildContext context){
    final primary=moneyReadableHighlight(layout.primary,layout.surface,alternateBackground:layout.canvas);
    final secondary=moneyReadableHighlight(layout.secondary,layout.surface,alternateBackground:layout.canvas);
    final muted=moneyReadableHighlight(layout.muted,layout.surface,alternateBackground:layout.canvas);
    final border=moneyReadableHighlight(layout.border,layout.surface,alternateBackground:layout.canvas,minimumRatio:3);
    final negative=moneyReadableHighlight(layout.negative,layout.surfaceAlt,alternateBackground:layout.surface);
    final dayTotal=moneyReadableHighlight(layout.dayTotal,layout.surfaceAlt,alternateBackground:layout.surface);
    final sideNav=layout.navigation==MoneyLayoutNav.rail||layout.navigation==MoneyLayoutNav.drawer||layout.navigation==MoneyLayoutNav.side;
    final topNav=layout.navigation==MoneyLayoutNav.top;
    final bottomNav=layout.navigation==MoneyLayoutNav.bottom||layout.navigation==MoneyLayoutNav.floating;
    final grid=GridView.count(
      physics:const NeverScrollableScrollPhysics(),
      crossAxisCount:7,crossAxisSpacing:2,mainAxisSpacing:2,
      children:[for(var i=0;i<28;i++)Container(
        decoration:BoxDecoration(
          color:layout.surfaceAlt,
          borderRadius:BorderRadius.circular(layout.calendarStructure==MoneyCalendarStructure.ledger?1:3),
          border:Border.all(color:border,width:.8),
        ),
        child:Align(alignment:Alignment.bottomCenter,child:Container(height:4,color:i%8==0?negative:dayTotal)),
      )],
    );
    return ClipRRect(
      borderRadius:BorderRadius.circular(layout.radius.clamp(6,18).toDouble()),
      child:MoneyThemeBackdrop(
        layout:layout,
        child:Container(
      color:layout.surface.withValues(alpha:layout.glassSurface?0.82:0.96),
      padding:const EdgeInsets.all(6),
      child:Column(children:[
        Row(children:[
          Container(width:28,height:7,decoration:BoxDecoration(color:primary,borderRadius:BorderRadius.circular(4))),
          const Spacer(),
          Container(width:18,height:7,decoration:BoxDecoration(color:secondary,borderRadius:BorderRadius.circular(4))),
        ]),
        if(topNav)...[const SizedBox(height:4),_tinyNav(primary,muted)],
        const SizedBox(height:5),
        Expanded(child:Row(children:[
          if(sideNav)...[
            Container(width:7,decoration:BoxDecoration(color:primary.withValues(alpha:0.28),borderRadius:BorderRadius.circular(4))),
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
                child:_tinyNav(primary,muted),
              ),
            )
          else _tinyNav(primary,muted),
        ],
      ]),
        ),
      ),
    );
  }
}

class _DemoCalendar extends StatelessWidget {
  final MoneyLayoutSpec layout;
  const _DemoCalendar({required this.layout});
  @override Widget build(BuildContext context){
    final colors=moneyLayoutColors(context,layout);
    const balances=['£1,320','£1,268','£1,150','£2,040','£1,998','£1,912','£1,840'];
    return ListView(padding:const EdgeInsets.all(12),children:[
      Wrap(spacing:8,runSpacing:8,children:[
        _demoMetric(context,layout,'Opening balance','£1,320.00',Icons.account_balance_wallet),
        _demoMetric(context,layout,'Closing balance','£1,840.00',Icons.flag),
      ]),
      const SizedBox(height:10),
      Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
        Row(children:[const Icon(Icons.chevron_left),const Spacer(),Text('September 2026',style:TextStyle(fontWeight:FontWeight.w900)),const Spacer(),const Icon(Icons.chevron_right)]),
        const SizedBox(height:8),
        GridView.count(
          shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:7,crossAxisSpacing:4,mainAxisSpacing:4,
          children:[for(var i=0;i<28;i++)Container(
            padding:const EdgeInsets.fromLTRB(5,5,5,0),
            decoration:BoxDecoration(color:colors.surfaceAlt,borderRadius:BorderRadius.circular(layout.radius.clamp(4,12).toDouble()),border:Border.all(color:i==17?colors.negative:colors.border)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${i+1}',style:const TextStyle(fontSize:10,fontWeight:FontWeight.w800)),
              const Spacer(),
              Container(
                width:double.infinity,padding:const EdgeInsets.symmetric(vertical:3),
                color:i==17?colors.negative:colors.dayTotal,
                child:Text('EOD ${balances[i%balances.length]}',textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:i==17?moneyReadableForeground(colors.negative):colors.onDayTotal,fontSize:6.2,fontWeight:FontWeight.w900)),
              ),
            ]),
          )],
        ),
      ]))),
    ]);
  }

  Widget _demoMetric(BuildContext context,MoneyLayoutSpec l,String label,String value,IconData icon){
    final colors=moneyLayoutColors(context,l);
    return SizedBox(
    width:210,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
      Icon(icon,color:colors.primary),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(label,style:TextStyle(fontSize:10,color:colors.muted)),Text(value,style:const TextStyle(fontWeight:FontWeight.w900)),
      ])),
    ]))),
  );
  }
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

