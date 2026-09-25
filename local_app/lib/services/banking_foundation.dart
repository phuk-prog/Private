import '../database.dart';
import '../engine.dart';
import '../models.dart';

class BankTransactionInput {
  final int accountId;
  final String externalReference;
  final DateTime date;
  final String name;
  final int amountCents;
  final String direction;
  final String? category;
  final String? iconKey;
  final String providerStatus;
  final DateTime? observedAt;
  final DateTime? providerUpdatedAt;
  final DateTime? providerBookedAt;
  final int? syncBatchId;

  const BankTransactionInput({
    required this.accountId,
    required this.externalReference,
    required this.date,
    required this.name,
    required this.amountCents,
    required this.direction,
    this.category,
    this.iconKey,
    this.providerStatus='booked',
    this.observedAt,
    this.providerUpdatedAt,
    this.providerBookedAt,
    this.syncBatchId,
  });
}

class BankMatchDecision {
  final String state;
  final int? recurringPaymentId;
  final DateTime? scheduledDate;

  const BankMatchDecision({
    required this.state,
    this.recurringPaymentId,
    this.scheduledDate,
  });

  static const unmatched=BankMatchDecision(state:'unmatched');
}

class BankTransactionImportResult {
  final int transactionId;
  final bool duplicate;
  final BankMatchDecision match;

  const BankTransactionImportResult({
    required this.transactionId,
    required this.duplicate,
    required this.match,
  });
}

class BankTransactionIngestResult {
  final String status;
  final int? transactionId;
  final bool duplicate;
  final BankMatchDecision match;

  const BankTransactionIngestResult({
    required this.status,
    this.transactionId,
    this.duplicate=false,
    this.match=BankMatchDecision.unmatched,
  });
}

