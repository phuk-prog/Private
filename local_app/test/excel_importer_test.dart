import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/excel_importer.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

Uint8List _encode(Excel excel) =>
    Uint8List.fromList(excel.encode() ?? const <int>[]);

Excel _recurringWorkbook() {
  final excel = Excel.createExcel();
  if (excel.tables.containsKey('Sheet1')) {
    excel.rename('Sheet1', 'Recurring Payments');
  } else {
    final first = excel.tables.keys.first;
    excel.rename(first, 'Recurring Payments');
  }
  return excel;
}

void main() {
  for (final failureMode in ['abort', 'orphan', 'invalid_money']) {
    test(
      'replacement import preserves live data after $failureMode and can retry',
      () async {
        final dir = Directory.systemTemp.createTempSync(
          'money_import_failure_',
        );
        final store = await LocalDatabase.openAtPath('${dir.path}/test.sqlite');
        addTearDown(() {
          store.close();
          dir.deleteSync(recursive: true);
        });
        store.addAnchor(
          BalanceAnchor(date: DateTime(2026, 9, 20), totalCents: 111100),
        );
        const tables = [
          'settings',
          'balance_anchors',
          'recurring_payments',
          'balance_account_entries',
          'sync_metadata',
          'sync_entity_versions',
          'sync_change_journal',
          'audit_log',
        ];
        Map<String, String> snapshot() => {
          for (final table in tables)
            table: jsonEncode(
              store.db
                  .select('SELECT * FROM $table ORDER BY rowid')
                  .map((row) => Map<String, Object?>.from(row))
                  .toList(),
            ),
        };
        final before = snapshot();
        final excel = _recurringWorkbook();
        final sheet = excel['Recurring Payments'];
        for (var row = 5; row <= 6; row++) {
          sheet.updateCell(
            CellIndex.indexByString('A$row'),
            TextCellValue(row == 5 ? 'First' : 'Second'),
          );
          sheet.updateCell(
            CellIndex.indexByString('B$row'),
            TextCellValue('10.00'),
          );
          sheet.updateCell(
            CellIndex.indexByString('C$row'),
            TextCellValue('Monthly'),
          );
          sheet.updateCell(CellIndex.indexByString('D$row'), IntCellValue(1));
        }
        final prepared = await ExcelImporter.prepareMoneyCalendar(
          _encode(excel),
        );
        final injectedSql = switch (failureMode) {
          'abort' => "SELECT RAISE(ABORT,'injected import write failure');",
          'orphan' =>
            "INSERT INTO balance_account_entries(account_id,anchor_date,"
                "account_type,account_name,amount_cents) "
                "VALUES(999999,'2026-09-27','current','Synthetic account',100);",
          _ =>
            "UPDATE recurring_payments SET amount_cents='invalid money' WHERE id=NEW.id;",
        };
        store.db.execute('''CREATE TEMP TRIGGER fail_replacement_import
        AFTER INSERT ON recurring_payments WHEN NEW.name='Second'
        BEGIN $injectedSql END''');

        expect(
          () => prepared.apply(store),
          throwsA(
            failureMode == 'abort'
                ? isA<SqliteException>()
                : isA<FormatException>(),
          ),
        );
        expect(snapshot(), before);
        expect(store.anchors().single.totalCents, 111100);
        expect(store.verifyIntegrity(), 'ok');

        store.db.execute('DROP TRIGGER fail_replacement_import');
        expect(prepared.apply(store).recurring, 2);
        expect(store.recurringPayments(), hasLength(2));
        expect(store.anchors(), isEmpty);
        expect(store.verifyIntegrity(), 'ok');
        expect(store.db.select('SELECT * FROM sync_write_context'), isEmpty);
      },
    );
  }

  test('Excel import uses exact minor-unit parsing', () async {
    final excel = _recurringWorkbook();
    final sheet = excel['Recurring Payments'];
    sheet.updateCell(CellIndex.indexByString('A5'), TextCellValue('Rent'));
    sheet.updateCell(CellIndex.indexByString('B5'), TextCellValue('-12.34'));
    sheet.updateCell(CellIndex.indexByString('C5'), TextCellValue('Monthly'));
    sheet.updateCell(CellIndex.indexByString('D5'), IntCellValue(31));
    sheet.updateCell(CellIndex.indexByString('F5'), TextCellValue('Exact'));
    sheet.updateCell(CellIndex.indexByString('G5'), TextCellValue('Yes'));

    final prepared = await ExcelImporter.prepareMoneyCalendar(_encode(excel));

    expect(prepared.recurring, hasLength(1));
    expect(prepared.recurring.single.amountCents, -1234);
    expect(prepared.recurring.single.frequency, 'monthly');
    expect(prepared.recurring.single.dueDay, 31);
  });

  test(
    'Excel import reports all ambiguous recurring rows before apply',
    () async {
      final excel = _recurringWorkbook();
      final sheet = excel['Recurring Payments'];

      sheet.updateCell(
        CellIndex.indexByString('A5'),
        TextCellValue('Bad monthly'),
      );
      sheet.updateCell(CellIndex.indexByString('B5'), TextCellValue('12.345'));
      sheet.updateCell(CellIndex.indexByString('C5'), TextCellValue('Monthly'));
      sheet.updateCell(CellIndex.indexByString('D5'), IntCellValue(32));
      sheet.updateCell(
        CellIndex.indexByString('F5'),
        TextCellValue('Sideways'),
      );
      sheet.updateCell(CellIndex.indexByString('G5'), TextCellValue('Yes'));

      sheet.updateCell(
        CellIndex.indexByString('A6'),
        TextCellValue('Bad weekly'),
      );
      sheet.updateCell(CellIndex.indexByString('B6'), TextCellValue('10.00'));
      sheet.updateCell(CellIndex.indexByString('C6'), TextCellValue('Weekly'));
      sheet.updateCell(CellIndex.indexByString('F6'), TextCellValue('Exact'));
      sheet.updateCell(CellIndex.indexByString('G6'), TextCellValue('Yes'));

      try {
        await ExcelImporter.prepareMoneyCalendar(_encode(excel));
        fail('Expected validation failure');
      } on FormatException catch (e) {
        expect(e.message, contains('Recurring Payments row 5'));
        expect(e.message, contains('Amount'));
        expect(e.message, contains('Due day'));
        expect(e.message, contains('Working-day rule'));
        expect(e.message, contains('Recurring Payments row 6'));
        expect(e.message, contains('Start date'));
      }
    },
  );

  test(
    'Excel import rejects unknown frequency instead of defaulting monthly',
    () async {
      final excel = _recurringWorkbook();
      final sheet = excel['Recurring Payments'];
      sheet.updateCell(CellIndex.indexByString('A5'), TextCellValue('Mystery'));
      sheet.updateCell(CellIndex.indexByString('B5'), TextCellValue('10.00'));
      sheet.updateCell(
        CellIndex.indexByString('C5'),
        TextCellValue('Whenever'),
      );
      sheet.updateCell(CellIndex.indexByString('D5'), IntCellValue(1));
      sheet.updateCell(CellIndex.indexByString('F5'), TextCellValue('Exact'));

      await expectLater(
        ExcelImporter.prepareMoneyCalendar(_encode(excel)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Frequency'),
          ),
        ),
      );
    },
  );

  test(
    'Excel import rejects non-monthly due day and ambiguous active flag',
    () async {
      final excel = _recurringWorkbook();
      final sheet = excel['Recurring Payments'];
      sheet.updateCell(
        CellIndex.indexByString('A5'),
        TextCellValue('Weekly item'),
      );
      sheet.updateCell(CellIndex.indexByString('B5'), TextCellValue('-10.00'));
      sheet.updateCell(CellIndex.indexByString('C5'), TextCellValue('Weekly'));
      sheet.updateCell(CellIndex.indexByString('D5'), IntCellValue(12));
      sheet.updateCell(
        CellIndex.indexByString('E5'),
        TextCellValue('2026-09-12'),
      );
      sheet.updateCell(CellIndex.indexByString('F5'), TextCellValue('Exact'));
      sheet.updateCell(CellIndex.indexByString('G5'), TextCellValue('Maybe'));

      try {
        await ExcelImporter.prepareMoneyCalendar(_encode(excel));
        fail('Expected validation failure');
      } on FormatException catch (e) {
        expect(
          e.message,
          contains('Due day is only valid for monthly payments'),
        );
        expect(e.message, contains('Active must be'));
      }
    },
  );

  test('Excel import rejects impossible ISO calendar date', () async {
    final excel = _recurringWorkbook();
    final sheet = excel['Recurring Payments'];
    sheet.updateCell(
      CellIndex.indexByString('A5'),
      TextCellValue('Weekly item'),
    );
    sheet.updateCell(CellIndex.indexByString('B5'), TextCellValue('-10.00'));
    sheet.updateCell(CellIndex.indexByString('C5'), TextCellValue('Weekly'));
    sheet.updateCell(
      CellIndex.indexByString('E5'),
      TextCellValue('2026-02-30'),
    );
    sheet.updateCell(CellIndex.indexByString('F5'), TextCellValue('Exact'));
    sheet.updateCell(CellIndex.indexByString('G5'), TextCellValue('Yes'));

    await expectLater(
      ExcelImporter.prepareMoneyCalendar(_encode(excel)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Start date is invalid'),
        ),
      ),
    );
  });

  test('Excel import rejects zero default debt payment', () async {
    final excel = Excel.createExcel();
    final first = excel.tables.keys.first;
    excel.rename(first, 'Repayments');
    final sheet = excel['Repayments'];
    sheet.updateCell(CellIndex.indexByString('B3'), TextCellValue('5300.00'));
    sheet.updateCell(CellIndex.indexByString('D3'), TextCellValue('0.00'));

    await expectLater(
      ExcelImporter.prepareMoneyCalendar(_encode(excel)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Default payment'),
        ),
      ),
    );
  });

  test(
    'Excel import rejects compressed input above the safe byte limit',
    () async {
      final bytes = Uint8List(ExcelImporter.maxWorkbookBytes + 1);

      await expectLater(
        ExcelImporter.prepareMoneyCalendar(bytes),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('compressed-size limit'),
          ),
        ),
      );
    },
  );

  test('Excel import rejects excessive worksheet count', () async {
    final excel = _recurringWorkbook();
    for (var i = 0; i < ExcelImporter.maxWorksheets; i++) {
      excel['Extra $i'];
    }

    await expectLater(
      ExcelImporter.prepareMoneyCalendar(_encode(excel)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('too many worksheets'),
        ),
      ),
    );
  });

  test('Excel import rejects a worksheet with excessive used rows', () async {
    final excel = _recurringWorkbook();
    final sheet = excel['Recurring Payments'];
    sheet.updateCell(
      CellIndex.indexByColumnRow(
        columnIndex: 0,
        rowIndex: ExcelImporter.maxRowsPerSheet,
      ),
      TextCellValue('Out-of-bounds row'),
    );

    await expectLater(
      ExcelImporter.prepareMoneyCalendar(_encode(excel)),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('too many rows'),
        ),
      ),
    );
  });
}
