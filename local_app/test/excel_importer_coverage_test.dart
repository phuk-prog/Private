import 'dart:io';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/excel_importer.dart';

Uint8List _encode(Excel excel) =>
    Uint8List.fromList(excel.encode() ?? const <int>[]);

Excel _workbookWithAllSupportedSections() {
  final excel = Excel.createExcel();
  final first = excel.tables.keys.first;
  excel.rename(first, 'Balance Correction');

  final balance = excel['Balance Correction'];
  balance.updateCell(
    CellIndex.indexByString('A5'),
    TextCellValue('2026-09-28'),
  );
  balance.updateCell(CellIndex.indexByString('D5'), TextCellValue('1234.56'));

  final holidays = excel['Bank Holidays'];
  holidays.updateCell(
    CellIndex.indexByString('A3'),
    TextCellValue('2026-12-25'),
  );
  holidays.updateCell(CellIndex.indexByString('B3'), TextCellValue(''));

  final repayments = excel['Repayments'];
  repayments.updateCell(
    CellIndex.indexByString('B3'),
    TextCellValue('5300.00'),
  );
  repayments.updateCell(CellIndex.indexByString('D3'), TextCellValue('700.00'));
  repayments.updateCell(
    CellIndex.indexByString('A8'),
    TextCellValue('2026-10-30'),
  );
  repayments.updateCell(CellIndex.indexByString('B8'), TextCellValue('700.00'));
  return excel;
}

void main() {
  test(
    'import prepares and applies balance, holiday, debt, and repayment sections',
    () async {
      final prepared = await ExcelImporter.prepareMoneyCalendar(
        _encode(_workbookWithAllSupportedSections()),
      );
      expect(prepared.summary.anchors, 1);
      expect(prepared.summary.holidays, 1);
      expect(prepared.summary.debts, 1);
      expect(prepared.summary.repayments, 1);

      final dir = Directory.systemTemp.createTempSync('excel_coverage_');
      final store = await LocalDatabase.openAtPath(
        dir.path + Platform.pathSeparator + 'test.sqlite',
      );
      addTearDown(() {
        store.close();
        dir.deleteSync(recursive: true);
      });

      final summary = prepared.apply(store);
      expect(summary.anchors, 1);
      expect(summary.holidays, 1);
      expect(summary.debts, 1);
      expect(summary.repayments, 1);
      expect(store.anchors().single.totalCents, 123456);
      expect(store.debts().single.originalBalanceCents, 530000);
      expect(store.debts().single.repayments.single.amountCents, 70000);
      expect(store.verifyIntegrity(), 'ok');
    },
  );

  test(
    'import rejects empty, unreadable, and unrecognised workbooks',
    () async {
      await expectLater(
        ExcelImporter.prepareMoneyCalendar(Uint8List(0)),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        ExcelImporter.prepareMoneyCalendar(
          Uint8List.fromList(<int>[1, 2, 3, 4]),
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        ExcelImporter.prepareMoneyCalendar(_encode(Excel.createExcel())),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('No recognised Money Calendar data'),
          ),
        ),
      );
    },
  );

  test(
    'import aggregates invalid correction, holiday, and repayment rows',
    () async {
      final excel = Excel.createExcel();
      final first = excel.tables.keys.first;
      excel.rename(first, 'Balance Correction');
      final balance = excel['Balance Correction'];
      balance.updateCell(
        CellIndex.indexByString('A5'),
        TextCellValue('not-a-date'),
      );
      balance.updateCell(CellIndex.indexByString('D5'), TextCellValue('10.00'));

      final holidays = excel['Bank Holidays'];
      holidays.updateCell(
        CellIndex.indexByString('A3'),
        TextCellValue('2026-02-30'),
      );
      holidays.updateCell(
        CellIndex.indexByString('B3'),
        TextCellValue('Bad holiday'),
      );

      final repayments = excel['Repayments'];
      repayments.updateCell(
        CellIndex.indexByString('B3'),
        TextCellValue('5300.00'),
      );
      repayments.updateCell(
        CellIndex.indexByString('D3'),
        TextCellValue('700.00'),
      );
      repayments.updateCell(
        CellIndex.indexByString('A8'),
        TextCellValue('not-a-date'),
      );
      repayments.updateCell(
        CellIndex.indexByString('B8'),
        TextCellValue('100.00'),
      );

      await expectLater(
        ExcelImporter.prepareMoneyCalendar(_encode(excel)),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('Balance Correction row 5'),
              contains('Bank Holidays row 3'),
              contains('Repayments row 8'),
            ),
          ),
        ),
      );
    },
  );
}
