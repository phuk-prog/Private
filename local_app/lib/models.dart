class RecurringPayment {
  final int? id;
  final String name;
  final int amountCents;
  final String direction;
  final String category;
  final String iconKey;
  final String frequency;
  final int? dueDay;
  final DateTime? startDate;
  final DateTime? endDate;
  final String workingDayRule;
  final int? customEvery;
  final String? customUnit;
  final bool active;
  final DateTime? frozenThrough;

  /// The account this money goes into or comes out of.
  final int? accountId;

  /// Single payments that go on another day: the usual date to the actual one.
  final Map<DateTime, DateTime> movedDates;

  /// Single payments with another amount, by their usual date. Zero means that
  /// payment is skipped.
  final Map<DateTime, int> changedAmounts;

  /// New prices, by the date each one starts. Never negative.
  final Map<DateTime, int> priceChanges;

  /// What it costs on a date, with the sign of the payment.
  int amountOn(DateTime date) {
    DateTime? latest;
    for (final from in priceChanges.keys) {
      if (!from.isAfter(date) && (latest == null || from.isAfter(latest))) {
        latest = from;
      }
    }
    if (latest == null) return amountCents;
    final price = priceChanges[latest]!;
    return amountCents < 0 ? -price : price;
  }

  const RecurringPayment({
    this.id,
    required this.name,
    required this.amountCents,
    String? direction,
    this.category = 'Other',
    this.iconKey = 'repeat',
    required this.frequency,
    this.dueDay,
    this.startDate,
    this.endDate,
    this.workingDayRule = 'exact',
    this.customEvery,
    this.customUnit,
    this.active = true,
    this.frozenThrough,
    this.accountId,
    this.movedDates = const {},
    this.changedAmounts = const {},
    this.priceChanges = const {},
  }) : direction = direction ?? (amountCents >= 0 ? 'in' : 'out');

  RecurringPayment copyWith({
    int? id,
    String? name,
    int? amountCents,
    String? direction,
    String? category,
    String? iconKey,
    String? frequency,
    int? dueDay,
    bool clearDueDay = false,
    DateTime? startDate,
    bool clearStartDate = false,
    DateTime? endDate,
    bool clearEndDate = false,
    String? workingDayRule,
    int? customEvery,
    bool clearCustomEvery = false,
    String? customUnit,
    bool clearCustomUnit = false,
    bool? active,
    DateTime? frozenThrough,
    bool clearFrozenThrough = false,
    int? accountId,
    Map<DateTime, DateTime>? movedDates,
    Map<DateTime, int>? changedAmounts,
    Map<DateTime, int>? priceChanges,
  }) => RecurringPayment(
    id: id ?? this.id,
    name: name ?? this.name,
    amountCents: amountCents ?? this.amountCents,
    direction: direction ?? this.direction,
    category: category ?? this.category,
    iconKey: iconKey ?? this.iconKey,
    frequency: frequency ?? this.frequency,
    dueDay: clearDueDay ? null : (dueDay ?? this.dueDay),
    startDate: clearStartDate ? null : (startDate ?? this.startDate),
    endDate: clearEndDate ? null : (endDate ?? this.endDate),
    workingDayRule: workingDayRule ?? this.workingDayRule,
    customEvery: clearCustomEvery ? null : (customEvery ?? this.customEvery),
    customUnit: clearCustomUnit ? null : (customUnit ?? this.customUnit),
    active: active ?? this.active,
    frozenThrough: clearFrozenThrough
        ? null
        : (frozenThrough ?? this.frozenThrough),
    accountId: accountId ?? this.accountId,
    movedDates: movedDates ?? this.movedDates,
    changedAmounts: changedAmounts ?? this.changedAmounts,
    priceChanges: priceChanges ?? this.priceChanges,
  );

  int get unsignedAmountCents => amountCents.abs();
}

class PaymentOccurrence {
  final int? id;
  final int? recurringPaymentId;
  final DateTime date;
  final String name;
  final int amountCents;
  final String direction;
  final String category;
  final String iconKey;
  final int? accountId;

