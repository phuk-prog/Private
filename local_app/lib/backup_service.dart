import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'database.dart';

class BackupPreview {
  final DateTime modified;
  final int recurring, balances, debts, repayments;
  const BackupPreview({required this.modified,required this.recurring,required this.balances,required this.debts,required this.repayments});
}

class BackupService {
  static Future<File> _sanitizedCopy(LocalDatabase store, String passphrase, {String? name}) async {
    final temp = await getTemporaryDirectory();
    final file = File('${temp.path}${Platform.pathSeparator}${name ?? 'money-calendar-export.sqlite'}');
    if (await file.exists()) await file.delete();
    await store.exportPortableCopy(file.path,passphrase);
    return file;
  }

  static Future<Uri?> exportPortableDatabase(LocalDatabase store,String passphrase) async {
    final source=await _sanitizedCopy(store,passphrase,name:'money-calendar-transfer.sqlite');
    final bytes=await source.readAsBytes();
    final now=DateTime.now();
    final name='money-calendar-transfer-${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}.sqlite';
    return FilePicker.saveFile(fileName:name,bytes:Uint8List.fromList(bytes));
  }

  static Future<Uri?> exportDatabase(LocalDatabase store) async {
    final temp=await getTemporaryDirectory();
    final source=File('${temp.path}${Platform.pathSeparator}money-calendar-device-backup.sqlite');
    if(await source.exists())await source.delete();
    await store.exportEncryptedCopy(source.path);
    final bytes = await source.readAsBytes();
    final now = DateTime.now();
    final name = 'money-calendar-backup-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.sqlite';
    final uri = await FilePicker.saveFile(fileName: name, bytes: Uint8List.fromList(bytes));
    if (uri != null) store.setLastBackupAt(now);
    return uri;
  }

  static Future<String?> chooseRestoreFile() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['sqlite', 'db']);
    return file?.path;
  }

  static BackupPreview inspectBackup(LocalDatabase store,String path,{String? passphrase}) {
    final file=File(path);
    if(!file.existsSync()) throw const FormatException('Backup file does not exist.');
    final counts=store.inspectBackupCounts(path,passphrase:passphrase);
    return BackupPreview(
      modified:file.lastModifiedSync(),
      recurring:counts['recurring']??0,
      balances:counts['balances']??0,
      debts:counts['debts']??0,
      repayments:counts['repayments']??0,
    );
  }

  static Future<File> createSafetyBackup(LocalDatabase store, {String reason='safety'}) async {
    final dir = await getApplicationSupportDirectory();
    final backupDir = Directory('${dir.path}${Platform.pathSeparator}automatic_backups');
    await backupDir.create(recursive:true);
    final now = DateTime.now();
    final stamp = '${now.year}${now.month.toString().padLeft(2,'0')}${now.day.toString().padLeft(2,'0')}-${now.hour.toString().padLeft(2,'0')}${now.minute.toString().padLeft(2,'0')}${now.second.toString().padLeft(2,'0')}';
    final target = File('${backupDir.path}${Platform.pathSeparator}money-calendar-$reason-$stamp.sqlite');
    await store.exportEncryptedCopy(target.path);
    if(reason=='auto') await _retainLatest(backupDir, 2, prefix:'money-calendar-auto-');
    if(reason=='auto'||reason=='manual') store.setLastBackupAt(now);
    return target;
  }

  static Future<void> createAutomaticBackupIfDue(LocalDatabase store) async {
    final dir=await getApplicationSupportDirectory();
    final backupDir=Directory('${dir.path}${Platform.pathSeparator}automatic_backups');
    await backupDir.create(recursive:true);
    final autos=await backupDir.list().where((e)=>e is File&&e.uri.pathSegments.last.startsWith('money-calendar-auto-')).cast<File>().toList();
    autos.sort((a,b)=>b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    final last=autos.isEmpty?null:autos.first.lastModifiedSync();
    final now=DateTime.now();
    if(last==null||now.difference(last).inHours>=24)await createSafetyBackup(store,reason:'auto');
  }

  static Future<void> _retainLatest(Directory dir, int count, {String? prefix}) async {
    final files = await dir.list().where((e)=>e is File && e.path.endsWith('.sqlite') && (prefix==null || e.uri.pathSegments.last.startsWith(prefix))).cast<File>().toList();
    files.sort((a,b)=>b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final f in files.skip(count)) {
      try { await f.delete(); } catch (_) {}
    }
  }

  static Future<Uri?> exportDiagnosticReport(LocalDatabase store) async {
    final now=DateTime.now();
    final integrity=store.verifyIntegrity();
    final b=StringBuffer()
      ..writeln('Money Calendar diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: v0.5.3 review build')
      ..writeln('Platform: ${Platform.operatingSystem}')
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
      ..writeln('Backup reminder days: ${store.backupReminderDays}')
      ..writeln('Last backup: ${store.lastBackupAt?.toIso8601String() ?? 'never'}')
      ..writeln('Last successful startup: ${store.lastSuccessfulStartup?.toIso8601String() ?? 'unknown'}')
      ..writeln()
      ..writeln('This report deliberately excludes financial amounts, account names, transaction names, PIN data and encryption keys.');
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(fileName:'money-calendar-diagnostics.txt',bytes:bytes);
  }

  static Future<Uri?> exportCsvReport(LocalDatabase store) async {
    String esc(Object? v) {
      final x=(v??'').toString().replaceAll('"','""');
      return '"$x"';
    }
    final b=StringBuffer();
    b.writeln('section,date,name,amount,details');
    for(final a in store.anchors()) {
      b.writeln(['balance',a.date.toIso8601String().split('T').first,'',a.totalCents/100,a.note??''].map(esc).join(','));
    }
    for(final r in store.recurringPayments()) {
      b.writeln(['recurring',r.startDate?.toIso8601String().split('T').first??'',r.name,r.amountCents/100,r.frequency].map(esc).join(','));
    }
    for(final d in store.debts()) {
      b.writeln(['debt',d.paymentStartDate.toIso8601String().split('T').first,d.name,d.originalBalanceCents/100,'default ${d.defaultPaymentCents/100} ${d.paymentFrequency}'].map(esc).join(','));
    }
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(fileName:'money-calendar-report.csv',bytes:bytes);
  }
}