String normalizedBankBalanceType(String value) {
  final normalized=value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'),'_')
      .replaceAll(RegExp(r'_+'),'_')
      .replaceAll(RegExp(r'^_|_
  final bool applied;
  final int correctionCents;
  final int reportedCents;
  final bool updatedLinkedDebt;
  final bool trustedBalanceType;
  final String? balanceType;

  const BankBalanceReconciliationResult({
    required this.applied,
    required this.correctionCents,
    required this.reportedCents,
    this.updatedLinkedDebt=false,
    this.trustedBalanceType=true,
    this.balanceType,
  });
}

class _MatchCandidate {
  final RecurringPayment recurring;
  final DateTime scheduledDate;
  final int dateDistance;
  final int amountDistance;
  final bool nameRelated;

  const _MatchCandidate({
    required this.recurring,
    required this.scheduledDate,
    required this.dateDistance,
    required this.amountDistance,
    required this.nameRelated,
  });
}

class BankTransactionMatcher {
  static String _normalize(String value)=>value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'),' ')
      .trim();

  static bool _namesRelated(String a,String b){
    final x=_normalize(a);
    final y=_normalize(b);
    if(x.isEmpty||y.isEmpty)return false;
    if(x==y||x.contains(y)||y.contains(x))return true;
    final xt=x.split(' ').where((part)=>part.length>=3).toSet();
    final yt=y.split(' ').where((part)=>part.length>=3).toSet();
    return xt.intersection(yt).isNotEmpty;
  }

  static BankMatchDecision evaluate({
    required BankTransactionInput transaction,
    required Iterable<RecurringPayment> recurring,
    required Set<DateTime> holidays,
  }) {
    final high=<_MatchCandidate>[];
    final review=<_MatchCandidate>[];
    final txAmount=transaction.amountCents.abs();

    for(final rule in recurring){
      if(!rule.active||rule.id==null||rule.direction!=transaction.direction)continue;
      final candidates=recurringOccurrences(
        rule,
        transaction.date.subtract(const Duration(days:4)),
        transaction.date.add(const Duration(days:4)),
        holidays,
      );
      for(final event in candidates){
        final dateDistance=event.date.difference(day(transaction.date)).inDays.abs();
        final amountDelta=(event.amountCents.abs()-txAmount).abs();
        final candidate=_MatchCandidate(
          recurring:rule,
          scheduledDate:event.date,
          dateDistance:dateDistance,
          amountDistance:amountDelta,
          nameRelated:_namesRelated(transaction.name,rule.name),
        );
        if(amountDelta==0&&dateDistance<=1&&candidate.nameRelated){
          high.add(candidate);
          continue;
        }
        if(amountDelta==0&&dateDistance<=1){
          review.add(candidate);
          continue;
        }
        final percentTolerance=(rule.amountCents.abs()*5/100).round();
        final tolerance=percentTolerance>500?percentTolerance:500;
        if(dateDistance<=3&&amountDelta<=tolerance)review.add(candidate);
      }
    }

    int compare(_MatchCandidate a,_MatchCandidate b){
      if(a.nameRelated!=b.nameRelated)return a.nameRelated?-1:1;
      final byAmount=a.amountDistance.compareTo(b.amountDistance);
      if(byAmount!=0)return byAmount;
      return a.dateDistance.compareTo(b.dateDistance);
    }

    if(high.length==1){
      final candidate=high.single;
      return BankMatchDecision(
        state:'matched',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    if(high.isNotEmpty){
      high.sort(compare);
      final candidate=high.first;
      return BankMatchDecision(
        state:'review',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    if(review.isNotEmpty){
      review.sort(compare);
      final candidate=review.first;
      return BankMatchDecision(
        state:'review',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    return BankMatchDecision.unmatched;
  }
}

class BankingFoundationService {
  final LocalDatabase store;

  const BankingFoundationService(this.store);

  FinanceAccount _connectedAccount(int accountId){
    for(final account in store.balanceAccounts(activeOnly:false)){
      if(account.id==accountId){
        if(!account.isConnected){
          throw StateError('Bank data can only be attached to a connected account.');
        }
        return account;
      }
    }
    throw ArgumentError('Unknown account id: '+accountId.toString());
  }

  BankTransactionIngestResult ingestTransaction(BankTransactionInput input){
    final account=_connectedAccount(input.accountId);
    final reference=input.externalReference.trim();
    if(reference.isEmpty){
      throw const FormatException('Bank transaction reference is required.');
    }

    final status=input.providerStatus.trim().toLowerCase();
    final direction=input.direction=='in'?'in':'out';
    final observedAt=(input.observedAt??DateTime.now()).toUtc();

    if(status=='pending'){
      store.upsertBankPendingTransaction(BankPendingTransaction(
        accountId:account.id!,
        externalReference:reference,
        date:day(input.date),
        name:input.name.trim().isEmpty?'Pending bank transaction':input.name.trim(),
        amountCents:signedPaymentAmount(input.amountCents.abs(),direction),
        direction:direction,
        category:input.category??(direction=='in'?'Income':'Other'),
        iconKey:input.iconKey??(direction=='in'?'salary':'repeat'),
        observedAt:observedAt,
        providerUpdatedAt:input.providerUpdatedAt,
        syncBatchId:input.syncBatchId,
        providerStatus:'pending',
      ));
      return const BankTransactionIngestResult(status:'pending');
    }

    if(status=='rejected'||status=='removed'){
      store.deleteBankPendingTransaction(account.id!,reference);
      return BankTransactionIngestResult(status:status);
    }

    if(status!='booked'){
      throw FormatException('Unsupported bank transaction status: $status');
    }

    store.deleteBankPendingTransaction(account.id!,reference);
    final existing=store.bankTransactionByExternalReference(account.id!,reference);
    if(existing!=null){
      return BankTransactionIngestResult(
        status:'booked',
        transactionId:existing.id!,
        duplicate:true,
        match:BankMatchDecision(
          state:existing.matchState,
          recurringPaymentId:existing.matchedRecurringPaymentId,
          scheduledDate:existing.matchedScheduledDate,
        ),
      );
    }

    final rangeStart=input.date.subtract(const Duration(days:10));
    final rangeEnd=input.date.add(const Duration(days:10));
    final holidays=holidaysForRange(rangeStart,rangeEnd,store.region,store.holidays());
    final match=BankTransactionMatcher.evaluate(
      transaction:input,
      recurring:store.recurringPayments(),
      holidays:holidays,
    );
    final transaction=OneOffTransaction(
      date:day(input.date),
      name:input.name.trim().isEmpty?'Bank transaction':input.name.trim(),
      amountCents:signedPaymentAmount(input.amountCents.abs(),direction),
      direction:direction,
      category:input.category??(direction=='in'?'Income':'Other'),
      iconKey:input.iconKey??(direction=='in'?'salary':'repeat'),
      sourceType:'bank',
      accountId:account.id,
      externalReference:reference,
      matchState:match.state,
      matchedRecurringPaymentId:match.recurringPaymentId,
      matchedScheduledDate:match.scheduledDate,
      providerStatus:'booked',
      observedAt:observedAt,
      providerBookedAt:input.providerBookedAt,
      syncBatchId:input.syncBatchId,
    );
    final id=store.addOneOff(transaction);
    return BankTransactionIngestResult(
      status:'booked',
      transactionId:id,
      duplicate:false,
      match:match,
    );
  }

  BankTransactionImportResult importPostedTransaction(BankTransactionInput input){
    final result=ingestTransaction(input);
    if(result.status!='booked'||result.transactionId==null){
      throw StateError('Posted transaction import requires booked bank data.');
    }
    return BankTransactionImportResult(
      transactionId:result.transactionId!,
      duplicate:result.duplicate,
      match:result.match,
    );
  }

  void confirmRecurringMatch(
    int transactionId, {
    required int recurringPaymentId,
    required DateTime scheduledDate,
  }) {
    store.setBankTransactionMatch(
      transactionId,
      matchState:'matched',
      recurringPaymentId:recurringPaymentId,
      scheduledDate:scheduledDate,
    );
  }

  void rejectRecurringMatch(int transactionId){
    store.setBankTransactionMatch(transactionId,matchState:'unmatched');
  }

  BankBalanceReconciliationResult reconcileCashSnapshot({
    required DateTime date,
    required int calculatedAvailableCashCents,
    required List<BankBalanceSnapshotEntry> balances,
    required int syncBatchId,
    DateTime? effectiveAt,
    DateTime? observedAt,
  }) {
    if(balances.isEmpty){
      throw const FormatException('A complete account snapshot is required.');
    }
    for(final balance in balances){
      final accountId=balance.entry.accountId;
      if(accountId==null){
        throw const FormatException('Connected bank balances require an account id.');
      }
      _connectedAccount(accountId);
    }

    final cashBalances=balances.where((balance)=>!balance.entry.isLiability).toList();
    if(cashBalances.isEmpty){
      throw const FormatException('A cash balance snapshot requires at least one cash account.');
    }
    final reported=cashBalances.fold<int>(
      0,
      (sum,balance)=>sum+balance.entry.amountCents,
    );
    final correction=reported-calculatedAvailableCashCents;
    final normalizedTypes=cashBalances.map((x)=>x.normalizedType).toSet();
    final balanceType=normalizedTypes.length==1
        ?normalizedTypes.single
        :'mixed';
    final trusted=cashBalances.every((x)=>x.isTrustedBooked);
    final providerKeys=<String>{
      for(final balance in cashBalances)
        if(balance.entry.accountId!=null)
          ...[
            if(_connectedAccount(balance.entry.accountId!).providerKey!=null)
              _connectedAccount(balance.entry.accountId!).providerKey!,
          ],
    };
    final providerKey=providerKeys.length==1?providerKeys.single:null;
    final accountId=cashBalances.length==1?cashBalances.single.entry.accountId:null;

    if(!trusted){
      store.recordBalanceReconciliation(BalanceReconciliationRecord(
        date:day(date),
        accountId:accountId,
        accountKind:'cash',
        calculatedCents:calculatedAvailableCashCents,
        reportedCents:reported,
        correctionCents:correction,
        applied:false,
        note:'Informational bank balance; not trusted for automatic correction',
        effectiveAt:effectiveAt,
        observedAt:observedAt,
        syncBatchId:syncBatchId,
        balanceType:balanceType,
        providerKey:providerKey,
      ));
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
        trustedBalanceType:false,
        balanceType:balanceType,
      );
    }

    final threshold=store.bankBalanceCorrectionThresholdCents;
    final shouldApply=correction!=0&&correction.abs()>=threshold;
    if(!shouldApply){
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
        trustedBalanceType:true,
        balanceType:balanceType,
      );
    }

    store.saveBalanceCheck(
      day(date),
      balances.map((x)=>x.entry).toList(growable:false),
      sourceType:'bank',
      correctionCents:correction,
      sourceAccountId:accountId,
      sourceSyncBatchId:syncBatchId,
      effectiveAt:effectiveAt,
    );
    store.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:day(date),
      accountId:accountId,
      accountKind:'cash',
      calculatedCents:calculatedAvailableCashCents,
      reportedCents:reported,
      correctionCents:correction,
      note:'Connected bank booked-balance correction',
      effectiveAt:effectiveAt,
      observedAt:observedAt,
      syncBatchId:syncBatchId,
      balanceType:balanceType,
      providerKey:providerKey,
    ));
    return BankBalanceReconciliationResult(
      applied:true,
      correctionCents:correction,
      reportedCents:reported,
      trustedBalanceType:true,
      balanceType:balanceType,
    );
  }

  BankBalanceReconciliationResult reconcileLiability({
    required int accountId,
    required DateTime date,
    required int calculatedOwedCents,
    required int reportedOwedCents,
    required String balanceType,
    required int syncBatchId,
    DateTime? effectiveAt,
    DateTime? observedAt,
  }) {
    final account=_connectedAccount(accountId);
    if(!account.isLiability){
      throw StateError('Liability reconciliation requires a liability account.');
    }
    final calculated=calculatedOwedCents.abs();
    final reported=reportedOwedCents.abs();
    final correction=reported-calculated;
    final normalizedType=normalizedBankBalanceType(balanceType);
    final trusted=isTrustedBookedBalanceType(balanceType);

    if(!trusted){
      store.recordBalanceReconciliation(BalanceReconciliationRecord(
        date:day(date),
        accountId:account.id,
        accountKind:'liability',
        calculatedCents:calculated,
        reportedCents:reported,
        correctionCents:correction,
        applied:false,
        note:'Informational liability balance; not trusted for automatic correction',
        effectiveAt:effectiveAt,
        observedAt:observedAt,
        syncBatchId:syncBatchId,
        balanceType:normalizedType,
        providerKey:account.providerKey,
      ));
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
        trustedBalanceType:false,
        balanceType:normalizedType,
      );
    }

    final threshold=store.bankBalanceCorrectionThresholdCents;
    final shouldApply=correction!=0&&correction.abs()>=threshold;
    if(!shouldApply){
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
        trustedBalanceType:true,
        balanceType:normalizedType,
      );
    }

    var updatedDebt=false;
    if(account.linkedDebtId!=null){
      store.upsertDebtBalanceAnchor(
        account.linkedDebtId!,
        day(date),
        reported,
        note:'Connected bank balance correction',
      );
      updatedDebt=true;
    }
    store.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:day(date),
      accountId:account.id,
      accountKind:'liability',
      calculatedCents:calculated,
      reportedCents:reported,
      correctionCents:correction,
      note:'Connected liability booked-balance correction',
      effectiveAt:effectiveAt,
      observedAt:observedAt,
      syncBatchId:syncBatchId,
      balanceType:normalizedType,
      providerKey:account.providerKey,
    ));
    return BankBalanceReconciliationResult(
      applied:true,
      correctionCents:correction,
      reportedCents:reported,
      updatedLinkedDebt:updatedDebt,
      trustedBalanceType:true,
      balanceType:normalizedType,
    );
  }
}
),'');
  if(normalized=='interimbooked'||normalized=='interim_booked'){
    return 'interim_booked';
  }
  if(normalized=='closingbooked'||normalized=='closing_booked'){
    return 'closing_booked';
  }
  return normalized;
}

