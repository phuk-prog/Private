part of '../../main.dart';

ReminderOptions _reminderOptions(LocalDatabase store) {
  bool on(String name, {bool fallback = false}) {
    final value = store.option('reminders.$name');
    return value == null ? fallback : value == '1';
  }

  int number(String name, int fallback, int max) =>
      (int.tryParse(store.option('reminders.$name') ?? '') ?? fallback)
          .clamp(0, max)
          .toInt();
  return ReminderOptions(
    bills: on('bills'),
    shortAccounts: on('short'),
    moneyIn: on('income'),
    daysBefore: number('days', 1, 7),
    hour: number('hour', 9, 23),
    minute: number('minute', 0, 59),
    showDetails: on('details', fallback: true),
  );
}

bool _phoneCalendarOn(LocalDatabase store) =>
    store.option('phone_calendar') == '1';

/// Works out and sends the current reminders and calendar entries.
Future<bool> _updatePhone(LocalDatabase store) async {
  final options = _reminderOptions(store);
  final calendar = _phoneCalendarOn(store);
  final now = DateTime.now();
  final today = day(now);
  final calendarEnd = DateTime(today.year + 1, today.month + 1, 0);
  final holidays = holidaysForRange(
    DateTime(today.year, today.month - 1, 1),
    calendarEnd,
    store.region,
    store.holidays(),
  );
  final inputs = _allInputs(store);
  var ok = true;

  if (options.any) {
    final end = addCalendarDays(today, reminderHorizonDays);
    final reminders = planReminders(
      options: options,
      bills: buildBills(
        inputs: _allInputs(store, ticks: false),
        ticks: store.billTicks(),
        manual: store.manualPayments(),
        today: today,
        from: today,
        to: end,
        holidays: holidays,
      ),
      income: [
        for (final e in generateEvents(
          recurring: inputs.recurring,
          oneOffs: inputs.oneOffs,
          debts: const [],
          holidays: holidays,
          start: today,
          end: end,
          debtAsOf: today,
        ))
          if (e.amountCents > 0) e,
      ],
      outlooks: _accountOutlooks(store),
      now: now,
      money: _shortMoney,
      dateText: _shortDay,
    );
    ok = await PhoneLink.setReminders(reminders);
  } else {
    await PhoneLink.setReminders(const []);
  }

  if (calendar) {
    final accounts = <String, int?>{
      for (final r in inputs.recurring) 'recurring:${r.id}': r.accountId,
      for (final t in inputs.oneOffs) 'one_off:${t.id}': t.accountId,
      for (final d in inputs.debts) 'debt:${d.id}': d.paymentAccountId,
    };
    final entries = calendarEntries(
      events: generateEvents(
        recurring: inputs.recurring,
        oneOffs: inputs.oneOffs,
        debts: inputs.debts,
        paymentOccurrences: inputs.occurrences,
        holidays: holidays,
        start: DateTime(today.year, today.month, 1),
        end: calendarEnd,
        debtAsOf: today,
      ),
      showAmounts: store.option('phone_calendar.amounts') != '0',
      money: _shortMoney,
      accountLabel: (e) {
        final kind = e.kind.startsWith('debt')
            ? 'debt'
            : e.kind == 'one_off'
            ? 'one_off'
            : 'recurring';
        return _accountLabel(store, accounts['$kind:${e.sourceId}']);
      },
    );
    ok = await PhoneLink.setCalendar(entries) && ok;
  }
  return ok;
}

class _ReminderSettings extends StatefulWidget {
  final LocalDatabase store;
  const _ReminderSettings({required this.store});

