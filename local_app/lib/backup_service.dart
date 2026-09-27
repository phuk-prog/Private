import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_metadata.dart';
import 'database.dart';

class BackupPreview {
  final DateTime modified;
  final DateTime? createdAt;
  final int schemaVersion;
  final bool compatible;
  final bool hasManifest;
  final int? manifestVersion;
  final String backupType;
  final String? appVersion;
  final int? appBuild;
  final String verificationState;
  final int recurring;
  final int preservedOccurrences;
  final int oneOffs;
  final int accounts;
  final int balances;
  final int balanceEntries;
  final int reconciliations;
  final int debts;
  final int repayments;
  final int debtPaymentChanges;
  final int debtBalanceCorrections;
  final int customHolidays;
  final int bankingAccounts;

  const BackupPreview({
    required this.modified,
    required this.createdAt,
    required this.schemaVersion,
    required this.compatible,
    required this.hasManifest,
    required this.manifestVersion,
    required this.backupType,
    required this.appVersion,
    required this.appBuild,
    required this.verificationState,
    required this.recurring,
    required this.preservedOccurrences,
    required this.oneOffs,
    required this.accounts,
    required this.balances,
    required this.balanceEntries,
    required this.reconciliations,
    required this.debts,
    required this.repayments,
    required this.debtPaymentChanges,
    required this.debtBalanceCorrections,
    required this.customHolidays,
    required this.bankingAccounts,
  });
}
class SafetyBackupEntry {
  final String path;
  final DateTime modified;
  final String reason;
  final int sizeBytes;
  final bool verified;
  final String? verificationError;

  const SafetyBackupEntry({
    required this.path,
    required this.modified,
    required this.reason,
    required this.sizeBytes,
    required this.verified,
    this.verificationError,
  });
}
class _AutomaticBackupWorkerRequest {
  final String databasePath;
  final String? encryptionHexKey;
  final String syncActorId;
  final String safetyDirectoryPath;
  final DateTime now;

  const _AutomaticBackupWorkerRequest({
    required this.databasePath,
    required this.encryptionHexKey,
    required this.syncActorId,
    required this.safetyDirectoryPath,
    required this.now,
  });
}

Future<bool> _runAutomaticBackupWorker(
  _AutomaticBackupWorkerRequest request,
) async {
  final store=await LocalDatabase.openAtPath(
    request.databasePath,
    encryptionHexKey:request.encryptionHexKey,
    syncActorId:request.syncActorId,
    loadFinancialSnapshot:false,
  );
  try{
    final days=store.automaticBackupDays;
    if(days<=0)return false;
    final last=store.lastAutomaticBackupAt;
    if(last!=null&&request.now.difference(last).inDays<days)return false;

    final health=store.verifyIntegrity();
    if(health!='ok'){
      throw StateError(
        'Automatic Safety Backup skipped because the live database failed '
        'health verification: $health',
      );
    }
    final directory=Directory(request.safetyDirectoryPath);
    await directory.create(recursive:true);
    await BackupService._createSafetyBackupInDirectory(
      store,
      directory,
      reason:'auto',
      now:request.now,
    );
    return true;
  }finally{
    store.close();
  }
}

class BackupService {
  static const int maxRestoreBytes = 250 * 1024 * 1024;
  // file_picker 13.x requires Uint8List for saveFile, so Recovery Backup
  // export has one unavoidable in-memory file buffer. Keep a separate,
  // conservative export budget rather than allowing the 250 MiB restore cap.
  static const int maxRecoveryExportBytes = 64 * 1024 * 1024;
  static const int _automaticRecentGenerations = 3;
  static const int _automaticDailyGenerations = 5;
  static const int _automaticWeeklyGenerations = 4;
  static const int _destructiveRecentGenerations = 5;
  static const int _destructiveDailyGenerations = 7;
  static const int _destructiveWeeklyGenerations = 4;

