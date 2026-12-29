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
    balance: on('balance'),
    daysBefore: number('days', 1, 7),
    hour: number('hour', 9, 23),
    minute: number('minute', 0, 59),
    showDetails: on('details', fallback: true),
  );
}

bool _phoneCalendarOn(LocalDatabase store) =>
    store.option('phone_calendar') == '1';

/// The shared calendar bills go in, or null for one only on this phone.
PhoneCalendarTarget? _calendarTarget(LocalDatabase store) {
  try {
    return PhoneCalendarTarget.from(
      jsonDecode(store.option('phone_calendar.target') ?? 'null'),
    );
  } on FormatException {
    return null;
  }
}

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
      lastBalanceCheck: store.anchors().isEmpty
          ? null
          : addCalendarDays(today, -_balanceAge(store)),
    );
    ok = await PhoneLink.setReminders(reminders);
  } else {
    await PhoneLink.setReminders(const []);
  }

  if (calendar) {
    final from = DateTime(today.year, today.month, 1);
    final sent = await PhoneLink.setCalendar(
      calendarEntries(
        generateEvents(
          recurring: inputs.recurring,
          oneOffs: inputs.oneOffs,
          debts: inputs.debts,
          paymentOccurrences: inputs.occurrences,
          holidays: holidays,
          start: from,
          end: calendarEnd,
          debtAsOf: today,
        ),
      ),
      from: from,
      target: _calendarTarget(store),
    );
    store.setOption('phone_calendar.failed', sent ? '0' : '1');
    ok = sent && ok;
  }
  return ok;
}

class _RemindersPage extends StatefulWidget {
  final _Hub hub;
  const _RemindersPage({required this.hub});

