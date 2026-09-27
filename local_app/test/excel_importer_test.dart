import 'dart:io';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/excel_importer.dart';
import 'package:money_calendar/models.dart';

Uint8List _encode(Excel excel) =>
    Uint8List.fromList(excel.encode() ?? const <int>[]);

Excel _recurringWorkbook() {
  final excel=Excel.createExcel();
  if(excel.tables.containsKey('Sheet1')){
    excel.rename('Sheet1','Recurring Payments');
  }else{
    final first=excel.tables.keys.first;
    excel.rename(first,'Recurring Payments');
  }
  return excel;
}

void main() {
  test('Excel import uses exact minor-unit parsing', () async {
    final excel=_recurringWorkbook();
    final sheet=excel['Recurring Payments'];
    sheet.updateCell(CellIndex.indexByString('A5'),TextCellValue('Rent'));
    sheet.updateCell(CellIndex.indexByString('B5'),TextCellValue('-12.34'));
    sheet.updateCell(CellIndex.indexByString('C5'),TextCellValue('Monthly'));
    sheet.updateCell(CellIndex.indexByString('D5'),IntCellValue(31));
    sheet.updateCell(CellIndex.indexByString('F5'),TextCellValue('Exact'));
    sheet.updateCell(CellIndex.indexByString('G5'),TextCellValue('Yes'));

    final prepared=await ExcelImporter.prepareMoneyCalendar(_encode(excel));

    expect(prepared.recurring,hasLength(1));
    expect(prepared.recurring.single.amountCents,-1234);
    expect(prepared.recurring.single.frequency,'monthly');
    expect(prepared.recurring.single.dueDay,31);
  });

  test('Excel import reports all ambiguous recurring rows before apply', () async {
    final excel=_recurringWorkbook();
    final sheet=excel['Recurring Payments'];

    sheet.updateCell(CellIndex.indexByString('A5'),TextCellValue('Bad monthly'));
    sheet.updateCell(CellIndex.indexByString('B5'),TextCellValue('12.345'));
    sheet.updateCell(CellIndex.indexByString('C5'),TextCellValue('Monthly'));
    sheet.updateCell(CellIndex.indexByString('D5'),IntCellValue(32));
    sheet.updateCell(CellIndex.indexByString('F5'),TextCellValue('Sideways'));
    sheet.updateCell(CellIndex.indexByString('G5'),TextCellValue('Yes'));

    sheet.updateCell(CellIndex.indexByString('A6'),TextCellValue('Bad weekly'));
    sheet.updateCell(CellIndex.indexByString('B6'),TextCellValue('10.00'));
    sheet.updateCell(CellIndex.indexByString('C6'),TextCellValue('Weekly'));
    sheet.updateCell(CellIndex.indexByString('F6'),TextCellValue('Exact'));
    sheet.updateCell(CellIndex.indexByString('G6'),TextCellValue('Yes'));

    try {
      await ExcelImporter.prepareMoneyCalendar(_encode(excel));
      fail('Expected validation failure');
    } on FormatException catch (e) {
      expect(e.message,contains('Recurring Payments row 5'));
      expect(e.message,contains('Amount'));
      expect(e.message,contains('Due day'));
      expect(e.message,contains('Working-day rule'));
      expect(e.message,contains('Recurring Payments row 6'));
      expect(e.message,contains('Start date'));
    }
  });

  test('prepared Excel import rolls back all rows if a later write fails', () async {
    final dir=Directory.systemTemp.createTempSync('money_calendar_excel_atomic_');
    final store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}import.sqlite',
    );
    try{
      store.addAnchor(
        BalanceAnchor(date:DateTime(2026,9,1),totalCents:777700),
      );

      final prepared=PreparedExcelImport(
        recurring:<RecurringPayment>[
          RecurringPayment(
            name:'Valid rent',
            amountCents:-10000,
            direction:'out',
            frequency:'monthly',
            dueDay:1,
          ),
          RecurringPayment(
            name:'Broken outgoing sign',
            amountCents:5000,
            direction:'out',
            frequency:'monthly',
            dueDay:2,
          ),
        ],
        anchors:const <BalanceAnchor>[],
        holidays:const [],
        debts:const [],
      );

      expect(()=>prepared.apply(store),throwsArgumentError);

      expect(store.anchors(),hasLength(1));
      expect(store.anchors().single.totalCents,777700);
      expect(store.recurringPayments(),isEmpty);
    }finally{
      store.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
    }
  });

  test('Excel import rejects unknown frequency instead of defaulting monthly', () async {
    final excel=_recurringWorkbook();
    final sheet=excel['Recurring Payments'];
    sheet.updateCell(CellIndex.indexByString('A5'),TextCellValue('Mystery'));
    sheet.updateCell(CellIndex.indexByString('B5'),TextCellValue('10.00'));
    sheet.updateCell(CellIndex.indexByString('C5'),TextCellValue('Whenever'));
    sheet.updateCell(CellIndex.indexByString('D5'),IntCellValue(1));
    sheet.updateCell(CellIndex.indexByString('F5'),TextCellValue('Exact'));

    await expectLater(
      ExcelImporter.prepareMoneyCalendar(_encode(excel)),
      throwsA(
        isA<FormatException>().having(
          (e)=>e.message,
          'message',
          contains('Frequency'),
        ),
      ),
    );
  });
}
