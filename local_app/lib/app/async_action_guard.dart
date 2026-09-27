import 'package:flutter/foundation.dart';

/// Prevents duplicate async actions while exposing keyed busy state.
///
/// Unrelated actions use different keys and remain independent. Widgets can
/// listen to this guard to disable or relabel the control for a running key.
class AsyncActionGuard extends ChangeNotifier {
  final Set<Object> _running=<Object>{};

  bool isRunning(Object key)=>_running.contains(key);
  bool get hasRunningActions=>_running.isNotEmpty;

  Future<T?> run<T>(
    Object key,
    Future<T> Function() action,
  ) async {
    if(!_running.add(key))return null;
    notifyListeners();
    try{
      return await action();
    }finally{
      _running.remove(key);
      notifyListeners();
    }
  }
}