  @override
  State<_RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<_RemindersPage> {
  bool _busy = false;

  LocalDatabase get store => widget.hub.store;

  void _tell(String text) {
    if (mounted) _say(context, text);
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.hub.changed();
      }
    }
  }

  void _set(String name, String value) => store.setOption(name, value);

  Future<void> _toggleReminder(String name, bool on) => _run(() async {
    if (on && !await PhoneLink.askForNotifications()) {
      _tell('Allow notifications for BudgetMate in your phone settings.');
      return;
    }
    _set('reminders.$name', on ? '1' : '0');
    if (!await _updatePhone(store) && on) {
      _set('reminders.$name', '0');
      _tell('Reminders could not be set on this phone.');
    }
  });

  Future<void> _change(String name, String value) => _run(() async {
    _set(name, value);
    await _updatePhone(store);
  });

  Future<void> _toggleCalendar(bool on) async {
    if (on) return _chooseCalendar();
    await _run(() async {
      if (await PhoneLink.removeCalendar()) {
        _set('phone_calendar', '0');
        _tell('Your bills have been taken out of the calendar.');
      } else {
        _tell(
          'The entries could not be removed. Allow calendar access and try '
          'again.',
        );
      }
    });
  }

  /// Asks where bills should go, then puts them there.
  Future<void> _chooseCalendar() => _run(() async {
    if (!await PhoneLink.askForCalendar()) {
      _tell('Allow calendar access for BudgetMate in phone settings.');
      return;
    }
    final found = await PhoneLink.calendars();
    if (!mounted) return;
    final names = [for (final c in found) c.name];
    final wasOn = _phoneCalendarOn(store);
    final current = _calendarTarget(store);
    final picked = await _choose<int>(
      context,
      title: 'Which calendar?',
      options: {
        for (final (i, c) in found.indexed)
          i: c.name == c.account || names.where((n) => n == c.name).length == 1
              ? c.name
              : '${c.name} (${c.account})',
        -1: 'Only on this phone',
      },
      selected: !wasOn
          ? -2
          : current == null
          ? -1
          : found.indexWhere(current.sameAs),
    );
    if (picked == null || !mounted) return;
    final target = picked.value < 0 ? null : found[picked.value];
    if (target != null && !target.sameAs(wasOn ? current : null)) {
      final sure = await _confirm(
        context,
        title: 'Put your bills in ${target.name}?',
        message:
            'Everyone who can see this calendar will see the name and date of '
            'each payment, such as “Out: Rent”. Amounts are never included.\n\n'
            'Google, or whoever provides it, will hold a copy. Only turn this '
            'on from one phone.',
        action: 'Add my bills',
      );
      if (!sure || !mounted) return;
    }
    final before = store.option('phone_calendar.target') ?? 'null';
    _set('phone_calendar.target', jsonEncode(target?.toMap()));
    _set('phone_calendar', '1');
    if (await _updatePhone(store)) {
      _tell(
        target == null
            ? 'Your bills are now in your phone calendar.'
            : 'Your bills are now in ${target.name}.',
      );
    } else if (store.option('phone_calendar.failed') == '1') {
      // The last choice is put back, and tried again with the next change.
      _set('phone_calendar.target', before);
      if (!wasOn) _set('phone_calendar', '0');
      _set('phone_calendar.failed', wasOn ? '1' : '0');
      _tell('That calendar could not be updated.');
    }
  });

  static const _days = {
    0: 'On the day',
    1: 'The day before',
    2: '2 days before',
    3: '3 days before',
    7: 'A week before',
  };

  @override
  Widget build(BuildContext context) {
    final options = _reminderOptions(store);
    final calendar = _phoneCalendarOn(store);
    final time = TimeOfDay(hour: options.hour, minute: options.minute);
    ValueChanged<bool>? unlessBusy(ValueChanged<bool> action) =>
        _busy ? null : action;
    return _Page(
      title: 'Reminders and calendar',
      children: [
        _RowsCard([
          _SwitchRow(
            'Bills due',
            'A notification before each bill goes out',
            options.bills,
            unlessBusy((v) => _toggleReminder('bills', v)),
          ),
          _SwitchRow(
            'Account running short',
            'A warning when an account cannot cover its bills',
            options.shortAccounts,
            unlessBusy((v) => _toggleReminder('short', v)),
          ),
          _SwitchRow(
            'Money coming in',
            'A notification on the day it is due',
            options.moneyIn,
            unlessBusy((v) => _toggleReminder('income', v)),
          ),
          _SwitchRow(
            'Weekly balance check',
            'A nudge a week after you last checked',
            options.balance,
            unlessBusy((v) => _toggleReminder('balance', v)),
          ),
        ]),
        if (options.any) ...[
          _RowsCard([
            if (options.bills)
              _ChoiceRow(
                'Remind me',
                _days[options.daysBefore] ??
                    '${options.daysBefore} days before',
                _busy
                    ? null
                    : () async {
                        final picked = await _choose<int>(
                          context,
                          title: 'Remind me',
                          options: _days,
                          selected: options.daysBefore,
                        );
                        if (picked == null || !mounted) return;
                        await _change('reminders.days', '${picked.value}');
                      },
              ),
            _ChoiceRow(
              'About what time',
              time.format(context),
              _busy
                  ? null
                  : () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (picked == null || !mounted) return;
                      _set('reminders.hour', '${picked.hour}');
                      await _change('reminders.minute', '${picked.minute}');
                    },
            ),
            _SwitchRow(
              'Show names and amounts',
              'They stay hidden on the lock screen either way',
              options.showDetails,
              unlessBusy((v) => _change('reminders.details', v ? '1' : '0')),
            ),
          ]),
          _SoftButton(
            'Send a test reminder',
            _busy
                ? null
                : () => _run(() async {
                    if (!await PhoneLink.testReminder()) {
                      _tell('Notifications are blocked in phone settings.');
                    }
                  }),
          ),
        ],
        const _Heading('Calendar'),
        _RowsCard([
          _SwitchRow(
            'Show bills in my calendar',
            'Names only, for the next year',
            calendar,
            unlessBusy(_toggleCalendar),
          ),
          if (calendar)
            _ChoiceRow(
              'Which calendar',
              _calendarTarget(store)?.name ?? 'Only on this phone',
              _busy ? null : _chooseCalendar,
              error: store.option('phone_calendar.failed') == '1'
                  ? 'This calendar could not be updated. Check calendar access, '
                        'or choose it again.'
                  : null,
            ),
        ]),
        if (calendar)
          _SoftButton(
            'Update now',
            _busy
                ? null
                : () => _run(() async {
                    _tell(
                      await _updatePhone(store)
                          ? 'Calendar updated.'
                          : 'The calendar could not be updated.',
                    );
                  }),
          ),
        const _Note(
          'It updates whenever you change something here. Changing an entry in '
          'your calendar does not change BudgetMate. Other apps you allow to '
          'read your calendar can see the names.',
        ),
      ],
    );
  }
}
