import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/backup_service.dart';
import 'package:money_calendar/database.dart';

void main() {
  test('Recovery Backup export memory budget has strict boundaries', () {
    expect(BackupService.maxRecoveryExportBytes,64*1024*1024);

    expect(
      ()=>BackupService.validateRecoveryExportSize(0),
      returnsNormally,
    );
    expect(
      ()=>BackupService.validateRecoveryExportSize(
        BackupService.maxRecoveryExportBytes,
      ),
      returnsNormally,
    );
    expect(
      ()=>BackupService.validateRecoveryExportSize(
        BackupService.maxRecoveryExportBytes+1,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      ()=>BackupService.validateRecoveryExportSize(-1),
      throwsA(isA<FormatException>()),
    );
  });

  test('generational retention keeps recent daily and weekly recovery points', () {
    SafetyBackupEntry entry(String name,DateTime modified) => SafetyBackupEntry(
      path:name,
      modified:modified,
      reason:'auto',
      sizeBytes:100,
      verified:true,
    );

    final entries=<SafetyBackupEntry>[
      entry('newest',DateTime(2026,9,27,12)),
      entry('recent-2',DateTime(2026,9,27,11)),
      entry('recent-3',DateTime(2026,9,27,10)),
      entry('daily-26',DateTime(2026,9,26,12)),
      entry('daily-26-older',DateTime(2026,9,26,8)),
      entry('daily-25',DateTime(2026,9,25,12)),
      entry('daily-24',DateTime(2026,9,24,12)),
      entry('weekly-18',DateTime(2026,9,18,12)),
      entry('weekly-10',DateTime(2026,9,10,12)),
      entry('weekly-02',DateTime(2026,9,2,12)),
    ];

    final kept=BackupService.selectGenerationalRetentionPaths(
      entries,
      recentCount:3,
      dailyCount:3,
      weeklyCount:2,
    );

    expect(kept,containsAll(<String>[
      'newest',
      'recent-2',
      'recent-3',
      'daily-26',
      'daily-25',
      'daily-24',
      'weekly-18',
      'weekly-10',
    ]));
    expect(kept,hasLength(8));
    expect(kept,not(contains('daily-26-older')));
    expect(kept,not(contains('weekly-02')));
  });

  test('automatic Safety Backup worker avoids full snapshot loading and records due backup', () async {
    final dir=Directory.systemTemp.createTempSync('money_calendar_auto_backup_worker_');
    final dbPath='${dir.path}${Platform.pathSeparator}live.sqlite';
    final safety=Directory('${dir.path}${Platform.pathSeparator}safety');
    final store=await LocalDatabase.openAtPath(dbPath);
    addTearDown((){
      store.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
    });

    store.setAutomaticBackupDays(1);
    final now=DateTime.utc(2026,9,27,12);

    final created=await BackupService.createAutomaticBackupIfDueInWorker(
      store,
      now:now,
      safetyDirectory:safety,
    );

    expect(created,true);
    expect(store.lastAutomaticBackupAt,now);
    final backups=await safety
        .list()
        .where((entry)=>entry is File&&entry.path.endsWith('.sqlite'))
        .toList();
    expect(backups,hasLength(1));
    expect(File('${(backups.single as File).path}.sha256').existsSync(),true);

    final repeated=await BackupService.createAutomaticBackupIfDueInWorker(
      store,
      now:now.add(const Duration(hours:1)),
      safetyDirectory:safety,
    );
    expect(repeated,false);
  });


}
