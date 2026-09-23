import 'package:flutter/material.dart';

import 'database.dart';
import 'models.dart';
import 'secure_auth.dart';
import 'security.dart';
import 'services/screen_privacy.dart';

class FirstRunOnboarding extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onFinished;

  const FirstRunOnboarding({
    super.key,
    required this.store,
    required this.onFinished,
  });

  @override
  State<FirstRunOnboarding> createState() => _FirstRunOnboardingState();
}

class _FirstRunOnboardingState extends State<FirstRunOnboarding> {
  final _pin = TextEditingController();
  final _pinConfirm = TextEditingController();
  final _openingBalance = TextEditingController();

  int _step = 0;
  bool _busy = false;
  bool _useLock = false;
  bool _useBiometrics = false;
  bool _biometricSupported = false;
  bool _screenPrivacy = true;
  String _region = 'england_wales';
  String _currencyChoice = 'device';
  DateTime _openingDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _useLock = widget.store.pinEnabled;
    _screenPrivacy = widget.store.screenPrivacyEnabled;
    _region = widget.store.region;
    _loadBiometricState();
  }

  Future<void> _loadBiometricState() async {
    final supported = await SecureAuth.biometricAvailable();
    final enabled = await SecureAuth.biometricEnabled();
    if (!mounted) return;
    setState(() {
      _biometricSupported = supported;
      _useBiometrics = supported && enabled;
    });
  }

  @override
  void dispose() {
    _pin.dispose();
    _pinConfirm.dispose();
    _openingBalance.dispose();
    super.dispose();
  }

  String _deviceCurrency() {
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode?.toUpperCase();
    const euroCountries = <String>{
      'AT','BE','HR','CY','EE','FI','FR','DE','GR','IE','IT','LV','LT','LU',
      'MT','NL','PT','SK','SI','ES',
    };
    if (country == 'GB' || country == 'IM' || country == 'JE' || country == 'GG') {
      return '£';
    }
    if (euroCountries.contains(country)) return '€';
    if (country == 'US' || country == 'CA' || country == 'AU' || country == 'NZ') {
      return '\
    }
    return '£';
  }

  Future<void> _continueSecurity() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_useLock) {
        final value = _pin.text.trim();
        final existingCanRemain =
            widget.store.pinEnabled && value.isEmpty && await SecureAuth.readVerifier() != null;
        if (!existingCanRemain) {
          if (value != _pinConfirm.text.trim() ||
              (value.length != 4 && value.length != 6) ||
              !RegExp(r'^\d+$').hasMatch(value)) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Choose a matching 4 or 6 digit PIN.'),
                ),
              );
            }
            return;
          }
          final salt = PinSecurity.newSalt();
          final hash = await PinSecurity.hashPin(value, salt);
          await SecureAuth.saveVerifier(
            hash,
            salt,
            PinSecurity.currentAlgorithm,
          );
          widget.store.setPinEnabled();
        }
        await SecureAuth.setBiometricEnabled(
          _biometricSupported && _useBiometrics,
        );
        widget.store.setLockTimeoutSeconds(0);
      } else {
        await SecureAuth.clearVerifier();
        await SecureAuth.setBiometricEnabled(false);
        widget.store.clearPin();
      }

      widget.store.setScreenPrivacyEnabled(_screenPrivacy);
      await ScreenPrivacy.setSecure(_screenPrivacy);
      if (mounted) setState(() => _step = 2);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _continueLocale() {
    widget.store.setRegion(_region);
    final currency =
        _currencyChoice == 'device' ? _deviceCurrency() : _currencyChoice;
    widget.store.setCurrencySymbol(currency);
    setState(() => _step = 3);
  }

  Future<void> _saveOpeningAndStartTutorial({required bool saveBalance}) async {
    if (saveBalance) {
      final value = double.tryParse(_openingBalance.text.trim());
      if (value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid opening balance.')),
        );
        return;
      }
      widget.store.addAnchor(
        BalanceAnchor(
          date: DateTime(
            _openingDate.year,
            _openingDate.month,
            _openingDate.day,
          ),
          totalCents: (value * 100).round(),
          note: 'Opening balance',
        ),
      );
      widget.store.refreshFinancialSnapshot();
    }

    if (!mounted) return;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const TutorialFlow(),
      ),
    );
    if (completed == true && mounted) {
      widget.store.setOnboardingComplete(true);
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      0 => 'Welcome to Money Calendar',
      1 => 'Protect your money plan',
      2 => 'Set your region and currency',
      _ => 'Add an opening balance',
    };
    final subtitle = switch (_step) {
      0 => 'Private, offline-first planning for the money you have and the money coming next.',
      1 => 'Security is optional. If you use biometrics, your PIN always remains the fallback.',
      2 => 'Region controls UK bank-holiday working-day rules. No GPS permission is used.',
      _ => 'You can start with a real balance now or set it up later.',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Money Calendar 0.01'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                LinearProgressIndicator(value: (_step + 1) / 4),
                const SizedBox(height: 24),
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const SizedBox(height: 8),
                Text(subtitle),
                const SizedBox(height: 24),
                if (_step == 0) _welcomeCard(),
                if (_step == 1) _securityCard(),
                if (_step == 2) _localeCard(),
                if (_step == 3) _openingCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _welcomeCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.shield_outlined, size: 36),
              title: Text('Your financial data stays on this device'),
              subtitle: Text(
                'No account, advertising, analytics, telemetry or hidden cloud database.',
              ),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.calendar_month_outlined),
              title: Text('Plan from real balances'),
              subtitle: Text(
                'Calendar days show their end-of-day balance after scheduled money in, money out and debt payments.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Start setup'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _securityCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use app lock'),
              subtitle: const Text(
                'Lock immediately when Money Calendar leaves the foreground.',
              ),
              value: _useLock,
              onChanged: (value) => setState(() {
                _useLock = value;
                if (!value) _useBiometrics = false;
              }),
            ),
            if (_useLock) ...[
              TextField(
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: '4 or 6 digit PIN'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pinConfirm,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Confirm PIN'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use biometrics'),
                subtitle: Text(
                  _biometricSupported
                      ? 'Fingerprint/face can unlock the app; the PIN remains available.'
                      : 'Biometric unlock is not available on this device.',
                ),
                value: _biometricSupported && _useBiometrics,
                onChanged: _biometricSupported
                    ? (value) => setState(() => _useBiometrics = value)
                    : null,
              ),
            ],
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Screen privacy'),
              subtitle: const Text(
                'Block screenshots and obscure recent-app previews on Android.',
              ),
              value: _screenPrivacy,
              onChanged: (value) => setState(() => _screenPrivacy = value),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _continueSecurity,
                child: Text(_busy ? 'Saving…' : 'Continue'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step = 0),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _localeCard() {
    final deviceCurrency = _deviceCurrency();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              value: _region,
              decoration: const InputDecoration(
                labelText: 'UK region / bank holidays',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'england_wales',
                  child: Text('England & Wales'),
                ),
                DropdownMenuItem(
                  value: 'scotland',
                  child: Text('Scotland'),
                ),
                DropdownMenuItem(
                  value: 'northern_ireland',
                  child: Text('Northern Ireland'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _region = value);
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _currencyChoice,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                DropdownMenuItem(
                  value: 'device',
                  child: Text('Use device region ($deviceCurrency)'),
                ),
                const DropdownMenuItem(value: '£', child: Text('GBP (£)')),
                const DropdownMenuItem(value: '€', child: Text('Euro (€)')),
                const DropdownMenuItem(value: '\,
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currencyChoice = value);
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _continueLocale,
                child: const Text('Continue'),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _openingCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _openingBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: 'Opening balance ${widget.store.currencySymbol}',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final chosen = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: _openingDate,
                );
                if (chosen != null) setState(() => _openingDate = chosen);
              },
              icon: const Icon(Icons.calendar_today),
              label: Text(
                'Effective date: ${_openingDate.day.toString().padLeft(2,'0')}/'
                '${_openingDate.month.toString().padLeft(2,'0')}/${_openingDate.year}',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: true),
              child: const Text('Save balance & continue'),
            ),
            TextButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: false),
              child: const Text('Set up later'),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 2),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }
}

