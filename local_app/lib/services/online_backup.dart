import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../backup_service.dart';
import '../database.dart';
import 'backup_io.dart';

/// Provider-neutral remote object metadata. Providers must never receive a
/// plaintext Money Calendar database, PIN, biometric key, bank token, signing
/// material, or encryption key.
class OnlineBackupObject {
  final String id;
  final int bytes;
  final String sha256Hex;
  final DateTime createdAt;
  final int formatVersion;

  const OnlineBackupObject({
    required this.id,
    required this.bytes,
    required this.sha256Hex,
    required this.createdAt,
    required this.formatVersion,
  });
}

abstract interface class OnlineBackupTransport {
  String get providerLabel;
  Future<bool> get isConnected;

  /// Uploads an already client-side-encrypted Recovery Backup.
  Future<OnlineBackupObject> uploadEncrypted({
    required File encryptedFile,
    required String sha256Hex,
    required int formatVersion,
  });

  Future<List<OnlineBackupObject>> list();
  Future<File> downloadEncrypted(String id, {required Directory destination});
  Future<void> delete(String id);
  Future<void> disconnect();
}

class OnlineBackupPolicy {
  final bool enabled;
  final bool wifiOnly;
  final int automaticEveryDays;
  final int retentionCount;

  const OnlineBackupPolicy({
    this.enabled = false,
    this.wifiOnly = true,
    this.automaticEveryDays = 0,
    this.retentionCount = 3,
  }) : assert(automaticEveryDays >= 0),
       assert(retentionCount >= 1 && retentionCount <= 50);
}

enum OnlineBackupSkipReason {
  disabled,
  providerDisconnected,
  wifiRequired,
  notDue,
}

class OnlineBackupResult {
  final OnlineBackupObject? uploaded;
  final OnlineBackupSkipReason? skipped;

  const OnlineBackupResult.uploaded(this.uploaded) : skipped = null;
  const OnlineBackupResult.skipped(this.skipped) : uploaded = null;

  bool get didUpload => uploaded != null;
}

/// Coordinates provider-neutral online backup without owning provider
/// credentials. The transport receives only the passphrase-encrypted portable
/// Recovery Backup produced by the existing verified backup path.
class OnlineBackupCoordinator {
  static const int envelopeVersion = 1;

  final OnlineBackupTransport transport;
  final OnlineBackupPolicy policy;
  final BackupIo backupIo;

  const OnlineBackupCoordinator({
    required this.transport,
    required this.policy,
    this.backupIo = const SystemBackupIo(),
  });

  Future<OnlineBackupResult> backup({
    required LocalDatabase store,
    required String recoveryPassphrase,
    required bool onWifi,
    DateTime? now,
    DateTime? lastSuccessfulAt,
  }) async {
    if (!policy.enabled) {
      return const OnlineBackupResult.skipped(OnlineBackupSkipReason.disabled);
    }
    if (!await transport.isConnected) {
      return const OnlineBackupResult.skipped(
        OnlineBackupSkipReason.providerDisconnected,
      );
    }
    if (policy.wifiOnly && !onWifi) {
      return const OnlineBackupResult.skipped(
        OnlineBackupSkipReason.wifiRequired,
      );
    }

    final timestamp = now ?? DateTime.now().toUtc();
    if (policy.automaticEveryDays > 0 &&
        lastSuccessfulAt != null &&
        timestamp.difference(lastSuccessfulAt).inDays <
            policy.automaticEveryDays) {
      return const OnlineBackupResult.skipped(OnlineBackupSkipReason.notDue);
    }

    // This uses the existing portable Recovery Backup encryption profile and
    // independent verification before any provider sees the file.
    final encrypted = await BackupService.createEncryptedRecoveryStaging(
      store,
      recoveryPassphrase,
      name: 'money-calendar-online-recovery.sqlite',
      io: backupIo,
    );
    try {
      final checksum = await sha256.bind(encrypted.openRead()).first;
      final checksumHex = checksum.toString();
      final uploaded = await transport.uploadEncrypted(
        encryptedFile: encrypted,
        sha256Hex: checksumHex,
        formatVersion: envelopeVersion,
      );
      if (uploaded.sha256Hex.toLowerCase() != checksumHex ||
          uploaded.bytes != await encrypted.length() ||
          uploaded.formatVersion != envelopeVersion) {
        throw StateError('Online backup provider integrity receipt mismatch.');
      }
      await _applyRetention();
      return OnlineBackupResult.uploaded(uploaded);
    } finally {
      try {
        if (await encrypted.exists()) await encrypted.delete();
      } catch (_) {}
    }
  }

  Future<File> downloadAndVerify({
    required String objectId,
    required Directory destination,
    required LocalDatabase store,
    required String recoveryPassphrase,
  }) async {
    final objects = await transport.list();
    final expected = objects.where((item) => item.id == objectId).toList();
    if (expected.length != 1) {
      throw StateError('Online backup metadata is missing or ambiguous.');
    }

    final downloaded = await transport.downloadEncrypted(
      objectId,
      destination: destination,
    );
    try {
      final digest = await sha256.bind(downloaded.openRead()).first;
      if (digest.toString().toLowerCase() !=
          expected.single.sha256Hex.toLowerCase()) {
        throw const FormatException('Online backup checksum mismatch.');
      }
      if (await downloaded.length() != expected.single.bytes) {
        throw const FormatException('Online backup size mismatch.');
      }

      // Fail closed before the caller is allowed to present/restore it.
      BackupService.inspectBackup(
        store,
        downloaded.path,
        passphrase: recoveryPassphrase,
      );
      return downloaded;
    } catch (_) {
      try {
        if (await downloaded.exists()) await downloaded.delete();
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> deleteRemoteBackup(String objectId) =>
      transport.delete(objectId);

  Future<void> disconnectProvider() => transport.disconnect();

  Future<void> _applyRetention() async {
    final objects = await transport.list();
    final ordered = [...objects]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    for (final item in ordered.skip(policy.retentionCount)) {
      await transport.delete(item.id);
    }
  }
}
