part of '../../main.dart';

class _SettingsTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onImport;
  final VoidCallback onChanged;
  final VoidCallback onAppSettingsChanged;
  const _SettingsTab({
    required this.store,
    required this.onImport,
    required this.onChanged,
    required this.onAppSettingsChanged,
  });
  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab>
    with _SettingsAppearanceModule, _SettingsConnectionsUpdatesModule {
  bool _settingsSectionOpen = false;
  final AsyncActionGuard _asyncActions = AsyncActionGuard();
  static const _recoveryBackupAction = 'recovery-backup';
  static const _restoreAction = 'restore-backup';
  static const _safetyBackupAction = 'safety-backup';
  static const _integrityAction = 'integrity-check';
  String? _lastIntegrityResult;
  bool _resetBusy = false;
  bool _pinChangeBusy = false;
  @override
  void initState() {
    super.initState();
    _asyncActions.addListener(_asyncActionChanged);
  }

  void _asyncActionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _asyncActions.removeListener(_asyncActionChanged);
    _asyncActions.dispose();
    super.dispose();
  }

  Future<void> openGithubUpdates() async {
    final uri = Uri.parse(
      'https://github.com/phuk-prog/Private/actions/workflows/local-only-build.yml',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open GitHub.')));
    }
  }

  Future<void> _showSettingsSection(String title, Widget child) async {
    if (_settingsSectionOpen) return;
    _settingsSectionOpen = true;
    try {
      await Navigator.of(context).push<void>(
        moneyPageRoute<void>(
          settings: RouteSettings(
            name: 'settings/${title.toLowerCase().replaceAll(' ', '-')}',
          ),
          builder: (pageContext) => Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } finally {
      _settingsSectionOpen = false;
      if (mounted) setState(() {});
    }
  }

  Widget _settingsButton(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap, {
    Color? iconBackground,
    Widget? trailing,
  }) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final rowRadius = layout.id == 0
        ? 16.0
        : layout.radius.clamp(3.0, 28.0).toDouble();
    final iconRadius = layout.id == 0
        ? 13.0
        : (layout.buttonRadius * 0.8).clamp(2.0, 20.0).toDouble();

    return Card(
      margin: EdgeInsets.only(bottom: 9),
      child: InkWell(
        borderRadius: BorderRadius.circular(rowRadius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color:
                      (iconBackground ??
                      Theme.of(
                        context,
                      ).colorScheme.secondary.withValues(alpha: 0.10)),
                  borderRadius: BorderRadius.circular(iconRadius),
                  border: Border.all(color: colors.border),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.secondary,
                  size: 25,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.secondary,
                  ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets this state's part-file extensions call [setState].
  void _update(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final automaticDays = widget.store.automaticBackupDays;
    final lastAutomatic = widget.store.lastAutomaticBackupAt;
    final lastRecovery = widget.store.lastBackupAt;
    final backupDue =
        automaticDays > 0 &&
        (lastAutomatic == null ||
            DateTime.now().difference(lastAutomatic).inDays >= automaticDays);
    final integrity = _lastIntegrityResult;
    final bankStates = widget.store.bankConnectionStates();
    final bankNeedsAction = bankStates.any(
      (state) =>
          state.status == 'expiring_soon' ||
          state.status == 'reauth_required' ||
          state.status == 'expired' ||
          state.status == 'error',
    );
    final attention = <({IconData icon, String text, VoidCallback action})>[
      if (backupDue)
        (
          icon: Icons.backup_outlined,
          text: 'Safety Backup is due',
          action: _showBackupSettings,
        ),
      if (lastRecovery == null)
        (
          icon: Icons.phonelink_lock_outlined,
          text: 'Recovery Backup not created',
          action: _showBackupSettings,
        ),
      if (!widget.store.pinEnabled || !widget.store.screenPrivacyEnabled)
        (
          icon: Icons.security_outlined,
          text: 'Security protection needs attention',
          action: _showSecuritySettings,
        ),
      if (bankNeedsAction)
        (
          icon: Icons.account_balance_outlined,
          text: 'Bank connection needs attention',
          action: _showConnections,
        ),
      if (integrity != null && integrity != 'ok')
        (
          icon: Icons.warning_amber_rounded,
          text: 'Data integrity check needs attention',
          action: _showHelpAbout,
        ),
    ];

    final rows = <({IconData icon, String title, String subtitle, VoidCallback action})>[
      (
        icon: Icons.palette_outlined,
        title: 'Appearance & display',
        subtitle:
            '${widget.store.themeMode} • layout ${widget.store.layoutStyle + 1}',
        action: _showAppearance,
      ),
      (
        icon: Icons.accessibility_new,
        title: 'Accessibility',
        subtitle:
            '${widget.store.textSize} text • ${widget.store.highContrast ? 'high contrast' : 'standard contrast'}',
        action: _showAppearance,
      ),
      (
        icon: Icons.calendar_month_outlined,
        title: 'Calendar & planning',
        subtitle:
            'Daily totals • low balance ${_money(widget.store.lowBalanceThresholdCents)}',
        action: _showCalendarSettings,
      ),
      (
        icon: Icons.payments_outlined,
        title: 'Money & regional settings',
        subtitle:
            '${widget.store.currencySymbol} • ${_regionLabel(widget.store.region)}',
        action: _showCalendarSettings,
      ),
      (
        icon: Icons.security_outlined,
        title: 'Security & privacy',
        subtitle:
            '${widget.store.pinEnabled ? 'PIN on' : 'PIN off'} • ${widget.store.screenPrivacyEnabled ? 'screen privacy on' : 'screen privacy off'}',
        action: _showSecuritySettings,
      ),
      (
        icon: Icons.backup_outlined,
        title: 'Backup & recovery',
        subtitle: backupDue
            ? 'Safety Backup due'
            : (lastRecovery == null
                  ? 'Recovery Backup not created'
                  : 'Recovery Backup available'),
        action: _showBackupSettings,
      ),
      (
        icon: Icons.hub_outlined,
        title: 'Connections',
        subtitle: bankStates.isEmpty
            ? 'Home Wi-Fi sync • banking setup'
            : (bankNeedsAction
                  ? 'Banking action required'
                  : '${bankStates.length} bank connection${bankStates.length == 1 ? '' : 's'} • Home Wi-Fi'),
        action: _showConnections,
      ),
      (
        icon: Icons.system_update_alt,
        title: 'Updates',
        subtitle: '$appDisplayVersion • ${widget.store.updateChannel} channel',
        action: _showUpdates,
      ),
      (
        icon: Icons.import_export,
        title: 'Data, import & export',
        subtitle: 'Import • export • verify data',
        action: _showDataHistory,
      ),
      (
        icon: Icons.history,
        title: 'History & audit trail',
        subtitle: 'Review data history and audit information',
        action: _showDataHistory,
      ),
      (
        icon: Icons.notifications_outlined,
        title: 'Notifications & reminders',
        subtitle: 'Payment and app reminders',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.help_outline,
        title: 'Help & tutorial',
        subtitle: 'Help • replay tutorial',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.monitor_heart_outlined,
        title: 'Diagnostics & app health',
        subtitle: integrity == 'ok'
            ? 'Data integrity OK'
            : 'Attention required',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.info_outline,
        title: 'About & technical information',
        subtitle: 'Money Calendar $appDisplayVersion',
        action: _showHelpAbout,
      ),
      (
        icon: Icons.warning_amber_rounded,
        title: 'Danger zone',
        subtitle: 'Protected reset and destructive actions',
        action: _showSecuritySettings,
      ),
    ];

    return ListView(
      key: const Key('settings-list'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        Text(
          'Settings',
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        Text(
          'Manage Money Calendar without exposing private financial data.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          readOnly: true,
          onTap: _showSettingsSearch,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: 'Search settings',
            hintText: 'Theme, backup, PIN, reminders…',
          ),
        ),
        if (attention.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Attention needed',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: [
                for (final item in attention)
                  ListTile(
                    leading: Icon(item.icon, color: colors.negative),
                    title: Text(item.text),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: item.action,
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final row in rows)
          _settingsButton(row.icon, row.title, row.subtitle, row.action),
      ],
    );
  }
}

String _regionLabel(String r) => r == 'scotland'
    ? 'Scotland'
    : r == 'northern_ireland'
    ? 'Northern Ireland'
    : 'England & Wales';
String _timeText(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _money(int? cents) =>
    formatMoneyDisplay(cents, currencySymbol: _currencySymbol);

Color _moneyColor(
  int? cents, {
  Color? zeroColor,
  Color? positiveColor,
  Color? negativeColor,
}) {
  if (cents == null || cents == 0) return zeroColor ?? Colors.black87;
  return cents < 0
      ? (negativeColor ?? Colors.red)
      : (positiveColor ?? Colors.green.shade700);
}

Text _moneyValue(
  BuildContext context,
  int? cents, {
  TextStyle? style,
  bool positiveGreen = false,
  Color? zeroColor,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Text(
    _money(cents),
    style: (style ?? DefaultTextStyle.of(context).style).copyWith(
      color: _moneyColor(
        cents,
        zeroColor: zeroColor ?? scheme.onSurface,
        positiveColor: positiveGreen
            ? scheme.tertiary
            : (style?.color ?? DefaultTextStyle.of(context).style.color),
        negativeColor: scheme.error,
      ),
    ),
  );
}

String _monthName(DateTime d) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${names[d.month - 1]} ${d.year}';
}

String _dateText(DateTime d) {
  final dd = d.day.toString().padLeft(2, '0'),
      mm = d.month.toString().padLeft(2, '0'),
      yyyy = d.year.toString();
  if (_displayDateFormat == 'MM/DD/YYYY') return '$mm/$dd/$yyyy';
  if (_displayDateFormat == 'YYYY-MM-DD') return '$yyyy-$mm-$dd';
  return '$dd/$mm/$yyyy';
}

String _frequencyText(RecurringPayment r) {
  if (r.frequency == 'monthly') return 'Monthly • day ${r.dueDay ?? 1}';
  if (r.frequency == 'custom' || r.frequency == 'other')
    return 'Every ${r.customEvery ?? 1} ${r.customUnit ?? 'days'}';
  const labels = {
    'weekly': 'Weekly',
    'every_2_weeks': 'Every 2 weeks',
    'every_4_weeks': 'Every 4 weeks',
    'quarterly': 'Quarterly',
    'yearly': 'Yearly',
  };
  return labels[r.frequency] ?? r.frequency.replaceAll('_', ' ');
}

String _debtFrequencyText(String f) {
  const labels = {
    'weekly': 'Weekly',
    'every_2_weeks': 'Every 2 weeks',
    'monthly': 'Monthly',
    'every_4_weeks': 'Every 4 weeks',
    'quarterly': 'Quarterly',
    'yearly': 'Yearly',
  };
  return labels[f] ?? f.replaceAll('_', ' ');
}

String _payoffDuration(DateTime target) {
  final today = DateTime.now();
  final days = DateTime(
    target.year,
    target.month,
    target.day,
  ).difference(DateTime(today.year, today.month, today.day)).inDays;
  if (days <= 0) return 'Paid off';
  if (days < 14) return '${days} days';
  if (days < 60) return '${(days / 7).ceil()} weeks';
  if (days < 730) return '${(days / 30.44).ceil()} months';
  final years = days ~/ 365;
  final months = ((days % 365) / 30.44).round();
  return months == 0 ? '${years} years' : '${years} years ${months} months';
}
