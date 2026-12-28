part of '../../main.dart';

const _activityStatuses = {
  'recorded': 'Already happened',
  'planned': 'Still to come',
  'all': 'Both',
};
const _activityTypes = {
  'all': 'Everything',
  'money_in': 'Money in',
  'money_out': 'Money out',
  'recurring': 'Recurring',
  'one_off': 'One-offs',
  'debt': 'Debt payments',
  'balance': 'Balance checks',
};

/// Searches everything that went in or out, one month at a time.
class _ActivityPage extends StatefulWidget {
  final _Hub hub;
  const _ActivityPage({required this.hub});

  @override
  State<_ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<_ActivityPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  final _search = TextEditingController();
  String _status = 'recorded', _type = 'all', _category = 'All';

  LocalDatabase get store => widget.hub.store;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<MoneyEvent> _events({required bool planned}) {
    final end = DateTime(_month.year, _month.month + 1, 0);
    return activityEvents(
      start: _month,
      end: end,
      asOf: DateTime.now(),
      anchors: store.anchors(),
      recurring: store.recurringPayments(),
      oneOffs: store.oneOffs(),
      debts: store.debts(),
      paymentOccurrences: store.paymentOccurrences(),
      holidays: _holidays(store, _month, end),
      includePlannedFuture: planned,
    );
  }

  bool _matches(MoneyEvent e) {
    final planned = activityEventIsPlanned(e, DateTime.now());
    if (_status == 'recorded' && planned) return false;
    if (_status == 'planned' && !planned) return false;
    if (_category != 'All' && e.category != _category) return false;
    final isBalance = e.kind == 'balance_anchor';
    final typeOk = switch (_type) {
      'money_in' => !isBalance && e.amountCents > 0,
      'money_out' => !isBalance && e.amountCents < 0,
      'recurring' => e.kind == 'recurring' || e.kind == 'actual_recurring',
      'one_off' => e.kind == 'one_off',
      'debt' => e.kind.startsWith('debt_'),
      'balance' => isBalance,
      _ => true,
    };
    if (!typeOk) return false;
    final wanted = _search.text.trim().toLowerCase();
    return '${e.name} ${e.category} ${_dateText(e.date)} ${_dayName(e.date)}'
        .toLowerCase()
        .contains(wanted);
  }

  int get _filters =>
      (_status == 'recorded' ? 0 : 1) +
      (_type == 'all' ? 0 : 1) +
      (_category == 'All' ? 0 : 1);

  Future<void> _filter(List<String> categories) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheet) {
        Widget row(
          String label,
          Map<String, String> options,
          String value,
          ValueChanged<String> apply,
        ) => _ChoiceRow(label, options[value] ?? value, () async {
          final picked = await _choose<String>(
            context,
            title: label,
            options: options,
            selected: value,
          );
          if (picked == null || !mounted) return;
          setState(() => apply(picked.value));
          setSheet(() {});
        });
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Filter',
                  style: _blocksDisplay(22, _BlocksPalette.of(context).ink),
                ),
                row('When', _activityStatuses, _status, (v) => _status = v),
                row('What', _activityTypes, _type, (v) => _type = v),
                row(
                  'Category',
                  _namesOf(['All', ...categories]),
                  _category,
                  (v) => _category = v,
                ),
                const SizedBox(height: 12),
                _BigButton('Show results', () => Navigator.pop(sheetContext)),
                if (_filters > 0)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _status = 'recorded';
                        _type = 'all';
                        _category = 'All';
                      });
                      Navigator.pop(sheetContext);
                    },
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.hub,
    builder: (context, _) {
      final palette = _BlocksPalette.of(context);
      final now = DateTime.now();
      final recorded = _events(planned: false);
      final all = _status == 'recorded' ? recorded : _events(planned: true);
      final rows = all.where(_matches).toList()
        ..sort((a, b) {
          final byDate = b.date.compareTo(a.date);
          return byDate != 0 ? byDate : a.name.compareTo(b.name);
        });
      final categories = {for (final e in all) e.category}.toList()..sort();
      final month = _monthOnly(_month);
      return _Page(
        title: 'Activity',
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('activity-search'),
                  controller: _search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Search',
                    fillColor: palette.card,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(25),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.card,
                  foregroundColor: palette.ink,
                ),
                onPressed: () => _filter(categories),
                icon: const Icon(Icons.filter_list_rounded),
                label: Text(
                  _filters == 0 ? 'Filter' : 'Filter ($_filters)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1, 1),
                ),
                icon: Icon(Icons.chevron_left_rounded, color: palette.ink),
              ),
              Expanded(
                child: Text(
                  _monthName(_month),
                  textAlign: TextAlign.center,
                  style: _blocksDisplay(20, palette.ink),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month + 1, 1),
                ),
                icon: Icon(Icons.chevron_right_rounded, color: palette.ink),
              ),
            ],
          ),
          _BlocksPair([
            _BlocksFact(
              label: 'In, $month',
              value: _shortMoney(activityRecordedMoneyInCents(recorded, now)),
            ),
            _BlocksFact(
              label: 'Out, $month',
              value: _shortMoney(activityRecordedMoneyOutCents(recorded, now)),
            ),
          ]),
          const _Note(
            'These totals count one-offs and debt payments you recorded, not '
            'recurring payments.',
          ),
          if (rows.isEmpty)
            const _BlocksCard(child: _Note('Nothing to show here.'))
          else
            _RowsCard([
              for (final e in rows)
                _BlocksPaymentRow(
                  leading: e.kind == 'balance_anchor'
                      ? Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: palette.hero,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.tune_rounded,
                            color: Colors.white,
                          ),
                        )
                      : _CategoryChip(
                          category: e.category,
                          icon: _eventIcon(e),
                        ),
                  title: e.kind == 'balance_anchor'
                      ? 'Balance checked'
                      : e.name,
                  detail: _dayName(e.date),
                  amount: e.kind == 'balance_anchor'
                      ? _shortMoney(_anchorOn(store, e.date)?.totalCents)
                      : _shortMoney(e.amountCents, signed: true),
                  positive: e.kind != 'balance_anchor' && e.amountCents > 0,
                  onTap: () => _openEvent(context, widget.hub, e),
                ),
            ]),
        ],
      );
    },
  );
}
