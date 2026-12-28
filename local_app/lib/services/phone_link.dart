import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../finance/reminders.dart';

/// Reminders and calendar entries on this phone. Nothing is sent anywhere.
class PhoneLink {
  static const MethodChannel _channel = MethodChannel('money_calendar/phone');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> _call(String method, [Object? arguments]) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> askForNotifications() => _call('askNotifications');
  static Future<bool> askForCalendar() => _call('askCalendar');

  static Future<bool> setReminders(List<PlannedReminder> reminders) =>
      _call('setReminders', {
        'items': [for (final r in reminders) r.toMap()],
      });

  static Future<bool> testReminder() => _call('testReminder');

  /// Calendars on this phone that can be added to, other than our own.
  static Future<List<PhoneCalendarTarget>> calendars() async {
    if (!supported) return const [];
    try {
      final found = await _channel.invokeMethod<Object>('listCalendars');
      return [
        if (found is List)
          for (final c in found) ?PhoneCalendarTarget.from(c),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Entries before [from] are left as they are. Without a [target] they go in
  /// a calendar that stays on this phone.
  static Future<bool> setCalendar(
    List<CalendarEntry> entries, {
    required DateTime from,
    PhoneCalendarTarget? target,
  }) => _call('setCalendar', {
    if (target != null) ...{'account': target.account, 'owner': target.owner},
    'from': calendarMillis(from),
    'items': [for (final e in entries) e.toMap()],
  });

  /// Whether a widget that shows figures is on the home screen.
  static Future<bool> widgetsInUse() => _call('widgetsInUse');

  static Future<bool> setWidgets(String data) =>
      _call('setWidgets', {'data': data});

  /// Asks the home screen to add 'safe', 'add' or 'coming'.
  static Future<bool> pinWidget(String kind) =>
      _call('pinWidget', {'kind': kind});

  /// What a tapped widget wants: 'home', 'out', 'in', or null.
  static Future<String?> takeOpenRequest() async {
    if (!supported) return null;
    try {
      final request = await _channel.invokeMethod<Object>('takeOpenRequest');
      return request is String ? request : null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> removeCalendar() => _call('removeCalendar');
}