  const PaymentOccurrence({
    this.id,
    this.recurringPaymentId,
    required this.date,
    required this.name,
    required this.amountCents,
    String? direction,
    this.category = 'Other',
    this.iconKey = 'repeat',
    this.accountId,
  }) : direction = direction ?? (amountCents >= 0 ? 'in' : 'out');
}

class BalanceAnchor {
  final int? id;
  final DateTime date;
  final int totalCents;
  final String? note;
  final String sourceType;
  final int? correctionCents;
  final int? sourceAccountId;
  final DateTime? effectiveAt;
  final int? sourceSyncBatchId;

  const BalanceAnchor({
    this.id,
    required this.date,
    required this.totalCents,
    this.note,
    this.sourceType = 'manual',
    this.correctionCents,
    this.sourceAccountId,
    this.effectiveAt,
    this.sourceSyncBatchId,
  });

  bool get isBankCorrection => sourceType == 'bank';
}

class FinanceAccount {
  final int? id;
  final String name;

  /// Whose account this is, such as Me, Partner or Joint. Empty if not set.
  final String owner;
  final String accountType;
  final String accountKind;
  final int? linkedDebtId;
  final bool active;
  final String sourceType;
  final String? providerKey;
  final String? providerAccountRef;
  final String? connectionRef;

  const FinanceAccount({
    this.id,
    required this.name,
    this.owner = '',
    required this.accountType,
    required this.accountKind,
    this.linkedDebtId,
    this.active = true,
    this.sourceType = 'manual',
    this.providerKey,
    this.providerAccountRef,
    this.connectionRef,
  });

  bool get isLiability => accountKind == 'liability';
  bool get isSavings => accountType == 'savings';
  bool get isConnected => sourceType == 'connected';

  /// The name shown when choosing or filtering by account.
  String get label => owner.isEmpty || owner.toLowerCase() == name.toLowerCase()
      ? name
      : '$owner • $name';

  FinanceAccount copyWith({
    int? id,
    String? name,
    String? owner,
    String? accountType,
    String? accountKind,
    int? linkedDebtId,
    bool clearLinkedDebt = false,
    bool? active,
    String? sourceType,
    String? providerKey,
    bool clearProviderKey = false,
    String? providerAccountRef,
    bool clearProviderAccountRef = false,
    String? connectionRef,
    bool clearConnectionRef = false,
  }) => FinanceAccount(
    id: id ?? this.id,
    name: name ?? this.name,
    owner: owner ?? this.owner,
    accountType: accountType ?? this.accountType,
    accountKind: accountKind ?? this.accountKind,
    linkedDebtId: clearLinkedDebt ? null : (linkedDebtId ?? this.linkedDebtId),
    active: active ?? this.active,
    sourceType: sourceType ?? this.sourceType,
    providerKey: clearProviderKey ? null : (providerKey ?? this.providerKey),
    providerAccountRef: clearProviderAccountRef
        ? null
        : (providerAccountRef ?? this.providerAccountRef),
    connectionRef: clearConnectionRef
        ? null
        : (connectionRef ?? this.connectionRef),
  );
}

class BalanceAccountEntry {
  final int? id;
  final int? accountId;
  final DateTime date;
  final String accountType;
  final String accountName;
  final String accountKind;
  final int amountCents;
  final String sourceType;
  final int? sourceSyncBatchId;

  const BalanceAccountEntry({
    this.id,
    this.accountId,
    required this.date,
    required this.accountType,
    required this.accountName,
    String? accountKind,
    required this.amountCents,
    this.sourceType = 'manual',
    this.sourceSyncBatchId,
  }) : accountKind =
           accountKind ?? (accountType == 'credit_card' ? 'liability' : 'cash');

  bool get isLiability => accountKind == 'liability';
}

class OneOffTransaction {
  final int? id;
  final DateTime date;
  final String name;
  final int amountCents;
  final String direction;
  final String category;
  final String iconKey;
  final String sourceType;
  final int? accountId;
  final String? externalReference;
  final String matchState;
  final int? matchedRecurringPaymentId;
  final DateTime? matchedScheduledDate;
  final String providerStatus;
  final DateTime? observedAt;
  final DateTime? providerBookedAt;
  final int? syncBatchId;

