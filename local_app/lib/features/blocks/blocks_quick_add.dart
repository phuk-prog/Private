part of '../../main.dart';

/// Entries already saved that look the same as the one being added.
List<DuplicatePair> _storeDuplicates(LocalDatabase store) => findDuplicates(
  recurring: store.recurringPayments(),
  debts: store.debts(),
  oneOffs: store.oneOffs(),
  today: DateTime.now(),
  dismissed: store.keptDuplicates(),
);

String _duplicateKind(DuplicateEntry entry) => switch (entry.kind) {
  'recurring' => 'Recurring',
  'debt' => 'Debts',
  _ => 'One-off, ${_shortDay(entry.date!)}',
};

/// Asks before saving something that may already be there. True means save.
Future<bool> _confirmNotDuplicate(
  BuildContext context,
  LocalDatabase store, {
  RecurringPayment? recurring,
  Debt? debt,
  OneOffTransaction? oneOff,
}) async {
  final kind = recurring != null
      ? 'recurring'
      : debt != null
      ? 'debt'
      : 'one_off';
  final matches = [
    for (final pair in findDuplicates(
      recurring: [...store.recurringPayments(), ?recurring],
      debts: [...store.debts(), ?debt],
      oneOffs: [...store.oneOffs(), ?oneOff],
      today: DateTime.now(),
    ))
      if (pair.involves(kind, unsavedEntryId)) pair.other(kind, unsavedEntryId),
  ];
  if (matches.isEmpty) return true;
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('You may already have this'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in matches)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${m.name}, ${_shortMoney(m.amountCents, signed: true)}\n'
                      '${_duplicateKind(m)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                const Text(
                  'If it is the same payment, adding it again counts the money '
                  'twice.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Add anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Go back'),
            ),
          ],
        ),
      ) ??
      false;
}

/// The single place to add any money in or out.
Future<bool> _showQuickAdd(
  BuildContext context,
  LocalDatabase store, {
  required DateTime date,
  int? accountId,
  String repeat = 'none',
  String direction = 'out',
}) async =>
    await Navigator.of(context).push<bool>(
      moneyPageRoute<bool>(
        settings: const RouteSettings(name: 'quick-add'),
        builder: (_) => _QuickAddPage(
          store: store,
          date: day(date),
          accountId: accountId,
          repeat: repeat,
          direction: direction,
        ),
      ),
    ) ??
    false;

class _QuickAddPage extends StatefulWidget {
  final LocalDatabase store;
  final DateTime date;
  final int? accountId;
  final String repeat;
  final String direction;
  const _QuickAddPage({
    required this.store,
    required this.date,
    required this.accountId,
    required this.repeat,
    required this.direction,
  });

  @override
  State<_QuickAddPage> createState() => _QuickAddPageState();
}

class _QuickAddPageState extends State<_QuickAddPage> {
  final name = TextEditingController();
  final amount = TextEditingController();
  final nameFocus = FocusNode();
  final amountFocus = FocusNode();
  late String direction = widget.direction;
  late DateTime date = widget.date;
  late String repeat = widget.repeat;
  late int? accountId = widget.accountId;
  DateTime? endDate;

  /// Null until the user picks one; the name decides until then.
  String? chosenCategory;
  String? chosenRule;
  String? nameError, amountError;
  bool saving = false;
  bool automatic = true;

