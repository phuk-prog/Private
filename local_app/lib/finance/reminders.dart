import '../engine.dart';
import '../models.dart';
import 'account_outlook.dart';
import 'bill_list.dart';

class ReminderOptions {
  final bool bills;
  final bool shortAccounts;
  final bool moneyIn;

  /// A nudge a week after the last balance check.
  final bool balance;
  final int daysBefore;
  final int hour;
  final int minute;

  /// Whether names and amounts may appear in the notification.
  final bool showDetails;
  const ReminderOptions({
    this.bills = false,
    this.shortAccounts = false,
    this.moneyIn = false,
    this.balance = false,
    this.daysBefore = 1,
    this.hour = 9,
    this.minute = 0,
    this.showDetails = true,
  });

  bool get any => bills || shortAccounts || moneyIn || balance;
}

class PlannedReminder {
  final DateTime at;
  final String title;
  final String body;
  const PlannedReminder(this.at, this.title, this.body);

  String get _localTime {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}T'
        '${two(at.hour)}:${two(at.minute)}';
  }

  /// Local clock time rather than a fixed instant, so 9:00 stays 9:00 when the
  /// clocks change or the phone changes time zone.
  Map<String, Object?> toMap() => {
    'at': _localTime,
    'title': title,
    'body': body,
  };
}

/// How far ahead reminders are planned each time the app is opened.
const int reminderHorizonDays = 60;

/// How old a balance check gets before the app asks for a new one.
const int balanceCheckDays = 7;

String _when(int days) => switch (days) {
  0 => 'today',
  1 => 'tomorrow',
  _ => 'in $days days',
};

List<PlannedReminder> planReminders({
  required ReminderOptions options,
  required List<BillItem> bills,
  required List<MoneyEvent> income,
  required List<AccountOutlook> outlooks,
  required DateTime now,
  required String Function(int cents) money,
  required String Function(DateTime date) dateText,
  DateTime? lastBalanceCheck,
}) {
  final out = <PlannedReminder>[];
  DateTime at(DateTime date) =>
      DateTime(date.year, date.month, date.day, options.hour, options.minute);
  void add(DateTime date, String title, String detail) {
    final time = at(date);
    if (!time.isAfter(now)) return;
    out.add(PlannedReminder(time, title, options.showDetails ? detail : ''));
  }

  if (options.bills) {
    final byDay = <DateTime, List<BillItem>>{};
    for (final b in bills) {
      // A debt payment records itself first thing on the day. That should not
      // stop a reminder for later the same day.
      final justRecorded =
          b.kind == 'debt' && !b.isMoved && sameDay(b.date, now);
      if (!b.paid || justRecorded) {
        byDay.putIfAbsent(day(b.date), () => []).add(b);
      }
    }
    for (final entry in byDay.entries) {
      final list = entry.value;
      final total = list.fold<int>(0, (sum, b) => sum + b.amountCents.abs());
      final count = '${list.length} ${list.length == 1 ? 'bill' : 'bills'}';
      final due = 'due ${_when(options.daysBefore)}';
      add(
        addCalendarDays(entry.key, -options.daysBefore),
        !options.showDetails
            ? '$count $due'
            : list.length == 1
            ? '${list.single.name} $due'
            : '$count $due, ${money(total)}',
        [
          for (final b in list) '${b.name} ${money(b.amountCents.abs())}',
        ].join(', '),
      );
    }
  }
  if (options.moneyIn) {
    for (final e in income) {
      add(
        day(e.date),
        options.showDetails ? '${e.name} due in today' : 'Money due in today',
        money(e.amountCents),
      );
    }
  }
  if (options.shortAccounts) {
    final moves = suggestMoves(outlooks, now);
    for (final o in outlooks) {
      final date = o.firstShortDate;
      if (!o.isShort || date == null) continue;
      // Three days' warning, or the next reminder time if it is sooner.
      var warn = addCalendarDays(day(date), -3);
      if (!at(warn).isAfter(now)) warn = day(now);
      if (!at(warn).isAfter(now)) warn = addCalendarDays(day(now), 1);
      add(
        warn,
        options.showDetails
            ? '${o.account.label} is running short'
            : 'An account is running short',
        moveAdvice(o, moves, money: money, dateText: dateText),
      );
    }
  }
  if (options.balance && lastBalanceCheck != null) {
    var next = addCalendarDays(day(lastBalanceCheck), balanceCheckDays);
    while (!at(next).isAfter(now)) {
      next = addCalendarDays(next, 1);
    }
    for (var i = 0; i < 4; i++) {
      add(
        addCalendarDays(next, i * balanceCheckDays),
        'Check your balance',
        'Enter what your bank shows to keep your figures right.',
      );
    }
  }
  if (options.any) {
    out.add(
      PlannedReminder(
        at(addCalendarDays(day(now), reminderHorizonDays)),
        'Open BudgetMate',
        'Open the app to keep your reminders coming.',
      ),
    );
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// One all-day calendar entry. Other people may see it, so it holds only the
/// payment's name and whether it is money in or out.
class CalendarEntry {
  final DateTime date;
  final String title;
  final bool moneyIn;
  const CalendarEntry(this.date, this.title, this.moneyIn);

  Map<String, Object?> toMap() => {
    'day': calendarMillis(date),
    'title': title,
    'moneyIn': moneyIn,
  };
}

/// All-day calendar entries are stored at midnight UTC.
int calendarMillis(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;

List<CalendarEntry> calendarEntries(List<MoneyEvent> events) => [
  for (final e in events)
    if (e.kind != 'balance_anchor' && e.amountCents != 0)
      CalendarEntry(
        day(e.date),
        '${e.amountCents > 0 ? 'In' : 'Out'}: ${e.name}',
        e.amountCents > 0,
      ),
];

/// A calendar belonging to an account on this phone, such as a shared Google
/// calendar.
class PhoneCalendarTarget {
  final String account;
  final String owner;
  final String name;
  const PhoneCalendarTarget({
    required this.account,
    required this.owner,
    required this.name,
  });

  static PhoneCalendarTarget? from(Object? value) {
    if (value is! Map) return null;
    final account = value['account'], owner = value['owner'];
    if (account is! String || owner is! String) return null;
    return PhoneCalendarTarget(
      account: account,
      owner: owner,
      name: value['name']?.toString() ?? owner,
    );
  }

  Map<String, String> toMap() => {
    'account': account,
    'owner': owner,
    'name': name,
  };

  bool sameAs(PhoneCalendarTarget? other) =>
      other != null && other.account == account && other.owner == owner;
}
