import 'dart:async';

import 'package:flutter/widgets.dart';

class SensitiveActionContinuationGuard {
  final AppLockController _lock;
  final Set<Completer<bool>> _waiters=<Completer<bool>>{};
  bool _disposed=false;

  SensitiveActionContinuationGuard(this._lock) {
    _lock.addListener(_onLockChanged);
  }

  bool get canContinue =>
      !_disposed && _lock.unlocked && !_lock.privacyHidden;

  Future<bool> waitUntilAvailable({
    required bool Function() originStillValid,
  }) async {
    if (_disposed || !originStillValid()) return false;
    if (canContinue) return true;

    final waiter=Completer<bool>();
    _waiters.add(waiter);
    try {
      final available=await waiter.future;
      return available &&
          !_disposed &&
          originStillValid() &&
          canContinue;
    } finally {
      _waiters.remove(waiter);
    }
  }

  void _onLockChanged() {
    if (!canContinue || _waiters.isEmpty) return;
    final waiters=List<Completer<bool>>.of(_waiters);
    _waiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete(true);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed=true;
    _lock.removeListener(_onLockChanged);
    final waiters=List<Completer<bool>>.of(_waiters);
    _waiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete(false);
    }
  }
}

class AppLockController extends ChangeNotifier with WidgetsBindingObserver {
  AppLockController({
    required bool pinEnabled,
    required int lockTimeoutSeconds,
    required bool screenPrivacyEnabled,
    required bool initiallyUnlocked,
  })  : _pinEnabled = pinEnabled,
        _lockTimeoutSeconds = lockTimeoutSeconds,
        _screenPrivacyEnabled = screenPrivacyEnabled,
        _unlocked = initiallyUnlocked || !pinEnabled;

  bool _pinEnabled;
  int _lockTimeoutSeconds;
  bool _screenPrivacyEnabled;
  bool _unlocked;
  bool _privacyHidden = false;
  bool _wasBackgrounded = false;
  DateTime? _backgroundedAt;
  bool _observing = false;

  bool get unlocked => !_pinEnabled || _unlocked;
  bool get privacyHidden => _privacyHidden;

  void start() {
    if (_observing) return;
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
  }

  void updateConfiguration({
    required bool pinEnabled,
    required int lockTimeoutSeconds,
    required bool screenPrivacyEnabled,
  }) {
    final wasPinEnabled = _pinEnabled;
    _pinEnabled = pinEnabled;
    _lockTimeoutSeconds = lockTimeoutSeconds;
    _screenPrivacyEnabled = screenPrivacyEnabled;
    if (!pinEnabled) {
      _unlocked = true;
    } else if (!wasPinEnabled) {
      _unlocked = false;
    }
    notifyListeners();
  }

  void unlock() {
    if (_unlocked) return;
    _unlocked = true;
    notifyListeners();
  }

  void lock() {
    if (!_pinEnabled || !_unlocked) return;
    _unlocked = false;
    notifyListeners();
  }

  void handleLifecycleState(AppLifecycleState state, DateTime now) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      _backgroundedAt ??= now;
      final hide = _screenPrivacyEnabled;
      final lockNow = _pinEnabled && _lockTimeoutSeconds == 0;
      if (_privacyHidden != hide || (lockNow && _unlocked)) {
        _privacyHidden = hide;
        if (lockNow) _unlocked = false;
        notifyListeners();
      }
      return;
    }

    if (state == AppLifecycleState.detached) {
      if (_pinEnabled) _unlocked = false;
      _privacyHidden = _screenPrivacyEnabled;
      notifyListeners();
      return;
    }

    if (state == AppLifecycleState.resumed) {
      var changed = false;
      if (_privacyHidden) {
        _privacyHidden = false;
        changed = true;
      }
      if (_wasBackgrounded && _pinEnabled && _lockTimeoutSeconds > 0) {
        final elapsed = _backgroundedAt == null
            ? Duration.zero
            : now.difference(_backgroundedAt!);
        if (elapsed.inSeconds >= _lockTimeoutSeconds && _unlocked) {
          _unlocked = false;
          changed = true;
        }
      }
      _wasBackgrounded = false;
      _backgroundedAt = null;
      if (changed) notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    handleLifecycleState(state, DateTime.now());
  }

  @override
  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