  @override
  State<_ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<_ReminderSettings> {
  bool _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _set(String name, String value) => widget.store.setOption(name, value);

  Future<void> _toggleReminder(String name, bool on) => _run(() async {
    if (on && !await PhoneLink.askForNotifications()) {
      _say('Allow notifications for Money Calendar in your phone settings.');
      return;
    }
    _set('reminders.$name', on ? '1' : '0');
    if (!await _updatePhone(widget.store) && on) {
      _set('reminders.$name', '0');
      _say('Reminders could not be set on this phone.');
    }
  });

  Future<void> _change(String name, String value) => _run(() async {
    _set(name, value);
    await _updatePhone(widget.store);
  });

  Future<void> _toggleCalendar(bool on) => _run(() async {
    if (on) {
      if (!await PhoneLink.askForCalendar()) {
        _say('Allow calendar access for Money Calendar in phone settings.');
        return;
      }
      _set('phone_calendar', '1');
      if (await _updatePhone(widget.store)) {
        _say('Your bills are now in your phone calendar.');
      } else {
        _set('phone_calendar', '0');
        _say('The phone calendar could not be updated.');
      }
      return;
    }
    if (await PhoneLink.removeCalendar()) {
      _set('phone_calendar', '0');
      _say('Removed from your phone calendar.');
    } else {
      _say(
        'The entries could not be removed. Allow calendar access and try again.',
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final options = _reminderOptions(widget.store);
    final calendar = _phoneCalendarOn(widget.store);
    final time = TimeOfDay(hour: options.hour, minute: options.minute);
    final heading = Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800);
    Widget toggle(
      String title,
      String detail,
      bool value,
      ValueChanged<bool> onChanged,
    ) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(detail),
      value: value,
      onChanged: _busy ? null : onChanged,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Reminders', style: heading),
        toggle(
          'Bills due',
          'A notification before each bill goes out',
          options.bills,
          (v) => _toggleReminder('bills', v),
        ),
        toggle(
          'Account running short',
          'A warning when an account cannot cover its bills',
          options.shortAccounts,
          (v) => _toggleReminder('short', v),
        ),
        toggle(
          'Money coming in',
          'A notification on the day it is due',
          options.moneyIn,
          (v) => _toggleReminder('income', v),
        ),
        if (options.any) ...[
          const SizedBox(height: 8),
          if (options.bills)
            DropdownButtonFormField<int>(
              value: const [0, 1, 2, 3, 7].contains(options.daysBefore)
                  ? options.daysBefore
                  : 1,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Remind me'),
              items: const [
                DropdownMenuItem(value: 0, child: Text('On the day')),
                DropdownMenuItem(value: 1, child: Text('The day before')),
                DropdownMenuItem(value: 2, child: Text('2 days before')),
                DropdownMenuItem(value: 3, child: Text('3 days before')),
                DropdownMenuItem(value: 7, child: Text('A week before')),
              ],
              onChanged: _busy ? null : (v) => _change('reminders.days', '$v'),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Time'),
            subtitle: Text('About ${time.format(context)}'),
            trailing: const Icon(Icons.schedule_rounded),
            onTap: _busy
                ? null
                : () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: time,
                    );
                    if (picked == null) return;
                    _set('reminders.hour', '${picked.hour}');
                    await _change('reminders.minute', '${picked.minute}');
                  },
          ),
          toggle(
            'Show names and amounts',
            'They stay hidden on the lock screen either way',
            options.showDetails,
            (v) => _change('reminders.details', v ? '1' : '0'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      if (!await PhoneLink.testReminder()) {
                        _say('Notifications are blocked in phone settings.');
                      }
                    }),
              child: const Text('Send a test reminder'),
            ),
          ),
        ],
        const SizedBox(height: 28),
        Text('Phone calendar', style: heading),
        toggle(
          'Show bills in my phone calendar',
          'Adds a separate calendar called Money Calendar, with money in and '
              'out for the next year',
          calendar,
          _toggleCalendar,
        ),
        if (calendar) ...[
          toggle(
            'Include amounts',
            'Turn off to show names only',
            widget.store.option('phone_calendar.amounts') != '0',
            (v) => _change('phone_calendar.amounts', v ? '1' : '0'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      _say(
                        await _updatePhone(widget.store)
                            ? 'Phone calendar updated.'
                            : 'The phone calendar could not be updated.',
                      );
                    }),
              child: const Text('Update now'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        const Text(
          'It updates whenever you change something here. The entries stay on '
          'this phone, but other apps you allow to read your calendar can see '
          'them. Your balances are never included.',
        ),
      ],
    );
  }
}
