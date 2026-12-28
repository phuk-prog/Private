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

/// Reviews entries that look like the same money entered twice.
class _DuplicatesPage extends StatefulWidget {
  final _Hub hub;
  const _DuplicatesPage({required this.hub});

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
      widget.hub.store.deleteOneOff(entry.id);
    } else {
      for (final rule in widget.hub.store.recurringPayments()) {
        if (rule.id != entry.id) continue;
        final through = addCalendarDays(day(DateTime.now()), -1);
        widget.hub.store.deleteDuplicateRecurring(
          rule,
          buildRegionHistoryFreeze(
                recurring: [rule],
                oldRegion: widget.hub.store.region,
                customHolidays: widget.hub.store.holidays(),
                through: through,
              )[rule.id] ??
              const [],
          through,
        );
        break;
      }
    }
    widget.hub.changed();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final pairs = _storeDuplicates(widget.hub.store);
    return _Page(
      title: 'Find duplicates',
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
                            padding: const EdgeInsets.only(top: 4, bottom: 12),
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
                    widget.hub.store.keepDuplicate(pair.key);
                    widget.hub.changed();
                    setState(() {});
                  },
                  child: const Text('They are different, keep both'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
