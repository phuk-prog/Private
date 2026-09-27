import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/backup_service.dart';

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
}