  const OneOffTransaction({
    this.id,
    required this.date,
    required this.name,
    required this.amountCents,
    String? direction,
    this.category = 'Other',
    this.iconKey = 'repeat',
    this.sourceType = 'manual',
    this.accountId,
    this.externalReference,
    this.matchState = 'not_applicable',
    this.matchedRecurringPaymentId,
    this.matchedScheduledDate,
    this.providerStatus = 'booked',
    this.observedAt,
    this.providerBookedAt,
    this.syncBatchId,
  }) : direction = direction ?? (amountCents >= 0 ? 'in' : 'out');

  bool get isBankTransaction => sourceType == 'bank';
  bool get suppressesMatchedRecurring =>
      isBankTransaction &&
      matchState == 'matched' &&
      matchedRecurringPaymentId != null &&
      matchedScheduledDate != null;

  OneOffTransaction copyWith({
    int? id,
    DateTime? date,
    String? name,
    int? amountCents,
    String? direction,
    String? category,
    String? iconKey,
    String? sourceType,
    int? accountId,
    bool clearAccountId = false,
    String? externalReference,
    bool clearExternalReference = false,
    String? matchState,
    int? matchedRecurringPaymentId,
    bool clearMatchedRecurringPaymentId = false,
    DateTime? matchedScheduledDate,
    bool clearMatchedScheduledDate = false,
    String? providerStatus,
    DateTime? observedAt,
    bool clearObservedAt = false,
    DateTime? providerBookedAt,
    bool clearProviderBookedAt = false,
    int? syncBatchId,
    bool clearSyncBatchId = false,
  }) => OneOffTransaction(
    id: id ?? this.id,
    date: date ?? this.date,
    name: name ?? this.name,
    amountCents: amountCents ?? this.amountCents,
    direction: direction ?? this.direction,
    category: category ?? this.category,
    iconKey: iconKey ?? this.iconKey,
    sourceType: sourceType ?? this.sourceType,
    accountId: clearAccountId ? null : (accountId ?? this.accountId),
    externalReference: clearExternalReference
        ? null
        : (externalReference ?? this.externalReference),
    matchState: matchState ?? this.matchState,
    matchedRecurringPaymentId: clearMatchedRecurringPaymentId
        ? null
        : (matchedRecurringPaymentId ?? this.matchedRecurringPaymentId),
    matchedScheduledDate: clearMatchedScheduledDate
        ? null
        : (matchedScheduledDate ?? this.matchedScheduledDate),
    providerStatus: providerStatus ?? this.providerStatus,
    observedAt: clearObservedAt ? null : (observedAt ?? this.observedAt),
    providerBookedAt: clearProviderBookedAt
        ? null
        : (providerBookedAt ?? this.providerBookedAt),
    syncBatchId: clearSyncBatchId ? null : (syncBatchId ?? this.syncBatchId),
  );
}

class BalanceReconciliationRecord {
  final int? id;
  final DateTime date;
  final int? accountId;
  final String accountKind;
  final int calculatedCents;
  final int reportedCents;
  final int correctionCents;
  final String sourceType;
  final bool applied;
  final String? note;
  final DateTime? createdAt;
  final DateTime? effectiveAt;
  final DateTime? observedAt;
  final int? syncBatchId;
  final String? balanceType;
  final String? providerKey;

  const BalanceReconciliationRecord({
    this.id,
    required this.date,
    this.accountId,
    required this.accountKind,
    required this.calculatedCents,
    required this.reportedCents,
    required this.correctionCents,
    this.sourceType = 'bank',
    this.applied = true,
    this.note,
    this.createdAt,
    this.effectiveAt,
    this.observedAt,
    this.syncBatchId,
    this.balanceType,
    this.providerKey,
  });
}

class BankPendingTransaction {
  final int? id;
  final int accountId;
  final String externalReference;
  final DateTime date;
  final String name;
  final int amountCents;
  final String direction;
  final String category;
  final String iconKey;
  final DateTime observedAt;
  final DateTime? providerUpdatedAt;
  final int? syncBatchId;
  final String providerStatus;