class TutorialFlow extends StatefulWidget {
  const TutorialFlow({super.key});

  @override
  State<TutorialFlow> createState() => _TutorialFlowState();
}

class _TutorialFlowState extends State<TutorialFlow> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _calendarBreakdown = false;
  bool _recurringExpanded = false;
  bool _debtExpanded = false;

  static const int _pageCount = 6;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int page) {
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _finish() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('How Money Calendar works'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text('Skip tutorial'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_page + 1) / _pageCount),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (value) => setState(() => _page = value),
                children: [
                  _tutorialPage(
                    icon: Icons.calendar_month,
                    title: 'Calendar',
                    subtitle:
                        'Every visible day shows its end-of-day available-cash balance.',
                    child: _calendarDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.show_chart,
                    title: 'Forecast & Activity',
                    subtitle:
                        'Forecast looks ahead using the same rules as Calendar. Activity explains what was entered or recorded.',
                    child: _forecastDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.repeat,
                    title: 'Recurring',
                    subtitle:
                        'Schedule income and bills once. Working-day rules decide where dates land.',
                    child: _recurringDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.account_balance_wallet,
                    title: 'Accounts & Balance',
                    subtitle:
                        'Balance checks reset the Calendar from a real confirmed available-cash figure.',
                    child: _balanceDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.payments,
                    title: 'Debts',
                    subtitle:
                        'Recorded payments reduce debt; future payments remain projections and the final one is capped.',
                    child: _debtDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.settings,
                    title: 'Settings & backups',
                    subtitle:
                        'Security, appearance, recovery backups and optional automatic safety backups live here.',
                    child: _settingsDemo(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                children: [
                  if (_page > 0)
                    OutlinedButton(
                      onPressed: () => _go(_page - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed:
                        _page == _pageCount - 1 ? _finish : () => _go(_page + 1),
                    child: Text(
                      _page == _pageCount - 1 ? 'Finish' : 'Next',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tutorialPage({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            avatar: const Icon(Icons.science_outlined, size: 16),
            label: const Text('DEMO • not saved'),
          ),
        ),
        const SizedBox(height: 10),
        Icon(icon, size: 44),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
              ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        child,
      ],
    );
  }

  Widget _calendarDemo() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Opening balance'),
              trailing: Text('£1,320.00'),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in const [
                  ('Mon 14', '£1,268'),
                  ('Tue 15', '£1,150'),
                  ('Wed 16', '£2,040'),
                  ('Thu 17', '£1,998'),
                ])
                  InkWell(
                    onTap: () => setState(
                      () => _calendarBreakdown = !_calendarBreakdown,
                    ),
                    child: Container(
                      width: 112,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(item.$1),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(5),
                            color: Theme.of(context).colorScheme.primary,
                            child: Text(
                              'EOD ${item.$2}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_calendarBreakdown) ...[
              const Divider(height: 24),
              const ListTile(
                dense: true,
                title: Text('Starting balance'),
                trailing: Text('£1,150.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Salary'),
                trailing: Text('+£950.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Energy'),
                trailing: Text('-£60.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('End-of-day balance'),
                trailing: Text('£2,040.00'),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Tap a demo day to see how its total is reached.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _forecastDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.trending_up),
            title: Text('3 month projected closing balance'),
            trailing: Text('£2,410.00'),
          ),
          ListTile(
            leading: Icon(Icons.south_west),
            title: Text('Expected money in'),
            trailing: Text('£7,350.00'),
          ),
          ListTile(
            leading: Icon(Icons.north_east),
            title: Text('Expected money out'),
            trailing: Text('£6,260.00'),
          ),
          Divider(),
          ListTile(
            leading: Icon(Icons.history),
            title: Text('Activity'),
            subtitle: Text(
              'Search recorded and planned items without counting balance corrections as spending.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _recurringDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.account_balance),
            title: Text('Salary'),
            subtitle: Text('Monthly • previous working day'),
            trailing: Text('+£2,450'),
          ),
          const ListTile(
            leading: Icon(Icons.home),
            title: Text('Mortgage'),
            subtitle: Text('Monthly • next working day'),
            trailing: Text('-£825'),
          ),
          ExpansionTile(
            initiallyExpanded: _recurringExpanded,
            onExpansionChanged: (value) =>
                setState(() => _recurringExpanded = value),
            title: const Text('Every 4 weeks'),
            subtitle: const Text('Always exactly 28 days from a known date'),
            children: const [
              ListTile(title: Text('Known payment date • 18 Sep')),
              ListTile(title: Text('Next • 16 Oct')),
              ListTile(title: Text('Then • 13 Nov')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _balanceDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.account_balance_wallet_outlined),
            title: Text('Current account'),
            trailing: Text('£1,482.20'),
          ),
          ListTile(
            leading: Icon(Icons.savings_outlined),
            title: Text('Savings'),
            trailing: Text('£2,100.00'),
          ),
          ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card • liability'),
            trailing: Text('£760.00 owed'),
          ),
          Divider(),
          ListTile(
            title: Text('Available cash used by Calendar'),
            trailing: Text('£3,582.20'),
          ),
        ],
      ),
    );
  }

  Widget _debtDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card'),
            subtitle: Text('Current amount owed'),
            trailing: Text('£760.00'),
          ),
          const LinearProgressIndicator(value: .55),
          ExpansionTile(
            initiallyExpanded: _debtExpanded,
            onExpansionChanged: (value) =>
                setState(() => _debtExpanded = value),
            title: const Text('Future payment schedule'),
            children: const [
              ListTile(title: Text('01 Oct'), trailing: Text('£180.00')),
              ListTile(title: Text('01 Nov'), trailing: Text('£180.00')),
              ListTile(
                title: Text('Final payment'),
                trailing: Text('£40.00 • capped'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.security_outlined),
            title: Text('Security & privacy'),
          ),
          ListTile(
            leading: Icon(Icons.backup_outlined),
            title: Text('Backup & sync'),
            subtitle: Text('Automatic safety backups are off by default'),
          ),
          ListTile(
            leading: Icon(Icons.lock_reset),
            title: Text('Recovery Backup'),
            subtitle: Text('Passphrase protected for reinstall/another device'),
          ),
          ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Appearance & display'),
          ),
        ],
      ),
    );
  }
}
;
    }
    return '£';
  }

  Future<void> _continueSecurity() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_useLock) {
        final value = _pin.text.trim();
        final existingCanRemain =
            widget.store.pinEnabled && value.isEmpty && await SecureAuth.readVerifier() != null;
        if (!existingCanRemain) {
          if (value != _pinConfirm.text.trim() ||
              (value.length != 4 && value.length != 6) ||
              !RegExp(r'^\d+$').hasMatch(value)) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Choose a matching 4 or 6 digit PIN.'),
                ),
              );
            }
            return;
          }
          final salt = PinSecurity.newSalt();
          final hash = await PinSecurity.hashPin(value, salt);
          await SecureAuth.saveVerifier(
            hash,
            salt,
            PinSecurity.currentAlgorithm,
          );
          widget.store.setPinEnabled();
        }
        await SecureAuth.setBiometricEnabled(
          _biometricSupported && _useBiometrics,
        );
        widget.store.setLockTimeoutSeconds(0);
      } else {
        await SecureAuth.clearVerifier();
        await SecureAuth.setBiometricEnabled(false);
        widget.store.clearPin();
      }

      widget.store.setScreenPrivacyEnabled(_screenPrivacy);
      await ScreenPrivacy.setSecure(_screenPrivacy);
      if (mounted) setState(() => _step = 2);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _continueLocale() {
    widget.store.setRegion(_region);
    final currency =
        _currencyChoice == 'device' ? _deviceCurrency() : _currencyChoice;
    widget.store.setCurrencySymbol(currency);
    setState(() => _step = 3);
  }

  Future<void> _saveOpeningAndStartTutorial({required bool saveBalance}) async {
    if (saveBalance) {
      final value = double.tryParse(_openingBalance.text.trim());
      if (value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid opening balance.')),
        );
        return;
      }
      widget.store.addAnchor(
        BalanceAnchor(
          date: DateTime(
            _openingDate.year,
            _openingDate.month,
            _openingDate.day,
          ),
          totalCents: (value * 100).round(),
          note: 'Opening balance',
        ),
      );
      widget.store.refreshFinancialSnapshot();
    }

    if (!mounted) return;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const TutorialFlow(),
      ),
    );
    if (completed == true && mounted) {
      widget.store.setOnboardingComplete(true);
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      0 => 'Welcome to Money Calendar',
      1 => 'Protect your money plan',
      2 => 'Set your region and currency',
      _ => 'Add an opening balance',
    };
    final subtitle = switch (_step) {
      0 => 'Private, offline-first planning for the money you have and the money coming next.',
      1 => 'Security is optional. If you use biometrics, your PIN always remains the fallback.',
      2 => 'Region controls UK bank-holiday working-day rules. No GPS permission is used.',
      _ => 'You can start with a real balance now or set it up later.',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Money Calendar 0.01'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                LinearProgressIndicator(value: (_step + 1) / 4),
                const SizedBox(height: 24),
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const SizedBox(height: 8),
                Text(subtitle),
                const SizedBox(height: 24),
                if (_step == 0) _welcomeCard(),
                if (_step == 1) _securityCard(),
                if (_step == 2) _localeCard(),
                if (_step == 3) _openingCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _welcomeCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.shield_outlined, size: 36),
              title: Text('Your financial data stays on this device'),
              subtitle: Text(
                'No account, advertising, analytics, telemetry or hidden cloud database.',
              ),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.calendar_month_outlined),
              title: Text('Plan from real balances'),
              subtitle: Text(
                'Calendar days show their end-of-day balance after scheduled money in, money out and debt payments.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Start setup'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _securityCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use app lock'),
              subtitle: const Text(
                'Lock immediately when Money Calendar leaves the foreground.',
              ),
              value: _useLock,
              onChanged: (value) => setState(() {
                _useLock = value;
                if (!value) _useBiometrics = false;
              }),
            ),
            if (_useLock) ...[
              TextField(
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: '4 or 6 digit PIN'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pinConfirm,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Confirm PIN'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use biometrics'),
                subtitle: Text(
                  _biometricSupported
                      ? 'Fingerprint/face can unlock the app; the PIN remains available.'
                      : 'Biometric unlock is not available on this device.',
                ),
                value: _biometricSupported && _useBiometrics,
                onChanged: _biometricSupported
                    ? (value) => setState(() => _useBiometrics = value)
                    : null,
              ),
            ],
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Screen privacy'),
              subtitle: const Text(
                'Block screenshots and obscure recent-app previews on Android.',
              ),
              value: _screenPrivacy,
              onChanged: (value) => setState(() => _screenPrivacy = value),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _continueSecurity,
                child: Text(_busy ? 'Saving…' : 'Continue'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step = 0),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _localeCard() {
    final deviceCurrency = _deviceCurrency();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              value: _region,
              decoration: const InputDecoration(
                labelText: 'UK region / bank holidays',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'england_wales',
                  child: Text('England & Wales'),
                ),
                DropdownMenuItem(
                  value: 'scotland',
                  child: Text('Scotland'),
                ),
                DropdownMenuItem(
                  value: 'northern_ireland',
                  child: Text('Northern Ireland'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _region = value);
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _currencyChoice,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                DropdownMenuItem(
                  value: 'device',
                  child: Text('Use device region ($deviceCurrency)'),
                ),
                const DropdownMenuItem(value: '£', child: Text('GBP (£)')),
                const DropdownMenuItem(value: '€', child: Text('Euro (€)')),
                const DropdownMenuItem(value: '$', child: Text('Dollar ($)')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currencyChoice = value);
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _continueLocale,
                child: const Text('Continue'),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _openingCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _openingBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: 'Opening balance ${widget.store.currencySymbol}',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final chosen = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: _openingDate,
                );
                if (chosen != null) setState(() => _openingDate = chosen);
              },
              icon: const Icon(Icons.calendar_today),
              label: Text(
                'Effective date: ${_openingDate.day.toString().padLeft(2,'0')}/'
                '${_openingDate.month.toString().padLeft(2,'0')}/${_openingDate.year}',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: true),
              child: const Text('Save balance & continue'),
            ),
            TextButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: false),
              child: const Text('Set up later'),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 2),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }
}

