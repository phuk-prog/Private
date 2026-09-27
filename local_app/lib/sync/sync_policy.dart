class SyncRelationPolicy {
  final String localField;
  final String wireField;
  final String targetEntityType;

  const SyncRelationPolicy({
    required this.localField,
    required this.wireField,
    required this.targetEntityType,
  });
}

class SyncEntityPolicy {
  final String entityType;
  final String table;
  final String keyColumn;
  final Set<String> scalarFields;
  final List<SyncRelationPolicy> relations;

  const SyncEntityPolicy({
    required this.entityType,
    required this.table,
    required this.keyColumn,
    required this.scalarFields,
    this.relations=const <SyncRelationPolicy>[],
  });
}

const Map<String,SyncEntityPolicy> moneyCalendarSyncEntityPolicies=
    <String,SyncEntityPolicy>{
  'recurring_payment':SyncEntityPolicy(
    entityType:'recurring_payment',
    table:'recurring_payments',
    keyColumn:'id',
    scalarFields:<String>{
      'name','amount_cents','direction','category','icon_key','frequency',
      'due_day','start_date','end_date','working_day_rule','custom_every',
      'custom_unit','active','frozen_through',
    },
  ),
  'payment_occurrence':SyncEntityPolicy(
    entityType:'payment_occurrence',
    table:'payment_occurrences',
    keyColumn:'id',
    scalarFields:<String>{
      'occurrence_date','name','amount_cents','direction','category','icon_key',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'recurring_payment_id',
        wireField:'recurring_uid',
        targetEntityType:'recurring_payment',
      ),
    ],
  ),
  'one_off':SyncEntityPolicy(
    entityType:'one_off',
    table:'one_off_transactions',
    keyColumn:'id',
    scalarFields:<String>{
      'transaction_date','name','amount_cents','direction','category','icon_key',
      'source_type','external_reference','match_state','matched_scheduled_date',
      'provider_status','observed_at','provider_booked_at',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'account_id',
        wireField:'account_uid',
        targetEntityType:'balance_account',
      ),
      SyncRelationPolicy(
        localField:'matched_recurring_payment_id',
        wireField:'matched_recurring_uid',
        targetEntityType:'recurring_payment',
      ),
    ],
  ),
  'balance_anchor':SyncEntityPolicy(
    entityType:'balance_anchor',
    table:'balance_anchors',
    keyColumn:'id',
    scalarFields:<String>{
      'anchor_date','total_cents','note','source_type','correction_cents',
      'effective_at',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'source_account_id',
        wireField:'source_account_uid',
        targetEntityType:'balance_account',
      ),
    ],
  ),
  'balance_account':SyncEntityPolicy(
    entityType:'balance_account',
    table:'balance_accounts',
    keyColumn:'id',
    scalarFields:<String>{
      'name','account_type','account_kind','active','source_type',
      'provider_key','provider_account_ref',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'linked_debt_id',
        wireField:'linked_debt_uid',
        targetEntityType:'debt',
      ),
    ],
  ),
  'balance_entry':SyncEntityPolicy(
    entityType:'balance_entry',
    table:'balance_account_entries',
    keyColumn:'id',
    scalarFields:<String>{
      'anchor_date','account_type','account_name','account_kind',
      'amount_cents','source_type',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'account_id',
        wireField:'account_uid',
        targetEntityType:'balance_account',
      ),
    ],
  ),
  'balance_reconciliation':SyncEntityPolicy(
    entityType:'balance_reconciliation',
    table:'balance_reconciliations',
    keyColumn:'id',
    scalarFields:<String>{
      'reconciliation_date','account_kind','calculated_cents',
      'reported_cents','correction_cents','source_type','applied','note',
      'effective_at','observed_at','balance_type','provider_key',
    },
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'account_id',
        wireField:'account_uid',
        targetEntityType:'balance_account',
      ),
    ],
  ),
  'debt':SyncEntityPolicy(
    entityType:'debt',
    table:'debts',
    keyColumn:'id',
    scalarFields:<String>{
      'name','original_balance_cents','default_payment_cents',
      'payment_frequency','payment_start_date','custom_every','custom_unit',
      'active',
    },
  ),
  'debt_repayment':SyncEntityPolicy(
    entityType:'debt_repayment',
    table:'debt_repayments',
    keyColumn:'id',
    scalarFields:<String>{'payment_date','amount_cents','status'},
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'debt_id',
        wireField:'debt_uid',
        targetEntityType:'debt',
      ),
    ],
  ),
  'debt_payment_change':SyncEntityPolicy(
    entityType:'debt_payment_change',
    table:'debt_payment_changes',
    keyColumn:'id',
    scalarFields:<String>{'effective_date','payment_cents'},
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'debt_id',
        wireField:'debt_uid',
        targetEntityType:'debt',
      ),
    ],
  ),
  'debt_balance_anchor':SyncEntityPolicy(
    entityType:'debt_balance_anchor',
    table:'debt_balance_anchors',
    keyColumn:'id',
    scalarFields:<String>{'anchor_date','balance_cents','note'},
    relations:<SyncRelationPolicy>[
      SyncRelationPolicy(
        localField:'debt_id',
        wireField:'debt_uid',
        targetEntityType:'debt',
      ),
    ],
  ),
  'bank_holiday':SyncEntityPolicy(
    entityType:'bank_holiday',
    table:'bank_holidays',
    keyColumn:'holiday_date',
    scalarFields:<String>{'holiday_date','name'},
  ),
};
