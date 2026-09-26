/// Offline UK bank-holiday rules plus a versioned authoritative exception set.
///
/// The baseline rules cover ordinary statutory holidays. [ _adjustments ] pins
/// published GOV.UK deviations/one-off holidays so exceptional years are not
/// guessed by an algorithm. Custom user holidays are layered on by engine.dart.
const String ukBankHolidayDatasetVersion =
    'govuk-bank-holidays-2019-2028-2026-09-26-v1';
const int ukBankHolidayAuthoritativeFromYear = 2019;
const int ukBankHolidayAuthoritativeThroughYear = 2028;

class _HolidayAdjustment {
  final Set<String> add;
  final Set<String> remove;

  const _HolidayAdjustment({
    this.add = const <String>{},
    this.remove = const <String>{},
  });
}

const Map<String,_HolidayAdjustment> _adjustments = {
  'all|2020': _HolidayAdjustment(
    add:<String>{'2020-05-08'},
    remove:<String>{'2020-05-04'},
  ),
  'all|2022': _HolidayAdjustment(
    add:<String>{
      '2022-06-02',
      '2022-06-03',
      '2022-09-19',
    },
    remove:<String>{'2022-05-30'},
  ),
  'all|2023': _HolidayAdjustment(
    add:<String>{'2023-05-08'},
  ),
  'scotland|2026': _HolidayAdjustment(
    add:<String>{'2026-06-15'},
  ),
};

bool ukBankHolidayYearIsAuthoritative(int year) =>
    year>=ukBankHolidayAuthoritativeFromYear &&
    year<=ukBankHolidayAuthoritativeThroughYear;

Set<DateTime> ukRegionalBankHolidays(int year,String region) {
  final normalizedRegion=_normalizeRegion(region);
  final out=<DateTime>{};

  void addObserved(DateTime date) {
    out.add(_substituteIfWeekend(date,out));
  }

  addObserved(DateTime(year,1,1));
  if(normalizedRegion=='scotland'){
    addObserved(DateTime(year,1,2));
  }

  final easter=_easterSunday(year);
  out.add(_day(easter.subtract(const Duration(days:2))));
  if(normalizedRegion!='scotland'){
    out.add(_day(easter.add(const Duration(days:1))));
  }

  out.add(_nthWeekday(year,5,DateTime.monday,1));
  out.add(_lastWeekday(year,5,DateTime.monday));

  if(normalizedRegion=='scotland'){
    out.add(_nthWeekday(year,8,DateTime.monday,1));
    addObserved(DateTime(year,11,30));
  }else{
    out.add(_lastWeekday(year,8,DateTime.monday));
  }

  if(normalizedRegion=='northern_ireland'){
    addObserved(DateTime(year,3,17));
    addObserved(DateTime(year,7,12));
  }

  addObserved(DateTime(year,12,25));
  addObserved(DateTime(year,12,26));

  _applyAdjustment(out,_adjustments['all|$year']);
  _applyAdjustment(out,_adjustments['$normalizedRegion|$year']);
  return out;
}

void _applyAdjustment(
  Set<DateTime> dates,
  _HolidayAdjustment? adjustment,
) {
  if(adjustment==null)return;
  for(final value in adjustment.remove){
    final target=DateTime.parse(value);
    dates.removeWhere((date)=>_sameDay(date,target));
  }
  for(final value in adjustment.add){
    dates.add(_day(DateTime.parse(value)));
  }
}

String _normalizeRegion(String value) {
  final normalized=value
      .trim()
      .toLowerCase()
      .replaceAll('&','and')
      .replaceAll(RegExp(r'[^a-z]+'),'_')
      .replaceAll(RegExp(r'_+'),'_')
      .replaceAll(RegExp(r'^_|_$'),'');
  switch(normalized){
    case 'england_wales':
    case 'england_and_wales':
      return 'england_wales';
    case 'scotland':
      return 'scotland';
    case 'northern_ireland':
      return 'northern_ireland';
    default:
      throw ArgumentError('Unsupported UK bank-holiday region: $value');
  }
}

DateTime _day(DateTime date)=>DateTime(date.year,date.month,date.day);

bool _sameDay(DateTime a,DateTime b)=>
    a.year==b.year&&a.month==b.month&&a.day==b.day;

DateTime _lastDayOfMonth(int year,int month)=>DateTime(year,month+1,0);

DateTime _nthWeekday(int year,int month,int weekday,int n) {
  var date=DateTime(year,month,1);
  while(date.weekday!=weekday){
    date=date.add(const Duration(days:1));
  }
  return date.add(Duration(days:7*(n-1)));
}

DateTime _lastWeekday(int year,int month,int weekday) {
  var date=_lastDayOfMonth(year,month);
  while(date.weekday!=weekday){
    date=date.subtract(const Duration(days:1));
  }
  return date;
}

DateTime _easterSunday(int year) {
  final a=year%19;
  final b=year~/100;
  final c=year%100;
  final d=b~/4;
  final e=b%4;
  final f=(b+8)~/25;
  final g=(b-f+1)~/3;
  final h=(19*a+b-d-g+15)%30;
  final i=c~/4;
  final k=c%4;
  final l=(32+2*e+2*i-h-k)%7;
  final m=(a+11*h+22*l)~/451;
  final month=(h+l-7*m+114)~/31;
  final dayOfMonth=((h+l-7*m+114)%31)+1;
  return DateTime(year,month,dayOfMonth);
}

DateTime _substituteIfWeekend(DateTime date,Set<DateTime> used) {
  var candidate=_day(date);
  while(
    candidate.weekday==DateTime.saturday ||
    candidate.weekday==DateTime.sunday ||
    used.any((existing)=>_sameDay(existing,candidate))
  ){
    candidate=candidate.add(const Duration(days:1));
  }
  return _day(candidate);
}