class TutorialFlow extends StatefulWidget {
  const TutorialFlow({super.key});

  @override
  State<TutorialFlow> createState() => _TutorialFlowState();
}

class _TutorialFlowState extends State<TutorialFlow> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _calendarBreakdown = false;
  bool _recurringExpanded = false;
  bool _debtExpanded = false;

  static const int _pageCount = 6;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int page) {
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _finish() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('How Money Calendar works'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text('Skip tutorial'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_page + 1) / _pageCount),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (value) => setState(() => _page = value),
                children: [
                  _tutorialPage(
                    icon: Icons.calendar_month,
                    title: 'Calendar',
                    subtitle:
                        'Every visible day shows its end-of-day available-cash balance.',
                    child: _calendarDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.show_chart,
                    title: 'Forecast & Activity',
                    subtitle:
                        'Forecast looks ahead using the same rules as Calendar. Activity explains what was entered or recorded.',
                    child: _forecastDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.repeat,
                    title: 'Recurring',
                    subtitle:
                        'Schedule income and bills once. Working-day rules decide where dates land.',
                    child: _recurringDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.account_balance_wallet,
                    title: 'Accounts & Balance',
                    subtitle:
                        'Balance checks reset the Calendar from a real confirmed available-cash figure.',
                    child: _balanceDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.payments,
                    title: 'Debts',
                    subtitle:
                        'Recorded payments reduce debt; future payments remain projections and the final one is capped.',
                    child: _debtDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.settings,
                    title: 'Settings & backups',
                    subtitle:
                        'Security, appearance, recovery backups and optional automatic safety backups live here.',
                    child: _settingsDemo(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                children: [
                  if (_page > 0)
                    OutlinedButton(
                      onPressed: () => _go(_page - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed:
                        _page == _pageCount - 1 ? _finish : () => _go(_page + 1),
                    child: Text(
                      _page == _pageCount - 1 ? 'Finish' : 'Next',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tutorialPage({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            avatar: const Icon(Icons.science_outlined, size: 16),
            label: const Text('DEMO • not saved'),
          ),
        ),
        const SizedBox(height: 10),
        Icon(icon, size: 44),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
              ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        child,
      ],
    );
  }

  Widget _calendarDemo() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Opening balance'),
              trailing: Text('£1,320.00'),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in const [
                  ('Mon 14', '£1,268'),
                  ('Tue 15', '£1,150'),
                  ('Wed 16', '£2,040'),
                  ('Thu 17', '£1,998'),
                ])
                  InkWell(
                    onTap: () => setState(
                      () => _calendarBreakdown = !_calendarBreakdown,
                    ),
                    child: Container(
                      width: 112,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(item.$1),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(5),
                            color: Theme.of(context).colorScheme.primary,
                            child: Text(
                              'EOD ${item.$2}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_calendarBreakdown) ...[
              const Divider(height: 24),
              const ListTile(
                dense: true,
                title: Text('Starting balance'),
                trailing: Text('£1,150.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Salary'),
                trailing: Text('+£950.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Energy'),
                trailing: Text('-£60.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('End-of-day balance'),
                trailing: Text('£2,040.00'),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Tap a demo day to see how its total is reached.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _forecastDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.trending_up),
            title: Text('3 month projected closing balance'),
            trailing: Text('£2,410.00'),
          ),
          ListTile(
            leading: Icon(Icons.south_west),
            title: Text('Expected money in'),
            trailing: Text('£7,350.00'),
          ),
          ListTile(
            leading: Icon(Icons.north_east),
            title: Text('Expected money out'),
            trailing: Text('£6,260.00'),
          ),
          Divider(),
          ListTile(
            leading: Icon(Icons.history),
            title: Text('Activity'),
            subtitle: Text(
              'Search recorded and planned items without counting balance corrections as spending.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _recurringDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.account_balance),
            title: Text('Salary'),
            subtitle: Text('Monthly • previous working day'),
            trailing: Text('+£2,450'),
          ),
          const ListTile(
            leading: Icon(Icons.home),
            title: Text('Mortgage'),
            subtitle: Text('Monthly • next working day'),
            trailing: Text('-£825'),
          ),
          ExpansionTile(
            initiallyExpanded: _recurringExpanded,
            onExpansionChanged: (value) =>
                setState(() => _recurringExpanded = value),
            title: const Text('Every 4 weeks'),
            subtitle: const Text('Always exactly 28 days from a known date'),
            children: const [
              ListTile(title: Text('Known payment date • 18 Sep')),
              ListTile(title: Text('Next • 16 Oct')),
              ListTile(title: Text('Then • 13 Nov')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _balanceDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.account_balance_wallet_outlined),
            title: Text('Current account'),
            trailing: Text('£1,482.20'),
          ),
          ListTile(
            leading: Icon(Icons.savings_outlined),
            title: Text('Savings'),
            trailing: Text('£2,100.00'),
          ),
          ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card • liability'),
            trailing: Text('£760.00 owed'),
          ),
          Divider(),
          ListTile(
            title: Text('Available cash used by Calendar'),
            trailing: Text('£3,582.20'),
          ),
        ],
      ),
    );
  }

  Widget _debtDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card'),
            subtitle: Text('Current amount owed'),
            trailing: Text('£760.00'),
          ),
          const LinearProgressIndicator(value: .55),
          ExpansionTile(
            initiallyExpanded: _debtExpanded,
            onExpansionChanged: (value) =>
                setState(() => _debtExpanded = value),
            title: const Text('Future payment schedule'),
            children: const [
              ListTile(title: Text('01 Oct'), trailing: Text('£180.00')),
              ListTile(title: Text('01 Nov'), trailing: Text('£180.00')),
              ListTile(
                title: Text('Final payment'),
                trailing: Text('£40.00 • capped'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.security_outlined),
            title: Text('Security & privacy'),
          ),
          ListTile(
            leading: Icon(Icons.backup_outlined),
            title: Text('Backup & sync'),
            subtitle: Text('Automatic safety backups are off by default'),
          ),
          ListTile(
            leading: Icon(Icons.lock_reset),
            title: Text('Recovery Backup'),
            subtitle: Text('Passphrase protected for reinstall/another device'),
          ),
          ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Appearance & display'),
          ),
        ],
      ),
    );
  }
}
, child: Text('Dollar (\$)')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currencyChoice = value);
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _continueLocale,
                child: const Text('Continue'),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _openingCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _openingBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: 'Opening balance ${widget.store.currencySymbol}',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final chosen = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: _openingDate,
                );
                if (chosen != null) setState(() => _openingDate = chosen);
              },
              icon: const Icon(Icons.calendar_today),
              label: Text(
                'Effective date: ${_openingDate.day.toString().padLeft(2,'0')}/'
                '${_openingDate.month.toString().padLeft(2,'0')}/${_openingDate.year}',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: true),
              child: const Text('Save balance & continue'),
            ),
            TextButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: false),
              child: const Text('Set up later'),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 2),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }
}