  static void validateRecoveryExportSize(int bytes) {
    if(bytes<0||bytes>maxRecoveryExportBytes){
      throw const FormatException(
        'Recovery Backup is too large for safe in-memory export on this device. '
        'Keep the app data below the Recovery Backup export limit or use a '
        'verified in-installation Safety Backup until a streaming save path is available.',
      );
    }
  }
  static Future<String> _verifyCreatedBackup(
    LocalDatabase store,
    File file, {
    String? passphrase,
  }) async {
    store.verifyCreatedBackup(
      file.path,
      passphrase:passphrase,
      allowCreatedState:true,
    );
    store.markCreatedBackupVerified(
      file.path,
      passphrase:passphrase,
    );
    store.verifyCreatedBackup(file.path,passphrase:passphrase);
    final digest=await sha256.bind(file.openRead()).first;
    final checksum=digest.toString();
    if(checksum.length!=64){
      throw StateError('Backup checksum generation failed.');
    }
    return checksum;
  }

  static Future<File> _portableCopy(
    LocalDatabase store,
    String passphrase, {
    String? name,
  }) async {
    final temp = await getTemporaryDirectory();
    final file = File(
      '${temp.path}${Platform.pathSeparator}${name ?? 'money-calendar-recovery.sqlite'}',
    );
    if (await file.exists()) await file.delete();
    await store.exportPortableCopy(file.path, passphrase);
    await _verifyCreatedBackup(store,file,passphrase:passphrase);
    return file;
  }