  bool get moneyIn => direction == 'in';
  (String, String) get _guess => guessCategory(name.text, moneyIn: moneyIn);
  String get category => chosenCategory ?? _guess.$1;
  String get iconKey => chosenCategory == null || chosenCategory == _guess.$1
      ? _guess.$2
      : iconForCategory(chosenCategory!);
  String get workingDayRule =>
      chosenRule ?? (moneyIn ? 'previous_working_day' : 'next_working_day');

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    nameFocus.dispose();
    amountFocus.dispose();
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime initial, {DateTime? first}) =>
      showDatePicker(
        context: context,
        firstDate: first ?? DateTime(2000),
        lastDate: DateTime(2100),
        initialDate: initial,
      );

  Future<void> _save() async {
    if (saving) return;
    final parsed = parseFinancialAmount(amount.text);
    setState(() {
      nameError = name.text.trim().isEmpty ? 'Enter a name.' : null;
      amountError = parsed.isValid
          ? null
          : financialInputErrorText(parsed.error, fieldName: 'Amount');
    });
    if (nameError != null) return nameFocus.requestFocus();
    if (amountError != null) return amountFocus.requestFocus();

    final cents = moneyIn ? parsed.minorUnits! : -parsed.minorUnits!;
    final rule = repeat == 'none'
        ? null
        : RecurringPayment(
            id: unsavedEntryId,
            name: name.text.trim(),
            amountCents: cents,
            direction: direction,
            category: category,
            iconKey: iconKey,
            frequency: repeat,
            dueDay: repeat == 'monthly' ? date.day : null,
            startDate: date,
            endDate: endDate,
            workingDayRule: workingDayRule,
            accountId: accountId,
          );
    final single = rule != null
        ? null
        : OneOffTransaction(
            id: unsavedEntryId,
            date: date,
            name: name.text.trim(),
            amountCents: cents,
            direction: direction,
            category: category,
            iconKey: iconKey,
            accountId: accountId,
          );
    saving = true;
    final ok = await _confirmNotDuplicate(
      context,
      widget.store,
      recurring: rule,
      oneOff: single,
    );
    // Stays set once saved, so a second tap while closing adds nothing.
    if (!ok) saving = false;
    if (!ok || !mounted) return;
    final id = rule != null
        ? widget.store.addRecurring(rule)
        : widget.store.addOneOff(single!);
    if (!automatic) {
      widget.store.setManualPayment(
        rule != null ? 'recurring' : 'one_off',
        id,
        true,
        DateTime.now(),
      );
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    const gap = SizedBox(height: 14);
    return Scaffold(
      backgroundColor: palette.ground,
      appBar: AppBar(
        backgroundColor: palette.ground,
        title: Text(moneyIn ? 'Add money in' : 'Add money out'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in const [
                  ('out', 'Money out'),
                  ('in', 'Money in'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: direction == value,
                    onSelected: (_) => setState(() => direction = value),
                  ),
              ],
            ),
            gap,
            TextField(
              controller: name,
              focusNode: nameFocus,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: moneyIn ? 'Who is it from?' : 'What is it for?',
                errorText: nameError,
              ),
              onChanged: (_) => setState(() => nameError = null),
            ),
            gap,
            TextField(
              controller: amount,
              focusNode: amountFocus,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount $_currencySymbol',
                errorText: amountError,
              ),
              onChanged: (_) {
                if (amountError != null) setState(() => amountError = null);
              },
            ),
            gap,
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await _pick(date);
                if (picked != null) setState(() => date = picked);
              },
              icon: const Icon(Icons.calendar_today_rounded),
              label: Text(
                '${repeat == 'none' ? 'On' : 'First on'} '
                '${_shortWeekdays[date.weekday - 1]} ${_shortDayWithYear(date)}',
              ),
            ),
            gap,
            Text(
              'Does it repeat?',
              style: _blocksDisplay(18, palette.ink, weight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in const [
                  ('none', 'No'),
                  ('weekly', 'Weekly'),
                  ('every_2_weeks', 'Every 2 weeks'),
                  ('every_4_weeks', 'Every 4 weeks'),
                  ('monthly', 'Monthly'),
                  ('quarterly', 'Quarterly'),
                  ('yearly', 'Yearly'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: repeat == value,
                    onSelected: (_) => setState(() => repeat = value),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Automatic'),
              subtitle: Text(
                automatic
                    ? 'Ticked off for you on the day'
                    : 'Waits for you to tick it off',
              ),
              value: automatic,
              onChanged: (v) => setState(() => automatic = v),
            ),
            _AccountField(
              store: widget.store,
              label: _accountFieldLabel(direction),
              value: accountId,
              onChanged: (v) => setState(() => accountId = v),
            ),
            if (!moneyIn && repeat != 'none' && category == 'Debt')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Paying off a loan or card? Add it in Debts instead to see '
                  'when it will be cleared. Do not add it in both.',
                  style: TextStyle(fontSize: 14, color: palette.ink),
                ),
              ),
            ExpansionTile(
              key: const Key('quick-add-more'),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text('More options'),
              subtitle: Text('Category: $category'),
              childrenPadding: const EdgeInsets.only(top: 6, bottom: 8),
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('quick-category-$category'),
                  value: category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final c in _paymentCategories)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => chosenCategory = v),
                ),
                if (repeat != 'none') ...[
                  gap,
                  DropdownButtonFormField<String>(
                    key: ValueKey('quick-rule-$workingDayRule'),
                    value: workingDayRule,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'If it falls on a weekend or bank holiday',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'next_working_day',
                        child: Text('Next working day'),
                      ),
                      DropdownMenuItem(
                        value: 'previous_working_day',
                        child: Text('Working day before'),
                      ),
                      DropdownMenuItem(
                        value: 'exact',
                        child: Text('Keep the same date'),
                      ),
                    ],
                    onChanged: (v) => setState(() => chosenRule = v),
                  ),
                  gap,
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await _pick(
                          endDate == null || endDate!.isBefore(date)
                              ? date
                              : endDate!,
                          first: date,
                        );
                        if (picked != null) setState(() => endDate = picked);
                      },
                      child: Text(
                        endDate == null
                            ? 'Add an end date'
                            : 'Ends ${_shortDayWithYear(endDate!)}',
                      ),
                    ),
                  ),
                ],
              ],
            ),
            gap,
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}