class TutorialFlow extends StatefulWidget {
  const TutorialFlow({super.key});

  @override
  State<TutorialFlow> createState() => _TutorialFlowState();
}

class _TutorialFlowState extends State<TutorialFlow> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _calendarBreakdown = false;
  bool _recurringExpanded = false;
  bool _debtExpanded = false;

  static const int _pageCount = 6;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int page) {
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _finish() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('How Money Calendar works'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text('Skip tutorial'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_page + 1) / _pageCount),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (value) => setState(() => _page = value),
                children: [
                  _tutorialPage(
                    icon: Icons.calendar_month,
                    title: 'Calendar',
                    subtitle:
                        'Every visible day shows its end-of-day available-cash balance.',
                    child: _calendarDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.show_chart,
                    title: 'Forecast & Activity',
                    subtitle:
                        'Forecast looks ahead using the same rules as Calendar. Activity explains what was entered or recorded.',
                    child: _forecastDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.repeat,
                    title: 'Recurring',
                    subtitle:
                        'Schedule income and bills once. Working-day rules decide where dates land.',
                    child: _recurringDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.account_balance_wallet,
                    title: 'Accounts & Balance',
                    subtitle:
                        'Balance checks reset the Calendar from a real confirmed available-cash figure.',
                    child: _balanceDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.payments,
                    title: 'Debts',
                    subtitle:
                        'Recorded payments reduce debt; future payments remain projections and the final one is capped.',
                    child: _debtDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.settings,
                    title: 'Settings & backups',
                    subtitle:
                        'Security, appearance, recovery backups and optional automatic safety backups live here.',
                    child: _settingsDemo(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                children: [
                  if (_page > 0)
                    OutlinedButton(
                      onPressed: () => _go(_page - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed:
                        _page == _pageCount - 1 ? _finish : () => _go(_page + 1),
                    child: Text(
                      _page == _pageCount - 1 ? 'Finish' : 'Next',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tutorialPage({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            avatar: const Icon(Icons.science_outlined, size: 16),
            label: const Text('DEMO • not saved'),
          ),
        ),
        const SizedBox(height: 10),
        Icon(icon, size: 44),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
              ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        child,
      ],
    );
  }

  Widget _calendarDemo() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Opening balance'),
              trailing: Text('£1,320.00'),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in const [
                  ('Mon 14', '£1,268'),
                  ('Tue 15', '£1,150'),
                  ('Wed 16', '£2,040'),
                  ('Thu 17', '£1,998'),
                ])
                  InkWell(
                    onTap: () => setState(
                      () => _calendarBreakdown = !_calendarBreakdown,
                    ),
                    child: Container(
                      width: 112,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(item.$1),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(5),
                            color: Theme.of(context).colorScheme.primary,
                            child: Text(
                              'EOD ${item.$2}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_calendarBreakdown) ...[
              const Divider(height: 24),
              const ListTile(
                dense: true,
                title: Text('Starting balance'),
                trailing: Text('£1,150.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Salary'),
                trailing: Text('+£950.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Energy'),
                trailing: Text('-£60.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('End-of-day balance'),
                trailing: Text('£2,040.00'),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Tap a demo day to see how its total is reached.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _forecastDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.trending_up),
            title: Text('3 month projected closing balance'),
            trailing: Text('£2,410.00'),
          ),
          ListTile(
            leading: Icon(Icons.south_west),
            title: Text('Expected money in'),
            trailing: Text('£7,350.00'),
          ),
          ListTile(
            leading: Icon(Icons.north_east),
            title: Text('Expected money out'),
            trailing: Text('£6,260.00'),
          ),
          Divider(),
          ListTile(
            leading: Icon(Icons.history),
            title: Text('Activity'),
            subtitle: Text(
              'Search recorded and planned items without counting balance corrections as spending.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _recurringDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.account_balance),
            title: Text('Salary'),
            subtitle: Text('Monthly • previous working day'),
            trailing: Text('+£2,450'),
          ),
          const ListTile(
            leading: Icon(Icons.home),
            title: Text('Mortgage'),
            subtitle: Text('Monthly • next working day'),
            trailing: Text('-£825'),
          ),
          ExpansionTile(
            initiallyExpanded: _recurringExpanded,
            onExpansionChanged: (value) =>
                setState(() => _recurringExpanded = value),
            title: const Text('Every 4 weeks'),
            subtitle: const Text('Always exactly 28 days from a known date'),
            children: const [
              ListTile(title: Text('Known payment date • 18 Sep')),
              ListTile(title: Text('Next • 16 Oct')),
              ListTile(title: Text('Then • 13 Nov')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _balanceDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.account_balance_wallet_outlined),
            title: Text('Current account'),
            trailing: Text('£1,482.20'),
          ),
          ListTile(
            leading: Icon(Icons.savings_outlined),
            title: Text('Savings'),
            trailing: Text('£2,100.00'),
          ),
          ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card • liability'),
            trailing: Text('£760.00 owed'),
          ),
          Divider(),
          ListTile(
            title: Text('Available cash used by Calendar'),
            trailing: Text('£3,582.20'),
          ),
        ],
      ),
    );
  }

  Widget _debtDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card'),
            subtitle: Text('Current amount owed'),
            trailing: Text('£760.00'),
          ),
          const LinearProgressIndicator(value: .55),
          ExpansionTile(
            initiallyExpanded: _debtExpanded,
            onExpansionChanged: (value) =>
                setState(() => _debtExpanded = value),
            title: const Text('Future payment schedule'),
            children: const [
              ListTile(title: Text('01 Oct'), trailing: Text('£180.00')),
              ListTile(title: Text('01 Nov'), trailing: Text('£180.00')),
              ListTile(
                title: Text('Final payment'),
                trailing: Text('£40.00 • capped'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.security_outlined),
            title: Text('Security & privacy'),
          ),
          ListTile(
            leading: Icon(Icons.backup_outlined),
            title: Text('Backup & sync'),
            subtitle: Text('Automatic safety backups are off by default'),
          ),
          ListTile(
            leading: Icon(Icons.lock_reset),
            title: Text('Recovery Backup'),
            subtitle: Text('Passphrase protected for reinstall/another device'),
          ),
          ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Appearance & display'),
          ),
        ],
      ),
    );
  }
}
;
    }
    return '£';
  }

  Future<void> _continueSecurity() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_useLock) {
        final value = _pin.text.trim();
        final existingCanRemain =
            widget.store.pinEnabled && value.isEmpty && await SecureAuth.readVerifier() != null;
        if (!existingCanRemain) {
          if (value != _pinConfirm.text.trim() ||
              (value.length != 4 && value.length != 6) ||
              !RegExp(r'^\d+$').hasMatch(value)) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Choose a matching 4 or 6 digit PIN.'),
                ),
              );
            }
            return;
          }
          final salt = PinSecurity.newSalt();
          final hash = await PinSecurity.hashPin(value, salt);
          await SecureAuth.saveVerifier(
            hash,
            salt,
            PinSecurity.currentAlgorithm,
          );
          widget.store.setPinEnabled();
        }
        await SecureAuth.setBiometricEnabled(
          _biometricSupported && _useBiometrics,
        );
        widget.store.setLockTimeoutSeconds(0);
      } else {
        await SecureAuth.clearVerifier();
        await SecureAuth.setBiometricEnabled(false);
        widget.store.clearPin();
      }

      widget.store.setScreenPrivacyEnabled(_screenPrivacy);
      await ScreenPrivacy.setSecure(_screenPrivacy);
      if (mounted) setState(() => _step = 2);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _continueLocale() {
    widget.store.setRegion(_region);
    final currency =
        _currencyChoice == 'device' ? _deviceCurrency() : _currencyChoice;
    widget.store.setCurrencySymbol(currency);
    setState(() => _step = 3);
  }

  Future<void> _saveOpeningAndStartTutorial({required bool saveBalance}) async {
    if (saveBalance) {
      final value = double.tryParse(_openingBalance.text.trim());
      if (value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid opening balance.')),
        );
        return;
      }
      widget.store.addAnchor(
        BalanceAnchor(
          date: DateTime(
            _openingDate.year,
            _openingDate.month,
            _openingDate.day,
          ),
          totalCents: (value * 100).round(),
          note: 'Opening balance',
        ),
      );
      widget.store.refreshFinancialSnapshot();
    }

    if (!mounted) return;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const TutorialFlow(),
      ),
    );
    if (completed == true && mounted) {
      widget.store.setOnboardingComplete(true);
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_step) {
      0 => 'Welcome to Money Calendar',
      1 => 'Protect your money plan',
      2 => 'Set your region and currency',
      _ => 'Add an opening balance',
    };
    final subtitle = switch (_step) {
      0 => 'Private, offline-first planning for the money you have and the money coming next.',
      1 => 'Security is optional. If you use biometrics, your PIN always remains the fallback.',
      2 => 'Region controls UK bank-holiday working-day rules. No GPS permission is used.',
      _ => 'You can start with a real balance now or set it up later.',
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Money Calendar 0.01'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                LinearProgressIndicator(value: (_step + 1) / 4),
                const SizedBox(height: 24),
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const SizedBox(height: 8),
                Text(subtitle),
                const SizedBox(height: 24),
                if (_step == 0) _welcomeCard(),
                if (_step == 1) _securityCard(),
                if (_step == 2) _localeCard(),
                if (_step == 3) _openingCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _welcomeCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.shield_outlined, size: 36),
              title: Text('Your financial data stays on this device'),
              subtitle: Text(
                'No account, advertising, analytics, telemetry or hidden cloud database.',
              ),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.calendar_month_outlined),
              title: Text('Plan from real balances'),
              subtitle: Text(
                'Calendar days show their end-of-day balance after scheduled money in, money out and debt payments.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Start setup'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _securityCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use app lock'),
              subtitle: const Text(
                'Lock immediately when Money Calendar leaves the foreground.',
              ),
              value: _useLock,
              onChanged: (value) => setState(() {
                _useLock = value;
                if (!value) _useBiometrics = false;
              }),
            ),
            if (_useLock) ...[
              TextField(
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: '4 or 6 digit PIN'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _pinConfirm,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Confirm PIN'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use biometrics'),
                subtitle: Text(
                  _biometricSupported
                      ? 'Fingerprint/face can unlock the app; the PIN remains available.'
                      : 'Biometric unlock is not available on this device.',
                ),
                value: _biometricSupported && _useBiometrics,
                onChanged: _biometricSupported
                    ? (value) => setState(() => _useBiometrics = value)
                    : null,
              ),
            ],
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Screen privacy'),
              subtitle: const Text(
                'Block screenshots and obscure recent-app previews on Android.',
              ),
              value: _screenPrivacy,
              onChanged: (value) => setState(() => _screenPrivacy = value),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _continueSecurity,
                child: Text(_busy ? 'Saving…' : 'Continue'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step = 0),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _localeCard() {
    final deviceCurrency = _deviceCurrency();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              value: _region,
              decoration: const InputDecoration(
                labelText: 'UK region / bank holidays',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'england_wales',
                  child: Text('England & Wales'),
                ),
                DropdownMenuItem(
                  value: 'scotland',
                  child: Text('Scotland'),
                ),
                DropdownMenuItem(
                  value: 'northern_ireland',
                  child: Text('Northern Ireland'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _region = value);
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _currencyChoice,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                DropdownMenuItem(
                  value: 'device',
                  child: Text('Use device region ($deviceCurrency)'),
                ),
                const DropdownMenuItem(value: '£', child: Text('GBP (£)')),
                const DropdownMenuItem(value: '€', child: Text('Euro (€)')),
                const DropdownMenuItem(value: '$', child: Text('Dollar ($)')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _currencyChoice = value);
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _continueLocale,
                child: const Text('Continue'),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _openingCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _openingBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: 'Opening balance ${widget.store.currencySymbol}',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final chosen = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                  initialDate: _openingDate,
                );
                if (chosen != null) setState(() => _openingDate = chosen);
              },
              icon: const Icon(Icons.calendar_today),
              label: Text(
                'Effective date: ${_openingDate.day.toString().padLeft(2,'0')}/'
                '${_openingDate.month.toString().padLeft(2,'0')}/${_openingDate.year}',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: true),
              child: const Text('Save balance & continue'),
            ),
            TextButton(
              onPressed: () => _saveOpeningAndStartTutorial(saveBalance: false),
              child: const Text('Set up later'),
            ),
            TextButton(
              onPressed: () => setState(() => _step = 2),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }
}