  static Future<Uri?> exportRecoveryBackup(
    LocalDatabase store,
    String passphrase,
  ) async {
    final source = await _portableCopy(
      store,
      passphrase,
      name: 'money-calendar-recovery.sqlite',
    );
    try {
      final length=await source.length();
      validateRecoveryExportSize(length);
      // File.readAsBytes already returns Uint8List. Pass that exact buffer to
      // file_picker; Uint8List.fromList would allocate a second full copy.
      final bytes=await source.readAsBytes();
      final now = DateTime.now();
      final name =
          'money-calendar-recovery-${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}.sqlite';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
      );
      if (uri != null) store.setLastBackupAt(now);
      return uri;
    } finally {
      try {
        if (await source.exists()) await source.delete();
      } catch (_) {}
    }
  }

  @Deprecated('Use exportRecoveryBackup')
  static Future<Uri?> exportPortableDatabase(
    LocalDatabase store,
    String passphrase,
  ) =>
      exportRecoveryBackup(store, passphrase);

  static Future<String?> chooseRestoreFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['sqlite', 'db'],
    );
    return file?.path;
  }

  static BackupPreview inspectBackup(
    LocalDatabase store,
    String path, {
    String? passphrase,
  }) {
    final file=File(path);
    if(!file.existsSync()){
      throw const FormatException('Backup file does not exist.');
    }
    if(file.lengthSync()>maxRestoreBytes){
      throw const FormatException('Backup file is too large to inspect safely.');
    }
    final details=store.inspectBackupDetails(path,passphrase:passphrase);
    int value(String key)=>(details[key] as int?)??0;
    final createdRaw=details['created_at']?.toString();
    return BackupPreview(
      modified:file.lastModifiedSync(),
      createdAt:createdRaw==null?null:DateTime.tryParse(createdRaw),
      schemaVersion:value('schema_version'),
      compatible:details['compatible']==true,
      hasManifest:details['has_manifest']==true,
      manifestVersion:details['manifest_version'] as int?,
      backupType:details['backup_type']?.toString()??'unknown',
      appVersion:details['app_version']?.toString(),
      appBuild:details['app_build'] as int?,
      verificationState:
          details['verification_state']?.toString()??'unknown',
      recurring:value('recurring'),
      preservedOccurrences:value('preserved_occurrences'),
      oneOffs:value('one_offs'),
      accounts:value('accounts'),
      balances:value('balances'),
      balanceEntries:value('balance_entries'),
      reconciliations:value('reconciliations'),
      debts:value('debts'),
      repayments:value('repayments'),
      debtPaymentChanges:value('debt_payment_changes'),
      debtBalanceCorrections:value('debt_balance_corrections'),
      customHolidays:value('custom_holidays'),
      bankingAccounts:value('banking_accounts'),
    );
  }
  static Future<Directory> _safetyDirectory() async {
    final dir = await getApplicationSupportDirectory();
    final safety = Directory(
      '${dir.path}${Platform.pathSeparator}safety_backups',
    );
    await safety.create(recursive: true);
    return safety;
  }

  static String _safetyReason(File file) {
    final name=file.uri.pathSegments.last;
    final pattern=RegExp(
      r'^money-calendar-(.+)-[0-9]{8}-[0-9]{6}[.]sqlite',
    );
    final match=pattern.firstMatch(name);
    if(match==null||match.group(0)!=name)return 'unknown';
    return match.group(1)??'unknown';
  }

  static Future<SafetyBackupEntry> _inspectSafetyBackupEntry(
    LocalDatabase store,
    File file,
  ) async {
    String? error;
    var verified=false;
    try{
      final checksumFile=File('${file.path}.sha256');
      if(!await checksumFile.exists()){
        throw const FormatException('Checksum file is missing.');
      }
      final checksumText=(await checksumFile.readAsString()).trim();
      final expected=checksumText.split(RegExp(r'\s+')).first.toLowerCase();
      final hexMatch=RegExp(r'^[0-9a-f]+').firstMatch(expected);
      if(expected.length!=64||hexMatch?.group(0)!=expected){
        throw const FormatException('Checksum file is invalid.');
      }
      final actual=(await sha256.bind(file.openRead()).first).toString();
      if(actual!=expected){
        throw const FormatException('Backup checksum does not match.');
      }
      store.verifyCreatedBackup(file.path);
      verified=true;
    }catch(e){
      error=e.toString();
    }
    return SafetyBackupEntry(
      path:file.path,
      modified:await file.lastModified(),
      reason:_safetyReason(file),
      sizeBytes:await file.length(),
      verified:verified,
      verificationError:error,
    );
  }

  static Future<List<SafetyBackupEntry>> _listSafetyBackupsInDirectory(
    LocalDatabase store,
    Directory dir,
  ) async {
    final files=await dir
        .list()
        .where((entry)=>entry is File&&entry.path.endsWith('.sqlite'))
        .cast<File>()
        .toList();
    final entries=<SafetyBackupEntry>[];
    for(final file in files){
      entries.add(await _inspectSafetyBackupEntry(store,file));
    }
    entries.sort((a,b)=>b.modified.compareTo(a.modified));
    return entries;
  }

  static Future<List<SafetyBackupEntry>> listSafetyBackups(
    LocalDatabase store,
  ) async {
    final dir=await _safetyDirectory();
    return _listSafetyBackupsInDirectory(store,dir);
  }

  static Future<SafetyBackupEntry> verifySafetyBackup(
    LocalDatabase store,
    SafetyBackupEntry entry,
  ) async {
    final file=File(entry.path);
    if(!await file.exists()){
      return SafetyBackupEntry(
        path:entry.path,
        modified:entry.modified,
        reason:entry.reason,
        sizeBytes:entry.sizeBytes,
        verified:false,
        verificationError:'Backup file is missing.',
      );
    }
    return _inspectSafetyBackupEntry(store,file);
  }

  static Future<void> deleteSafetyBackup(SafetyBackupEntry entry) async {
    final dir=await _safetyDirectory();
    final root='${dir.absolute.path}${Platform.pathSeparator}';
    final file=File(entry.path).absolute;
    if(!file.path.startsWith(root)){
      throw const FormatException('Safety Backup path is outside app storage.');
    }
    if(await file.exists())await file.delete();
    final checksum=File('${file.path}.sha256');
    if(await checksum.exists())await checksum.delete();
  }
  static String _dayGenerationKey(DateTime value) =>
      '${value.year.toString().padLeft(4,'0')}-'
      '${value.month.toString().padLeft(2,'0')}-'
      '${value.day.toString().padLeft(2,'0')}';

  static String _weekGenerationKey(DateTime value) {
    final day=DateTime(value.year,value.month,value.day);
    final monday=day.subtract(Duration(days:day.weekday-DateTime.monday));
    return _dayGenerationKey(monday);
  }

  static Set<String> selectGenerationalRetentionPaths(
    List<SafetyBackupEntry> entries, {
    required int recentCount,
    required int dailyCount,
    required int weeklyCount,
  }) {
    final sorted=<SafetyBackupEntry>[...entries]
      ..sort((a,b)=>b.modified.compareTo(a.modified));
    final keep=<String>{};
    final recent=sorted.take(recentCount).toList(growable:false);
    keep.addAll(recent.map((entry)=>entry.path));

    final remainder=sorted.skip(recent.length).toList(growable:false);
    final dailyKeys=<String>{};
    for(final entry in remainder){
      if(dailyKeys.length>=dailyCount)break;
      final key=_dayGenerationKey(entry.modified);
      if(dailyKeys.add(key))keep.add(entry.path);
    }

    final afterDaily=remainder.where((entry)=>!keep.contains(entry.path));
    final weeklyKeys=<String>{};
    for(final entry in afterDaily){
      if(weeklyKeys.length>=weeklyCount)break;
      final key=_weekGenerationKey(entry.modified);
      if(weeklyKeys.add(key))keep.add(entry.path);
    }
    return keep;
  }

  static Future<void> _applySafetyRetention(
    LocalDatabase store, {
    Directory? directory,
  }) async {
    final dir=directory??await _safetyDirectory();
    final entries=await _listSafetyBackupsInDirectory(store,dir);
    final verified=entries.where((entry)=>entry.verified).toList();
    final automatic=verified
        .where((entry)=>entry.reason=='auto')
        .toList(growable:false);
    final destructive=verified
        .where((entry)=>entry.reason.startsWith('before-'))
        .toList(growable:false);

    final keep=<String>{
      ...selectGenerationalRetentionPaths(
        automatic,
        recentCount:_automaticRecentGenerations,
        dailyCount:_automaticDailyGenerations,
        weeklyCount:_automaticWeeklyGenerations,
      ),
      ...selectGenerationalRetentionPaths(
        destructive,
        recentCount:_destructiveRecentGenerations,
        dailyCount:_destructiveDailyGenerations,
        weeklyCount:_destructiveWeeklyGenerations,
      ),
    };

    final managed=<SafetyBackupEntry>[...automatic,...destructive];
    for(final entry in managed){
      if(keep.contains(entry.path))continue;
      await deleteSafetyBackup(entry);
    }
  }
  static Future<File> _createSafetyBackupInDirectory(
    LocalDatabase store,
    Directory backupDir, {
    required String reason,
    DateTime? now,
  }) async {
    final timestamp=now??DateTime.now();
    final stamp =
        '${timestamp.year}${timestamp.month.toString().padLeft(2,'0')}${timestamp.day.toString().padLeft(2,'0')}-${timestamp.hour.toString().padLeft(2,'0')}${timestamp.minute.toString().padLeft(2,'0')}${timestamp.second.toString().padLeft(2,'0')}';
    final target = File(
      '${backupDir.path}${Platform.pathSeparator}money-calendar-${reason}-${stamp}.sqlite',
    );
    await store.exportEncryptedCopy(target.path);
    final checksum=await _verifyCreatedBackup(store,target);
    await File('${target.path}.sha256').writeAsString(
      '$checksum  ${target.uri.pathSegments.last}\n',
      flush:true,
    );
    if(reason=='auto'){
      store.setLastAutomaticBackupAt(timestamp);
    }
    await _applySafetyRetention(store,directory:backupDir);
    return target;
  }

  static Future<File> createSafetyBackup(
    LocalDatabase store, {
    String reason = 'manual-safety',
  }) async {
    final backupDir=await _safetyDirectory();
    return _createSafetyBackupInDirectory(
      store,
      backupDir,
      reason:reason,
    );
  }

  static Future<void> createAutomaticBackupIfDue(LocalDatabase store) async {
    final days=store.automaticBackupDays;
    if(days<=0)return;
    final last=store.lastAutomaticBackupAt;
    final now=DateTime.now();
    if(last!=null&&now.difference(last).inDays<days)return;

    final health=store.verifyIntegrity();
    if(health!='ok'){
      throw StateError(
        'Automatic Safety Backup skipped because the live database failed '
        'health verification: $health',
      );
    }
    await createSafetyBackup(store,reason:'auto');
  }

  static Future<bool> createAutomaticBackupIfDueInWorker(
    LocalDatabase store, {
    DateTime? now,
    Directory? safetyDirectory,
  }) async {
    final days=store.automaticBackupDays;
    if(days<=0)return false;
    final timestamp=now??DateTime.now();
    final last=store.lastAutomaticBackupAt;
    if(last!=null&&timestamp.difference(last).inDays<days)return false;

    final directory=safetyDirectory??await _safetyDirectory();
    final request=_AutomaticBackupWorkerRequest(
      databasePath:store.path,
      encryptionHexKey:store.encryptionHexKey,
      syncActorId:store.syncActorId,
      safetyDirectoryPath:directory.path,
      now:timestamp,
    );
    return Isolate.run(
      ()=>_runAutomaticBackupWorker(request),
      debugName:'money-calendar-auto-backup',
    );
  }

  static Future<Uri?> exportStartupDiagnosticReport({
    required String phase,
    String? failureType,
  }) async {
    final now=DateTime.now();
    final path=await LocalDatabase.defaultPath();
    final database=File(path);
    final exists=await database.exists();
    final size=exists?await database.length():0;
    final b=StringBuffer()
      ..writeln('Money Calendar startup diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Startup phase: $phase')
      ..writeln('Failure type: ${failureType ?? 'unknown'}')
      ..writeln('Database file present: $exists')
      ..writeln('Database size bytes: $size')
      ..writeln()
      ..writeln(
        'This report deliberately excludes database contents, financial '
        'values, account names, transaction names, PIN data, backup '
        'passphrases and encryption keys.',
      );
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName:'money-calendar-startup-diagnostics.txt',
      bytes:bytes,
    );
  }

  static Future<Uri?> exportDiagnosticReport(LocalDatabase store) async {
    final now = DateTime.now();
    final integrity = store.verifyIntegrity();
    final b = StringBuffer()
      ..writeln('Money Calendar diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Database schema: ${store.schemaVersion}')
      ..writeln('Database size bytes: ${store.databaseSizeBytes}')
      ..writeln('Database integrity: $integrity')
      ..writeln('PIN enabled: ${store.pinEnabled}')
      ..writeln('Screen privacy: ${store.screenPrivacyEnabled}')
      ..writeln('Theme mode: ${store.themeMode}')
      ..writeln('Brightness level: ${store.brightnessLevel}')
      ..writeln('Text size: ${store.textSize}')
      ..writeln('Layout density: ${store.layoutDensity}')
      ..writeln('Accent colour: ${store.accentColor}')
      ..writeln('High contrast: ${store.highContrast}')
      ..writeln('Reduce animation: ${store.reduceAnimation}')
      ..writeln('Update channel: ${store.updateChannel}')
      ..writeln('Automatic safety backup days: ${store.automaticBackupDays}')
      ..writeln(
        'Last automatic safety backup: ${store.lastAutomaticBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last recovery backup: ${store.lastBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last successful startup: ${store.lastSuccessfulStartup?.toIso8601String() ?? 'unknown'}',
      )
      ..writeln()
      ..writeln(
        'This report deliberately excludes financial amounts, account names, '
        'transaction names, PIN data and encryption keys.',
      );
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportCsvReport(LocalDatabase store) async {
    String esc(Object? value) {
      final x = (value ?? '').toString().replaceAll('"', '""');
      return '"$x"';
    }

    final b = StringBuffer();
    b.writeln('section,date,name,amount,details');
    for (final anchor in store.anchors()) {
      b.writeln([
        'balance',
        anchor.date.toIso8601String().split('T').first,
        '',
        anchor.totalCents / 100,
        anchor.note ?? '',
      ].map(esc).join(','));
    }
    for (final recurring in store.recurringPayments()) {
      b.writeln([
        'recurring',
        recurring.startDate?.toIso8601String().split('T').first ?? '',
        recurring.name,
        recurring.amountCents / 100,
        recurring.frequency,
      ].map(esc).join(','));
    }
    for (final debt in store.debts()) {
      b.writeln([
        'debt',
        debt.paymentStartDate.toIso8601String().split('T').first,
        debt.name,
        debt.originalBalanceCents / 100,
        'default ${debt.defaultPaymentCents / 100} ${debt.paymentFrequency}',
      ].map(esc).join(','));
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-report.csv',
      bytes: bytes,
    );
  }
}
