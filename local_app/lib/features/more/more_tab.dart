part of '../../main.dart';

class _MoreTab extends StatelessWidget {
  final _Hub hub;
  final VoidCallback onImport;
  final VoidCallback onAppSettingsChanged;
  const _MoreTab({
    required this.hub,
    required this.onImport,
    required this.onAppSettingsChanged,
  });

  @override
  Widget build(BuildContext context) => _TabPage(
    title: 'More',
    children: [
      _RowsCard([
        _LinkRow(
          'Debts',
          detail: 'What you owe and when it will be paid off',
          onTap: () => _openPage<void>(context, 'debts', _DebtsPage(hub: hub)),
        ),
        _LinkRow(
          'Activity',
          detail: 'Search everything in and out',
          onTap: () =>
              _openPage<void>(context, 'activity', _ActivityPage(hub: hub)),
        ),
        _LinkRow(
          'Budgets',
          detail: 'Monthly limits for food and other spending',
          onTap: () =>
              _openPage<void>(context, 'budgets', _BudgetsPage(hub: hub)),
        ),
        _LinkRow(
          'Reminders and calendar',
          detail: 'Notifications, and bills in your calendar',
          onTap: () =>
              _openPage<void>(context, 'reminders', _RemindersPage(hub: hub)),
        ),
        _LinkRow(
          'Widgets',
          detail: 'See your money on your phone’s home screen',
          onTap: () =>
              _openPage<void>(context, 'widgets', _WidgetsPage(hub: hub)),
        ),
        _LinkRow(
          'Find duplicates',
          detail: 'Check for the same payment entered twice',
          onTap: () =>
              _openPage<void>(context, 'duplicates', _DuplicatesPage(hub: hub)),
        ),
        _LinkRow(
          'Settings',
          detail: 'Look, lock, backups, currency',
          onTap: () => _openPage<void>(
            context,
            'settings',
            _SettingsPage(
              hub: hub,
              onImport: onImport,
              onAppSettingsChanged: onAppSettingsChanged,
            ),
          ),
        ),
        _LinkRow(
          'Help',
          detail: 'Tutorial, app health, version',
          onTap: () =>
              _openPage<void>(context, 'help', _HelpPage(store: hub.store)),
        ),
      ]),
    ],
  );
}
