import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/services/backup_io.dart';
import 'package:money_calendar/services/online_backup.dart';

class _TestBackupIo implements BackupIo {
  _TestBackupIo(this.root);

  final Directory root;

  @override
  Future<Directory> temporaryDirectory() async => root;

  @override
  Future<Directory> applicationSupportDirectory() async => root;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
  }) async => throw UnsupportedError('Not used by online backup tests.');

  @override
  Future<String?> pickRestoreFile() async =>
      throw UnsupportedError('Not used by online backup tests.');
}

class _MemoryTransport implements OnlineBackupTransport {
  _MemoryTransport(this.root);

  final Directory root;
  bool connected = true;
  final Map<String, File> files = {};
  final Map<String, OnlineBackupObject> metadata = {};
  int sequence = 0;

  @override
  String get providerLabel => 'Synthetic provider';

  @override
  Future<bool> get isConnected async => connected;

  @override
  Future<OnlineBackupObject> uploadEncrypted({
    required File encryptedFile,
    required String sha256Hex,
    required int formatVersion,
  }) async {
    final id = 'backup-${++sequence}';
    final copy = File('${root.path}${Platform.pathSeparator}$id.sqlite');
    await encryptedFile.copy(copy.path);
    final object = OnlineBackupObject(
      id: id,
      bytes: await copy.length(),
      sha256Hex: sha256Hex,
      createdAt: DateTime.utc(2026, 9, 29, sequence),
      formatVersion: formatVersion,
    );
    files[id] = copy;
    metadata[id] = object;
    return object;
  }

  @override
  Future<List<OnlineBackupObject>> list() async => metadata.values.toList();

  @override
  Future<File> downloadEncrypted(
    String id, {
    required Directory destination,
  }) async {
    final source = files[id]!;
    return source.copy(
      '${destination.path}${Platform.pathSeparator}download-$id.sqlite',
    );
  }

  @override
  Future<void> delete(String id) async {
    final file = files.remove(id);
    metadata.remove(id);
    if (file != null && await file.exists()) await file.delete();
  }

  @override
  Future<void> disconnect() async => connected = false;
}

void main() {
  late Directory dir;
  late LocalDatabase store;
  late _MemoryTransport transport;
  late _TestBackupIo backupIo;
  const key =
      '1111111111111111111111111111111111111111111111111111111111111111';
  const passphrase = 'correct horse battery staple';

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_online_backup_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live.sqlite',
      encryptionHexKey: key,
    );
    transport = _MemoryTransport(dir);
    backupIo = _TestBackupIo(dir);
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('online backup is opt-in and Wi-Fi-only policy fails closed', () async {
    var coordinator = OnlineBackupCoordinator(
      transport: transport,
      policy: const OnlineBackupPolicy(),
      backupIo: backupIo,
    );
    var result = await coordinator.backup(
      store: store,
      recoveryPassphrase: passphrase,
      onWifi: true,
    );
    expect(result.skipped, OnlineBackupSkipReason.disabled);
    expect(transport.metadata, isEmpty);

    coordinator = OnlineBackupCoordinator(
      transport: transport,
      policy: const OnlineBackupPolicy(enabled: true, wifiOnly: true),
      backupIo: backupIo,
    );
    result = await coordinator.backup(
      store: store,
      recoveryPassphrase: passphrase,
      onWifi: false,
    );
    expect(result.skipped, OnlineBackupSkipReason.wifiRequired);
    expect(transport.metadata, isEmpty);
  });

  test(
    'uploads encrypted recovery backup, verifies restore, and retains',
    () async {
      final coordinator = OnlineBackupCoordinator(
        transport: transport,
        policy: const OnlineBackupPolicy(
          enabled: true,
          wifiOnly: true,
          retentionCount: 2,
        ),
        backupIo: backupIo,
      );

      for (var i = 0; i < 3; i++) {
        final result = await coordinator.backup(
          store: store,
          recoveryPassphrase: passphrase,
          onWifi: true,
          now: DateTime.utc(2026, 9, 29, i + 1),
        );
        expect(result.didUpload, isTrue);
      }
      expect(transport.metadata, hasLength(2));

      final newest = (await transport.list())
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final restored = await coordinator.downloadAndVerify(
        objectId: newest.first.id,
        destination: dir,
        store: store,
        recoveryPassphrase: passphrase,
      );
      expect(restored.existsSync(), isTrue);
    },
  );

  test('disconnect and remote delete remain user-controlled', () async {
    final coordinator = OnlineBackupCoordinator(
      transport: transport,
      policy: const OnlineBackupPolicy(enabled: true),
      backupIo: backupIo,
    );
    final result = await coordinator.backup(
      store: store,
      recoveryPassphrase: passphrase,
      onWifi: true,
    );
    final id = result.uploaded!.id;

    await coordinator.deleteRemoteBackup(id);
    expect(transport.metadata, isEmpty);

    await coordinator.disconnectProvider();
    expect(await transport.isConnected, isFalse);
  });
}
