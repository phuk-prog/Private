import 'package:flutter/widgets.dart';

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
