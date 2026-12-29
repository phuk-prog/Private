part of '../../main.dart';

/// Days since the last balance check, or zero when there has not been one.
int _balanceAge(LocalDatabase store) {
  final today = day(DateTime.now());
  DateTime? last;
  for (final a in store.anchors()) {
    if (!a.date.isAfter(today) && (last == null || a.date.isAfter(last))) {
      last = a.date;
    }
  }
  return last == null ? 0 : calendarDaysBetween(last, today);
}

typedef _Difference = ({FinanceAccount account, int cents});

String _differenceText(int cents) =>
    '${_shortMoney(cents.abs())} ${cents < 0 ? 'less' : 'more'} than expected';

/// After a balance check, offers to record money that was not accounted for.
class _DifferencesPage extends StatefulWidget {
  final _Hub hub;
  final List<_Difference> differences;
  const _DifferencesPage({required this.hub, required this.differences});

  @override
  State<_DifferencesPage> createState() => _DifferencesPageState();
}

class _DifferencesPageState extends State<_DifferencesPage> {
  final Set<int> _recorded = {};

  Future<void> _record(_Difference d) async {
    final saved = await _openPage<Object>(
      context,
      'one-off/add',
      _OneOffForm(
        hub: widget.hub,
        date: day(DateTime.now()),
        accountId: d.account.id,
        direction: d.cents < 0 ? 'out' : 'in',
        cents: d.cents.abs(),
      ),
    );
    if (saved != null && mounted) {
      setState(() => _recorded.add(d.account.id!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.differences;
    final total = all.fold<int>(0, (sum, d) => sum + d.cents);
    return _Page(
      title: 'What changed?',
      bottom: _BigButton('Done', () => Navigator.of(context).pop()),
      children: [
        const _Note(
          'Your new balances are saved. If you know what made the difference, '
          'record it here so your spending and budgets are right.',
        ),
        _RowsCard([
          for (final d in all)
            _recorded.contains(d.account.id)
                ? _LinkRow(d.account.label, detail: 'Recorded')
                : _LinkRow(
                    d.account.label,
                    detail: '${_differenceText(d.cents)}. Tap to record it.',
                    onTap: () => _record(d),
                  ),
        ]),
        if (all.length > 1 && total == 0)
          const _Note(
            'These cancel out, so it looks like money moved between your '
            'accounts. There is nothing to record.',
          ),
        const _Note('Recording it does not change the balances you entered.'),
      ],
    );
  }
}
