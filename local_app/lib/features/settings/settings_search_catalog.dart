class SettingsSearchEntry {
  final String id;
  final String title;
  final String section;
  final List<String> aliases;
  const SettingsSearchEntry({
    required this.id,
    required this.title,
    required this.section,
    this.aliases = const <String>[],
  });

  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return title.toLowerCase().contains(needle) ||
        section.toLowerCase().contains(needle) ||
        aliases.any((alias) => alias.toLowerCase().contains(needle));
  }
}

/// Privacy-safe metadata only. Never add financial records, account names,
/// transaction text, backup contents, diagnostics, PIN data or provider data.
const settingsSearchEntries = <SettingsSearchEntry>[
  SettingsSearchEntry(
    id: 'appearance',
    title: 'Appearance & display',
    section: 'Appearance & display',
    aliases: ['theme', 'layout', 'brightness'],
  ),
  SettingsSearchEntry(
    id: 'accessibility',
    title: 'Accessibility',
    section: 'Accessibility',
    aliases: ['text size', 'high contrast', 'reduce animation', 'large text'],
  ),
  SettingsSearchEntry(
    id: 'calendar',
    title: 'Calendar & planning',
    section: 'Calendar & planning',
    aliases: [
      'low balance',
      'working day',
      'planning',
      'debts',
      'loan',
      'credit card',
      'overdraft',
      'personal borrowing',
      'family borrowing',
      'finance agreement',
    ],
  ),
  SettingsSearchEntry(
    id: 'money-region',
    title: 'Money & regional settings',
    section: 'Money & regional settings',
    aliases: ['currency', 'region', 'date format', 'bank holidays'],
  ),
  SettingsSearchEntry(
    id: 'security',
    title: 'Security & privacy',
    section: 'Security & privacy',
    aliases: ['pin', 'biometric', 'screen privacy', 'lock'],
  ),
  SettingsSearchEntry(
    id: 'backup',
    title: 'Backup & recovery',
    section: 'Backup & recovery',
    aliases: [
      'safety backup',
      'recovery backup',
      'restore',
      'online backup',
      'encrypted online backup',
      'wifi only backup',
      'backup retention',
      'remote backup',
    ],
  ),
  SettingsSearchEntry(
    id: 'sync',
    title: 'Connections',
    section: 'Connections',
    aliases: [
      'wifi',
      'wi-fi',
      'pair device',
      'local sync',
      'trusted wifi',
      'device pairing',
      'encrypted sync',
      'sync history',
      'remove device',
    ],
  ),
  SettingsSearchEntry(
    id: 'banking',
    title: 'Connected banking',
    section: 'Connections',
    aliases: [
      'bank',
      'open banking',
      'connect bank',
      'reconnect',
      'read only',
      'consent',
      'disconnect bank',
      'bank status',
    ],
  ),
  SettingsSearchEntry(
    id: 'updates',
    title: 'Updates',
    section: 'Updates',
    aliases: [
      'update center',
      'apk',
      'version',
      'release',
      'critical update',
      'recommended update',
      'update progress',
      'retry update',
    ],
  ),
  SettingsSearchEntry(
    id: 'data',
    title: 'Data, import & export',
    section: 'Data, import & export',
    aliases: [
      'excel',
      'csv',
      'settings export',
      'settings import',
      'preferences export',
      'preferences import',
      'export settings only',
      'import settings only',
      'safe preferences',
    ],
  ),
  SettingsSearchEntry(
    id: 'history',
    title: 'History & audit trail',
    section: 'History & audit trail',
    aliases: ['changes', 'audit', 'history'],
  ),
  SettingsSearchEntry(
    id: 'notifications',
    title: 'Reminders & phone calendar',
    section: 'Reminders & phone calendar',
    aliases: [
      'notifications',
      'google calendar',
      'bills',
      'alerts',
      'reminder',
      'quiet hours',
      'payment warning',
      'one hour',
      'one day',
      'custom reminder',
    ],
  ),
  SettingsSearchEntry(
    id: 'help',
    title: 'Help & tutorial',
    section: 'Help & tutorial',
    aliases: ['help', 'tutorial', 'guide'],
  ),
  SettingsSearchEntry(
    id: 'diagnostics',
    title: 'Diagnostics & app health',
    section: 'Diagnostics & app health',
    aliases: ['health', 'integrity', 'diagnostic report'],
  ),
  SettingsSearchEntry(
    id: 'about',
    title: 'About & technical information',
    section: 'About & technical information',
    aliases: ['version', 'database location', 'technical'],
  ),
  SettingsSearchEntry(
    id: 'danger',
    title: 'Danger zone',
    section: 'Danger zone',
    aliases: ['reset', 'delete data'],
  ),
];

List<SettingsSearchEntry> searchSettings(String query) => settingsSearchEntries
    .where((entry) => entry.matches(query))
    .toList(growable: false);