bool isTrustedBookedBalanceType(String value) {
  final normalized=normalizedBankBalanceType(value);
  return normalized=='interim_booked'||normalized=='closing_booked';
}

class BankBalanceSnapshotEntry {
  final BalanceAccountEntry entry;
  final String balanceType;

  const BankBalanceSnapshotEntry({
    required this.entry,
    required this.balanceType,
  });

  bool get isTrustedBooked=>isTrustedBookedBalanceType(balanceType);
  String get normalizedType=>normalizedBankBalanceType(balanceType);
}

class BankBalanceReconciliationResult {
  final bool applied;
  final int correctionCents;
  final int reportedCents;
  final bool updatedLinkedDebt;

  const BankBalanceReconciliationResult({
    required this.applied,
    required this.correctionCents,
    required this.reportedCents,
    this.updatedLinkedDebt=false,
  });
}

class _MatchCandidate {
  final RecurringPayment recurring;
  final DateTime scheduledDate;
  final int dateDistance;
  final int amountDistance;
  final bool nameRelated;

  const _MatchCandidate({
    required this.recurring,
    required this.scheduledDate,
    required this.dateDistance,
    required this.amountDistance,
    required this.nameRelated,
  });
}

class BankTransactionMatcher {
  static String _normalize(String value)=>value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'),' ')
      .trim();