  const BankPendingTransaction({
    this.id,
    required this.accountId,
    required this.externalReference,
    required this.date,
    required this.name,
    required this.amountCents,
    required this.direction,
    this.category = 'Other',
    this.iconKey = 'repeat',
    required this.observedAt,
    this.providerUpdatedAt,
    this.syncBatchId,
    this.providerStatus = 'pending',
  });
}

class BankConnectionState {
  final String connectionRef;
  final String providerKey;
  final String status;
  final DateTime? consentExpiresAt;
  final DateTime? lastSuccessfulSyncAt;
  final DateTime? nextRetryAt;
  final int failureCount;
  final String? lastErrorCode;
  final DateTime? disconnectedAt;

  const BankConnectionState({
    required this.connectionRef,
    required this.providerKey,
    this.status = 'active',
    this.consentExpiresAt,
    this.lastSuccessfulSyncAt,
    this.nextRetryAt,
    this.failureCount = 0,
    this.lastErrorCode,
    this.disconnectedAt,
  });
}

class BankSyncBatch {
  final int? id;
  final String providerKey;
  final String connectionRef;
  final DateTime startedAt;
  final DateTime? completedAt;
  final String status;
  final int retryCount;
  final DateTime? nextRetryAt;
  final String? errorCode;

  const BankSyncBatch({
    this.id,
    required this.providerKey,
    required this.connectionRef,
    required this.startedAt,
    this.completedAt,
    this.status = 'running',
    this.retryCount = 0,
    this.nextRetryAt,
    this.errorCode,
  });
}

class DebtRepayment {
  final int? id;
  final DateTime date;
  final int amountCents;
  final String status;

  const DebtRepayment({
    this.id,
    required this.date,
    required this.amountCents,
    this.status = 'recorded',
  });

  bool get isExtra => status == 'extra';
  bool get isRecorded => status == 'recorded' || status == 'extra';
}

class DebtPaymentChange {
  final int? id;
  final DateTime effectiveDate;
  final int paymentCents;

  const DebtPaymentChange({
    this.id,
    required this.effectiveDate,
    required this.paymentCents,
  });
}

class DebtBalanceAnchor {
  final int? id;
  final DateTime date;
  final int balanceCents;
  final String? note;

  const DebtBalanceAnchor({
    this.id,
    required this.date,
    required this.balanceCents,
    this.note,
  });
}

enum DebtType {
  loan,
  creditCard,
  overdraft,
  personalOrFamily,
  financeAgreement,
  other,
}

extension DebtTypeLabel on DebtType {
  String get label => switch (this) {
    DebtType.loan => 'Loan',
    DebtType.creditCard => 'Credit card',
    DebtType.overdraft => 'Overdraft',
    DebtType.personalOrFamily => 'Personal / family borrowing',
    DebtType.financeAgreement => 'Finance agreement',
    DebtType.other => 'Other debt',
  };
}

class Debt {
  final int? id;
  final String name;
  final DebtType type;
  final int originalBalanceCents;
  final int defaultPaymentCents;
  final String paymentFrequency;
  final DateTime paymentStartDate;
  final int? customEvery;
  final String? customUnit;
  final bool active;
  final List<DebtRepayment> repayments;
  final List<DebtPaymentChange> paymentChanges;
  final List<DebtBalanceAnchor> balanceAnchors;

  /// The account the payments come out of.
  final int? paymentAccountId;

  /// Single payments that go on another day: the usual date to the actual one.
  final Map<DateTime, DateTime> movedDates;

  /// Yearly interest in hundredths of a percent, so 1990 is 19.9%.
  final int aprBasisPoints;

  /// Interest is estimated from this day, or from the last figure the user
  /// entered if that is later.
  final DateTime? interestFrom;

  const Debt({
    this.id,
    required this.name,
    this.type = DebtType.other,
    required this.originalBalanceCents,
    required this.defaultPaymentCents,
    this.paymentFrequency = 'monthly',
    required this.paymentStartDate,
    this.customEvery,
    this.customUnit,
    this.active = true,
    this.repayments = const [],
    this.paymentChanges = const [],
    this.balanceAnchors = const [],
    this.paymentAccountId,
    this.movedDates = const {},
    this.aprBasisPoints = 0,
    this.interestFrom,
  });