class TutorialFlow extends StatefulWidget {
  const TutorialFlow({super.key});

  @override
  State<TutorialFlow> createState() => _TutorialFlowState();
}

class _TutorialFlowState extends State<TutorialFlow> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _calendarBreakdown = false;
  bool _recurringExpanded = false;
  bool _debtExpanded = false;

  static const int _pageCount = 6;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int page) {
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _finish() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('How Money Calendar works'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text('Skip tutorial'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_page + 1) / _pageCount),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (value) => setState(() => _page = value),
                children: [
                  _tutorialPage(
                    icon: Icons.calendar_month,
                    title: 'Calendar',
                    subtitle:
                        'Every visible day shows its end-of-day available-cash balance.',
                    child: _calendarDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.show_chart,
                    title: 'Forecast & Activity',
                    subtitle:
                        'Forecast looks ahead using the same rules as Calendar. Activity explains what was entered or recorded.',
                    child: _forecastDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.repeat,
                    title: 'Recurring',
                    subtitle:
                        'Schedule income and bills once. Working-day rules decide where dates land.',
                    child: _recurringDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.account_balance_wallet,
                    title: 'Accounts & Balance',
                    subtitle:
                        'Balance checks reset the Calendar from a real confirmed available-cash figure.',
                    child: _balanceDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.payments,
                    title: 'Debts',
                    subtitle:
                        'Recorded payments reduce debt; future payments remain projections and the final one is capped.',
                    child: _debtDemo(),
                  ),
                  _tutorialPage(
                    icon: Icons.settings,
                    title: 'Settings & backups',
                    subtitle:
                        'Security, appearance, recovery backups and optional automatic safety backups live here.',
                    child: _settingsDemo(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                children: [
                  if (_page > 0)
                    OutlinedButton(
                      onPressed: () => _go(_page - 1),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed:
                        _page == _pageCount - 1 ? _finish : () => _go(_page + 1),
                    child: Text(
                      _page == _pageCount - 1 ? 'Finish' : 'Next',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tutorialPage({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            avatar: const Icon(Icons.science_outlined, size: 16),
            label: const Text('DEMO • not saved'),
          ),
        ),
        const SizedBox(height: 10),
        Icon(icon, size: 44),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
              ),
        ),
        const SizedBox(height: 6),
        Text(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 18),
        child,
      ],
    );
  }

  Widget _calendarDemo() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Opening balance'),
              trailing: Text('£1,320.00'),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in const [
                  ('Mon 14', '£1,268'),
                  ('Tue 15', '£1,150'),
                  ('Wed 16', '£2,040'),
                  ('Thu 17', '£1,998'),
                ])
                  InkWell(
                    onTap: () => setState(
                      () => _calendarBreakdown = !_calendarBreakdown,
                    ),
                    child: Container(
                      width: 112,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(item.$1),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(5),
                            color: Theme.of(context).colorScheme.primary,
                            child: Text(
                              'EOD ${item.$2}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_calendarBreakdown) ...[
              const Divider(height: 24),
              const ListTile(
                dense: true,
                title: Text('Starting balance'),
                trailing: Text('£1,150.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Salary'),
                trailing: Text('+£950.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('Energy'),
                trailing: Text('-£60.00'),
              ),
              const ListTile(
                dense: true,
                title: Text('End-of-day balance'),
                trailing: Text('£2,040.00'),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Tap a demo day to see how its total is reached.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _forecastDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.trending_up),
            title: Text('3 month projected closing balance'),
            trailing: Text('£2,410.00'),
          ),
          ListTile(
            leading: Icon(Icons.south_west),
            title: Text('Expected money in'),
            trailing: Text('£7,350.00'),
          ),
          ListTile(
            leading: Icon(Icons.north_east),
            title: Text('Expected money out'),
            trailing: Text('£6,260.00'),
          ),
          Divider(),
          ListTile(
            leading: Icon(Icons.history),
            title: Text('Activity'),
            subtitle: Text(
              'Search recorded and planned items without counting balance corrections as spending.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _recurringDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.account_balance),
            title: Text('Salary'),
            subtitle: Text('Monthly • previous working day'),
            trailing: Text('+£2,450'),
          ),
          const ListTile(
            leading: Icon(Icons.home),
            title: Text('Mortgage'),
            subtitle: Text('Monthly • next working day'),
            trailing: Text('-£825'),
          ),
          ExpansionTile(
            initiallyExpanded: _recurringExpanded,
            onExpansionChanged: (value) =>
                setState(() => _recurringExpanded = value),
            title: const Text('Every 4 weeks'),
            subtitle: const Text('Always exactly 28 days from a known date'),
            children: const [
              ListTile(title: Text('Known payment date • 18 Sep')),
              ListTile(title: Text('Next • 16 Oct')),
              ListTile(title: Text('Then • 13 Nov')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _balanceDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.account_balance_wallet_outlined),
            title: Text('Current account'),
            trailing: Text('£1,482.20'),
          ),
          ListTile(
            leading: Icon(Icons.savings_outlined),
            title: Text('Savings'),
            trailing: Text('£2,100.00'),
          ),
          ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card • liability'),
            trailing: Text('£760.00 owed'),
          ),
          Divider(),
          ListTile(
            title: Text('Available cash used by Calendar'),
            trailing: Text('£3,582.20'),
          ),
        ],
      ),
    );
  }

  Widget _debtDemo() {
    return Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.credit_card),
            title: Text('Credit card'),
            subtitle: Text('Current amount owed'),
            trailing: Text('£760.00'),
          ),
          const LinearProgressIndicator(value: .55),
          ExpansionTile(
            initiallyExpanded: _debtExpanded,
            onExpansionChanged: (value) =>
                setState(() => _debtExpanded = value),
            title: const Text('Future payment schedule'),
            children: const [
              ListTile(title: Text('01 Oct'), trailing: Text('£180.00')),
              ListTile(title: Text('01 Nov'), trailing: Text('£180.00')),
              ListTile(
                title: Text('Final payment'),
                trailing: Text('£40.00 • capped'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsDemo() {
    return Card(
      child: Column(
        children: const [
          ListTile(
            leading: Icon(Icons.security_outlined),
            title: Text('Security & privacy'),
          ),
          ListTile(
            leading: Icon(Icons.backup_outlined),
            title: Text('Backup & sync'),
            subtitle: Text('Automatic safety backups are off by default'),
          ),
          ListTile(
            leading: Icon(Icons.lock_reset),
            title: Text('Recovery Backup'),
            subtitle: Text('Passphrase protected for reinstall/another device'),
          ),
          ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Appearance & display'),
          ),
        ],
      ),
    );
  }
}
