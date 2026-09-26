import '../engine.dart';
import '../models.dart';

Map<int,List<PaymentOccurrence>> buildRegionHistoryFreeze({
  required List<RecurringPayment> recurring,
  required String oldRegion,
  required Set<DateTime> customHolidays,
  required DateTime through,
}) {
  final cutoff=day(through);
  final result=<int,List<PaymentOccurrence>>{};

  for(final rule in recurring){
    final id=rule.id;
    if(id==null)continue;
    final start=rule.frozenThrough==null
        ?day(rule.startDate??DateTime(2000,1,1))
        :day(rule.frozenThrough!).add(const Duration(days:1));
    if(start.isAfter(cutoff)){
      result[id]=const <PaymentOccurrence>[];
      continue;
    }
    final holidays=holidaysForRange(
      start,
      cutoff,
      oldRegion,
      customHolidays,
    );
    final generated=recurringOccurrences(rule,start,cutoff,holidays);
    result[id]=[
      for(final event in generated)
        PaymentOccurrence(
          recurringPaymentId:id,
          date:event.date,
          name:event.name,
          amountCents:event.amountCents,
          direction:rule.direction,
          category:rule.category,
          iconKey:rule.iconKey,
        ),
    ];
  }

  return result;
}