  Debt withMovedDates(Map<DateTime, DateTime> dates) =>
      copyWith(movedDates: dates);

  Debt copyWith({
    List<DebtRepayment>? repayments,
    List<DebtPaymentChange>? paymentChanges,
    Map<DateTime, DateTime>? movedDates,
  }) => Debt(
    id: id,
    name: name,
    type: type,
    originalBalanceCents: originalBalanceCents,
    defaultPaymentCents: defaultPaymentCents,
    paymentFrequency: paymentFrequency,
    paymentStartDate: paymentStartDate,
    customEvery: customEvery,
    customUnit: customUnit,
    active: active,
    repayments: repayments ?? this.repayments,
    paymentChanges: paymentChanges ?? this.paymentChanges,
    balanceAnchors: balanceAnchors,
    paymentAccountId: paymentAccountId,
    movedDates: movedDates ?? this.movedDates,
    aprBasisPoints: aprBasisPoints,
    interestFrom: interestFrom,
  );
}

class DebtPaymentProjection {
  final DateTime date;

  /// The usual date, when this one payment was moved.
  final DateTime? scheduledDate;
  final int amountCents;
  final bool overridden;

  const DebtPaymentProjection({
    required this.date,
    required this.amountCents,
    this.overridden = false,
    this.scheduledDate,
  });
}

class DebtPayoffProjection {
  final int outstandingCents;
  final List<DebtPaymentProjection> futurePayments;

  /// Null when there is nothing planned, or the payments never clear the debt
  /// because the interest is more than they pay.
  final DateTime? payoffDate;

  /// Interest still to pay. Null when the debt is never cleared.
  final int? interestCents;

  const DebtPayoffProjection({
    required this.outstandingCents,
    required this.futurePayments,
    required this.payoffDate,
    this.interestCents = 0,
  });
}

class MoneyEvent {
  final DateTime date;
  final String name;
  final int amountCents;
  final String kind;
  final int? sourceId;
  final String category;
  final String iconKey;
  final String sourceType;
  final int? syncBatchId;
  final DateTime? providerBookedAt;

  /// The usual date, when this one payment was moved.
  final DateTime? scheduledDate;

  const MoneyEvent(
    this.date,
    this.name,
    this.amountCents,
    this.kind, {
    this.sourceId,
    this.category = 'Other',
    this.iconKey = 'repeat',
    this.sourceType = 'manual',
    this.syncBatchId,
    this.providerBookedAt,
    this.scheduledDate,
  });
}

class DayProjection {
  final DateTime date;
  final int? closingBalanceCents;
  final List<MoneyEvent> events;
  final bool lowBalance;

  const DayProjection({
    required this.date,
    required this.closingBalanceCents,
    required this.events,
    required this.lowBalance,
  });
}

class MonthProjection {
  final DateTime month;
  final int? openingBalanceCents;
  final int? closingBalanceCents;
  final int? lowestBalanceCents;
  final DateTime? lowestBalanceDate;
  final int thresholdCents;
  final List<DayProjection> days;

  const MonthProjection({
    required this.month,
    required this.openingBalanceCents,
    required this.closingBalanceCents,
    required this.lowestBalanceCents,
    required this.lowestBalanceDate,
    required this.thresholdCents,
    required this.days,
  });
}

class ForecastProjection {
  final DateTime start;
  final DateTime end;
  final int? openingBalanceCents;
  final int? closingBalanceCents;
  final int? lowestBalanceCents;
  final DateTime? lowestBalanceDate;
  final DateTime? firstLowBalanceDate;
  final int thresholdCents;
  final int moneyInCents;
  final int moneyOutCents;
  final int netMovementCents;
  final List<DayProjection> days;
  final List<MoneyEvent> upcoming;

  const ForecastProjection({
    required this.start,
    required this.end,
    required this.openingBalanceCents,
    required this.closingBalanceCents,
    required this.lowestBalanceCents,
    required this.lowestBalanceDate,
    required this.firstLowBalanceDate,
    required this.thresholdCents,
    required this.moneyInCents,
    required this.moneyOutCents,
    required this.netMovementCents,
    required this.days,
    required this.upcoming,
  });
}
