import 'dart:isolate';

import 'data/financial_snapshot.dart';
import 'database.dart';

class DatabaseStartupPreparation {
  final FinancialSnapshot financialSnapshot;
  final int schemaVersion;
  final String? workerDebugName;

  const DatabaseStartupPreparation({
    required this.financialSnapshot,
    required this.schemaVersion,
    required this.workerDebugName,
  });
}

class _DatabaseStartupRequest {
  final String path;
  final String? encryptionHexKey;
  final String syncActorId;

  const _DatabaseStartupRequest({
    required this.path,
    required this.encryptionHexKey,
    required this.syncActorId,
  });
}

Future<DatabaseStartupPreparation> _prepareDatabaseOnWorker(
  _DatabaseStartupRequest request,
) async {
  final store=await LocalDatabase.openAtPath(
    request.path,
    encryptionHexKey:request.encryptionHexKey,
    syncActorId:request.syncActorId,
  );
  try{
    return DatabaseStartupPreparation(
      financialSnapshot:store.financialSnapshot,
      schemaVersion:store.schemaVersion,
      workerDebugName:Isolate.current.debugName,
    );
  }finally{
    store.close();
  }
}

/// Performs the expensive first open, migration and complete finance snapshot
/// load away from Flutter's UI isolate. The native SQLite handle never crosses
/// the isolate boundary.
class DatabaseStartupWorker {
  static const String debugName='money-calendar-db-startup';

  static Future<DatabaseStartupPreparation> prepare({
    required String path,
    required String? encryptionHexKey,
    required String syncActorId,
  }) {
    final request=_DatabaseStartupRequest(
      path:path,
      encryptionHexKey:encryptionHexKey,
      syncActorId:syncActorId,
    );
    return Isolate.run(
      ()=>_prepareDatabaseOnWorker(request),
      debugName:debugName,
    );
  }
}
