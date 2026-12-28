part of '../../main.dart';

class _HelpPage extends StatefulWidget {
  final LocalDatabase store;
  const _HelpPage({required this.store});

  @override
  State<_HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<_HelpPage> {
  late final Future<String> _health = widget.store
      .verifyIntegrityInBackground();

  static const _topics = {
    'Calendar':
        'Each square shows what you will have left at the end of that day. '
        'Coloured bars mean money is going in or out. Tap a day to see what. '
        '“Ahead” shows where your balance is going.',
    'Recurring':
        'Wages, rent and bills that repeat. You can choose what happens when '
        'one lands on a weekend or bank holiday. “Every 4 weeks” means exactly '
        '28 days.',
    'Accounts':
        'Tap “Update balances” and enter what your bank shows. Your calendar '
        'starts from those figures.',
    'Debts':
        'Planned payments appear on your calendar. What you owe only goes down '
        'when you record a payment.',
    'Backups':
        'Backups on this phone are for undoing a mistake. Save a copy to keep '
        'if you might change or lose your phone.',
  };

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final store = widget.store;
    final started = store.lastSuccessfulStartup;
    return _Page(
      title: 'Help',
      children: [
        _RowsCard([
          _LinkRow(
            'Replay the tutorial',
            detail: 'Uses made-up data. Nothing is saved.',
            onTap: () =>
                _openPage<bool>(context, 'help/tutorial', const TutorialFlow()),
          ),
        ]),
        for (final topic in _topics.entries)
          _Fold(
            title: topic.key,
            detail: 'How it works',
            children: [
              _BlocksCard(
                child: Text(
                  topic.value,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.45,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
          ),
        FutureBuilder<String>(
          future: _health,
          builder: (context, snapshot) {
            final result = snapshot.data;
            return _RowsCard([
              _LinkRow(
                'App health',
                detail: snapshot.hasError
                    ? 'The check could not run'
                    : result == null
                    ? 'Checking…'
                    : result == 'ok'
                    ? 'All good'
                    : 'Needs attention: $result',
                warning: snapshot.hasError || (result != null && result != 'ok')
                    ? Icons.warning_amber_rounded
                    : null,
              ),
              _LinkRow(
                'Save a report',
                detail: 'Technical details only. No money, names or PINs.',
                onTap: () async {
                  final saved = await BackupService.exportDiagnosticReport(
                    store,
                  );
                  if (context.mounted && saved != null) {
                    _say(context, 'Report saved');
                  }
                },
              ),
              _LinkRow(
                'BudgetMate $appDisplayVersion',
                detail:
                    'Your data stays on this phone. It uses '
                    '${(store.databaseSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                    '${started == null ? '.' : ', last opened ${_onDay(started)}.'}',
              ),
            ]);
          },
        ),
      ],
    );
  }
}
