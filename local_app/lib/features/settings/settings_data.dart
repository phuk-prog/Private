part of '../../main.dart';

extension _SettingsData on _SettingsTabState {
  Future<void> _showDataSettings() async {
    await _showSettingsSection(
      'Data, import & export',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: const Text('Export CSV report'),
            subtitle: const Text(
              'Readable balances, recurring payments and debts.',
            ),
            onTap: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Export plaintext CSV?'),
                  content: const Text(
                    'CSV reports are not encrypted. They contain readable financial '
                    'information such as balances, recurring payments and debts. '
                    'Anyone who can access the saved file may be able to read it.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Export plaintext CSV'),
                    ),
                  ],
                ),
              );
              if (confirmed != true || !context.mounted) return;
              final uri = await BackupService.exportCsvReport(widget.store);
              if (context.mounted && uri != null) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('CSV report saved')),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.file_open),
            title: const Text('Import original Excel workbook'),
            subtitle: const Text(
              'Parses locally in the background, validates the workbook and shows a preview before any database write.',
            ),
            onTap: widget.onImport,
          ),
        ],
      ),
    );
  }
}