  static bool _namesRelated(String a,String b){
    final x=_normalize(a);
    final y=_normalize(b);
    if(x.isEmpty||y.isEmpty)return false;
    if(x==y||x.contains(y)||y.contains(x))return true;
    final xt=x.split(' ').where((part)=>part.length>=3).toSet();
    final yt=y.split(' ').where((part)=>part.length>=3).toSet();
    return xt.intersection(yt).isNotEmpty;
  }

  static BankMatchDecision evaluate({
    required BankTransactionInput transaction,
    required Iterable<RecurringPayment> recurring,
    required Set<DateTime> holidays,
  }) {
    final high=<_MatchCandidate>[];
    final review=<_MatchCandidate>[];
    final txAmount=transaction.amountCents.abs();

    for(final rule in recurring){
      if(!rule.active||rule.id==null||rule.direction!=transaction.direction)continue;
      final candidates=recurringOccurrences(
        rule,
        transaction.date.subtract(const Duration(days:4)),
        transaction.date.add(const Duration(days:4)),
        holidays,
      );
      for(final event in candidates){
        final dateDistance=event.date.difference(day(transaction.date)).inDays.abs();
        final amountDelta=(event.amountCents.abs()-txAmount).abs();
        final candidate=_MatchCandidate(
          recurring:rule,
          scheduledDate:event.date,
          dateDistance:dateDistance,
          amountDistance:amountDelta,
          nameRelated:_namesRelated(transaction.name,rule.name),
        );
        if(amountDelta==0&&dateDistance<=1&&candidate.nameRelated){
          high.add(candidate);
          continue;
        }
        if(amountDelta==0&&dateDistance<=1){
          review.add(candidate);
          continue;
        }
        final percentTolerance=(rule.amountCents.abs()*5/100).round();
        final tolerance=percentTolerance>500?percentTolerance:500;
        if(dateDistance<=3&&amountDelta<=tolerance)review.add(candidate);
      }
    }

    int compare(_MatchCandidate a,_MatchCandidate b){
      if(a.nameRelated!=b.nameRelated)return a.nameRelated?-1:1;
      final byAmount=a.amountDistance.compareTo(b.amountDistance);
      if(byAmount!=0)return byAmount;
      return a.dateDistance.compareTo(b.dateDistance);
    }

    if(high.length==1){
      final candidate=high.single;
      return BankMatchDecision(
        state:'matched',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    if(high.isNotEmpty){
      high.sort(compare);
      final candidate=high.first;
      return BankMatchDecision(
        state:'review',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    if(review.isNotEmpty){
      review.sort(compare);
      final candidate=review.first;
      return BankMatchDecision(
        state:'review',
        recurringPaymentId:candidate.recurring.id,
        scheduledDate:candidate.scheduledDate,
      );
    }
    return BankMatchDecision.unmatched;
  }
}

class BankingFoundationService {
  final LocalDatabase store;

  const BankingFoundationService(this.store);

  FinanceAccount _connectedAccount(int accountId){
    for(final account in store.balanceAccounts(activeOnly:false)){
      if(account.id==accountId){
        if(!account.isConnected){
          throw StateError('Bank data can only be attached to a connected account.');
        }
        return account;
      }
    }
    throw ArgumentError('Unknown account id: '+accountId.toString());
  }

  BankTransactionIngestResult ingestTransaction(BankTransactionInput input){
    final account=_connectedAccount(input.accountId);
    final reference=input.externalReference.trim();
    if(reference.isEmpty){
      throw const FormatException('Bank transaction reference is required.');
    }

    final status=input.providerStatus.trim().toLowerCase();
    final direction=input.direction=='in'?'in':'out';
    final observedAt=(input.observedAt??DateTime.now()).toUtc();

    if(status=='pending'){
      store.upsertBankPendingTransaction(BankPendingTransaction(
        accountId:account.id!,
        externalReference:reference,
        date:day(input.date),
        name:input.name.trim().isEmpty?'Pending bank transaction':input.name.trim(),
        amountCents:signedPaymentAmount(input.amountCents.abs(),direction),
        direction:direction,
        category:input.category??(direction=='in'?'Income':'Other'),
        iconKey:input.iconKey??(direction=='in'?'salary':'repeat'),
        observedAt:observedAt,
        providerUpdatedAt:input.providerUpdatedAt,
        syncBatchId:input.syncBatchId,
        providerStatus:'pending',
      ));
      return const BankTransactionIngestResult(status:'pending');
    }

    if(status=='rejected'||status=='removed'){
      store.deleteBankPendingTransaction(account.id!,reference);
      return BankTransactionIngestResult(status:status);
    }

    if(status!='booked'){
      throw FormatException('Unsupported bank transaction status: $status');
    }

    store.deleteBankPendingTransaction(account.id!,reference);
    final existing=store.bankTransactionByExternalReference(account.id!,reference);
    if(existing!=null){
      return BankTransactionIngestResult(
        status:'booked',
        transactionId:existing.id!,
        duplicate:true,
        match:BankMatchDecision(
          state:existing.matchState,
          recurringPaymentId:existing.matchedRecurringPaymentId,
          scheduledDate:existing.matchedScheduledDate,
        ),
      );
    }

    final rangeStart=input.date.subtract(const Duration(days:10));
    final rangeEnd=input.date.add(const Duration(days:10));
    final holidays=holidaysForRange(rangeStart,rangeEnd,store.region,store.holidays());
    final match=BankTransactionMatcher.evaluate(
      transaction:input,
      recurring:store.recurringPayments(),
      holidays:holidays,
    );
    final transaction=OneOffTransaction(
      date:day(input.date),
      name:input.name.trim().isEmpty?'Bank transaction':input.name.trim(),
      amountCents:signedPaymentAmount(input.amountCents.abs(),direction),
      direction:direction,
      category:input.category??(direction=='in'?'Income':'Other'),
      iconKey:input.iconKey??(direction=='in'?'salary':'repeat'),
      sourceType:'bank',
      accountId:account.id,
      externalReference:reference,
      matchState:match.state,
      matchedRecurringPaymentId:match.recurringPaymentId,
      matchedScheduledDate:match.scheduledDate,
      providerStatus:'booked',
      observedAt:observedAt,
      providerBookedAt:input.providerBookedAt,
      syncBatchId:input.syncBatchId,
    );
    final id=store.addOneOff(transaction);
    return BankTransactionIngestResult(
      status:'booked',
      transactionId:id,
      duplicate:false,
      match:match,
    );
  }

  BankTransactionImportResult importPostedTransaction(BankTransactionInput input){
    final result=ingestTransaction(input);
    if(result.status!='booked'||result.transactionId==null){
      throw StateError('Posted transaction import requires booked bank data.');
    }
    return BankTransactionImportResult(
      transactionId:result.transactionId!,
      duplicate:result.duplicate,
      match:result.match,
    );
  }

  void confirmRecurringMatch(
    int transactionId, {
    required int recurringPaymentId,
    required DateTime scheduledDate,
  }) {
    store.setBankTransactionMatch(
      transactionId,
      matchState:'matched',
      recurringPaymentId:recurringPaymentId,
      scheduledDate:scheduledDate,
    );
  }

  void rejectRecurringMatch(int transactionId){
    store.setBankTransactionMatch(transactionId,matchState:'unmatched');
  }

  BankBalanceReconciliationResult reconcileCashSnapshot({
    required DateTime date,
    required int calculatedAvailableCashCents,
    required List<BalanceAccountEntry> completeEntries,
  }) {
    if(completeEntries.isEmpty){
      throw const FormatException('A complete account snapshot is required.');
    }
    final reported=completeEntries
        .where((entry)=>!entry.isLiability)
        .fold<int>(0,(sum,entry)=>sum+entry.amountCents);
    final correction=reported-calculatedAvailableCashCents;
    final threshold=store.bankBalanceCorrectionThresholdCents;
    final shouldApply=correction!=0&&correction.abs()>=threshold;
    if(!shouldApply){
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
      );
    }

    store.saveBalanceCheck(
      day(date),
      completeEntries,
      sourceType:'bank',
      correctionCents:correction,
    );
    store.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:day(date),
      accountKind:'cash',
      calculatedCents:calculatedAvailableCashCents,
      reportedCents:reported,
      correctionCents:correction,
      note:'Connected bank available-cash correction',
    ));
    return BankBalanceReconciliationResult(
      applied:true,
      correctionCents:correction,
      reportedCents:reported,
    );
  }

  BankBalanceReconciliationResult reconcileLiability({
    required int accountId,
    required DateTime date,
    required int calculatedOwedCents,
    required int reportedOwedCents,
  }) {
    final account=_connectedAccount(accountId);
    if(!account.isLiability){
      throw StateError('Liability reconciliation requires a liability account.');
    }
    final calculated=calculatedOwedCents.abs();
    final reported=reportedOwedCents.abs();
    final correction=reported-calculated;
    final threshold=store.bankBalanceCorrectionThresholdCents;
    final shouldApply=correction!=0&&correction.abs()>=threshold;
    if(!shouldApply){
      return BankBalanceReconciliationResult(
        applied:false,
        correctionCents:correction,
        reportedCents:reported,
      );
    }

    var updatedDebt=false;
    if(account.linkedDebtId!=null){
      store.upsertDebtBalanceAnchor(
        account.linkedDebtId!,
        day(date),
        reported,
        note:'Connected bank balance correction',
      );
      updatedDebt=true;
    }
    store.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:day(date),
      accountId:account.id,
      accountKind:'liability',
      calculatedCents:calculated,
      reportedCents:reported,
      correctionCents:correction,
      note:'Connected liability balance correction',
    ));
    return BankBalanceReconciliationResult(
      applied:true,
      correctionCents:correction,
      reportedCents:reported,
      updatedLinkedDebt:updatedDebt,
    );
  }
}