/// Reviews entries that look like the same money entered twice.
class _DuplicatesPage extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _DuplicatesPage({required this.store, required this.onChanged});

  @override
  State<_DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<_DuplicatesPage> {
  Future<void> _remove(DuplicateEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${entry.name}?'),
        content: Text(
          'This removes the ${_shortMoney(entry.amountCents.abs())} entry in '
          '${_duplicateKind(entry)}. The other one stays.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (entry.kind == 'one_off') {
      widget.store.deleteOneOff(entry.id);
    } else {
      for (final rule in widget.store.recurringPayments()) {
        if (rule.id != entry.id) continue;
        final through = addCalendarDays(day(DateTime.now()), -1);
        widget.store.deleteDuplicateRecurring(
          rule,
          buildRegionHistoryFreeze(
                recurring: [rule],
                oldRegion: widget.store.region,
                customHolidays: widget.store.holidays(),
                through: through,
              )[rule.id] ??
              const [],
          through,
        );
        break;
      }
    }
    widget.onChanged();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final pairs = _storeDuplicates(widget.store);
    return Scaffold(
      backgroundColor: palette.ground,
      appBar: AppBar(
        backgroundColor: palette.ground,
        title: const Text('Find duplicates'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (pairs.isEmpty)
              _BlocksCard(
                child: Text(
                  'No duplicates found. Recurring payments, debts and one-offs '
                  'have all been checked.',
                  style: TextStyle(fontSize: 16, color: palette.ink),
                ),
              )
            else
              Text(
                'These look like the same money entered twice. If they are, '
                'remove one.',
                style: TextStyle(fontSize: 15, color: palette.ink),
              ),
            for (final pair in pairs) ...[
              const SizedBox(height: 12),
              _BlocksCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in [pair.first, pair.second]) ...[
                      Text(
                        '${entry.name}, '
                        '${_shortMoney(entry.amountCents, signed: true)}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        _duplicateKind(entry),
                        style: TextStyle(fontSize: 14, color: palette.soft),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: entry.kind == 'debt'
                            // Deleting a debt would lose its payment history,
                            // so that is only offered on the Debts screen.
                            ? Padding(
                                padding: const EdgeInsets.only(
                                  top: 4,
                                  bottom: 12,
                                ),
                                child: Text(
                                  'To remove this one, open Debts.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: palette.soft,
                                  ),
                                ),
                              )
                            : TextButton(
                                onPressed: () => _remove(entry),
                                child: const Text('Remove this one'),
                              ),
                      ),
                    ],
                    OutlinedButton(
                      onPressed: () {
                        widget.store.keepDuplicate(pair.key);
                        widget.onChanged();
                        setState(() {});
                      },
                      child: const Text('They are different, keep both'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
