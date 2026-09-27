import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class StartupBreadcrumbState {
  final bool inProgress;
  final int consecutiveFailures;
  final String? currentPhase;
  final String? lastFailurePhase;
  final DateTime? lastAttemptAt;
  final DateTime? lastSuccessAt;

  const StartupBreadcrumbState({
    required this.inProgress,
    required this.consecutiveFailures,
    required this.currentPhase,
    required this.lastFailurePhase,
    required this.lastAttemptAt,
    required this.lastSuccessAt,
  });

  bool get recoveryRecommended=>consecutiveFailures>=2;

  static const empty=StartupBreadcrumbState(
    inProgress:false,
    consecutiveFailures:0,
    currentPhase:null,
    lastFailurePhase:null,
    lastAttemptAt:null,
    lastSuccessAt:null,
  );
}

String _safeStartupPhase(String value){
  final normalized=value.trim().toLowerCase();
  if(RegExp(r'^[a-z0-9_]{1,48}$').hasMatch(normalized)){
    return normalized;
  }
  return 'unknown';
}

class StartupBreadcrumbStore {
  final String path;

  const StartupBreadcrumbStore(this.path);

  Future<StartupBreadcrumbState> read() async {
    final file=File(path);
    if(!await file.exists())return StartupBreadcrumbState.empty;
    try{
      final decoded=jsonDecode(await file.readAsString());
      if(decoded is! Map)return StartupBreadcrumbState.empty;
      final json=Map<String,Object?>.from(decoded);
      DateTime? date(String key){
        final raw=json[key];
        return raw is String?DateTime.tryParse(raw)?.toUtc():null;
      }
      return StartupBreadcrumbState(
        inProgress:json['in_progress']==true,
        consecutiveFailures:
            ((json['consecutive_failures'] as num?)?.toInt()??0)
                .clamp(0,1000)
                .toInt(),
        currentPhase:json['current_phase'] as String?,
        lastFailurePhase:json['last_failure_phase'] as String?,
        lastAttemptAt:date('last_attempt_at'),
        lastSuccessAt:date('last_success_at'),
      );
    }catch(_){
      return StartupBreadcrumbState.empty;
    }
  }

  Future<void> _write(StartupBreadcrumbState state) async {
    final file=File(path);
    await file.parent.create(recursive:true);
    final json=<String,Object?>{
      'version':1,
      'in_progress':state.inProgress,
      'consecutive_failures':state.consecutiveFailures,
      'current_phase':state.currentPhase,
      'last_failure_phase':state.lastFailurePhase,
      'last_attempt_at':state.lastAttemptAt?.toUtc().toIso8601String(),
      'last_success_at':state.lastSuccessAt?.toUtc().toIso8601String(),
    };
    await file.writeAsString(jsonEncode(json),flush:true);
  }

  Future<StartupBreadcrumbState> beginAttempt({DateTime? now}) async {
    final current=await read();
    final failures=current.consecutiveFailures+(current.inProgress?1:0);
    final next=StartupBreadcrumbState(
      inProgress:true,
      consecutiveFailures:failures,
      currentPhase:'startup_begin',
      lastFailurePhase:current.inProgress
          ?current.currentPhase??current.lastFailurePhase
          :current.lastFailurePhase,
      lastAttemptAt:(now??DateTime.now()).toUtc(),
      lastSuccessAt:current.lastSuccessAt,
    );
    await _write(next);
    return next;
  }

  Future<void> markPhase(String phase) async {
    final current=await read();
    await _write(StartupBreadcrumbState(
      inProgress:current.inProgress,
      consecutiveFailures:current.consecutiveFailures,
      currentPhase:_safeStartupPhase(phase),
      lastFailurePhase:current.lastFailurePhase,
      lastAttemptAt:current.lastAttemptAt,
      lastSuccessAt:current.lastSuccessAt,
    ));
  }

  Future<StartupBreadcrumbState> recordFailure(
    String phase, {
    DateTime? now,
  }) async {
    final current=await read();
    final next=StartupBreadcrumbState(
      inProgress:false,
      consecutiveFailures:current.consecutiveFailures+1,
      currentPhase:null,
      lastFailurePhase:_safeStartupPhase(phase),
      lastAttemptAt:current.lastAttemptAt??(now??DateTime.now()).toUtc(),
      lastSuccessAt:current.lastSuccessAt,
    );
    await _write(next);
    return next;
  }

  Future<void> suspendAttempt() async {
    final current=await read();
    if(!current.inProgress)return;
    await _write(StartupBreadcrumbState(
      inProgress:false,
      consecutiveFailures:current.consecutiveFailures,
      currentPhase:null,
      lastFailurePhase:current.lastFailurePhase,
      lastAttemptAt:current.lastAttemptAt,
      lastSuccessAt:current.lastSuccessAt,
    ));
  }

  Future<void> markSuccess({DateTime? now}) async {
    final current=await read();
    await _write(StartupBreadcrumbState(
      inProgress:false,
      consecutiveFailures:0,
      currentPhase:null,
      lastFailurePhase:null,
      lastAttemptAt:current.lastAttemptAt,
      lastSuccessAt:(now??DateTime.now()).toUtc(),
    ));
  }
}

class StartupBreadcrumbs {
  static Future<StartupBreadcrumbStore> _store() async {
    final dir=await getApplicationSupportDirectory();
    return StartupBreadcrumbStore(
      '${dir.path}${Platform.pathSeparator}startup_state.json',
    );
  }

  static Future<StartupBreadcrumbState> beginAttempt({DateTime? now}) async =>
      (await _store()).beginAttempt(now:now);

  static Future<void> markPhase(String phase) async =>
      (await _store()).markPhase(phase);

  static Future<StartupBreadcrumbState> recordFailure(
    String phase, {
    DateTime? now,
  }) async =>(await _store()).recordFailure(phase,now:now);

  static Future<void> suspendAttempt() async =>
      (await _store()).suspendAttempt();

  static Future<void> markSuccess({DateTime? now}) async =>
      (await _store()).markSuccess(now:now);
}
