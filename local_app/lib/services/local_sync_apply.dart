import '../backup_service.dart';
import '../database.dart';
import 'backup_io.dart';
import 'local_sync_protocol.dart';

class SafeLocalSyncApplier {
  const SafeLocalSyncApplier._();

  static Future<SyncBatchApplyResult> apply(
    LocalDatabase store, {
    required String peerId,
    required List<SyncChangeEnvelope> changes,
    BackupIo io = const SystemBackupIo(),
  }) async {
    if (changes.isEmpty) {
      return const SyncBatchApplyResult(
        disposition: SyncBatchDisposition.duplicate,
      );
    }

    final rollback = await BackupService.createSafetyBackup(
      store,
      reason: 'before-sync',
      io: io,
    );
    try {
      return store.applyIncomingSyncBatch(peerId, changes);
    } catch (_) {
      store.restoreFromBackup(rollback.path, restorePreferences: false);
      final health = store.verifyIntegrity();
      if (health != 'ok') {
        throw StateError(
          'Incoming sync failed and verified rollback could not be confirmed: '
          '$health',
        );
      }
      rethrow;
    }
  }
}
