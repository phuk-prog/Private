import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import 'database.dart';
import 'models.dart';

class ImportSummary {
  final int recurring;
  final int anchors;
  final int holidays;
  final int debts;
  final int repayments;

  const ImportSummary({required this.recurring, required this.anchors, required this.holidays, required this.debts, required this.repayments});
}

class ExcelImporter {
  static ImportSummary previewMoneyCalendar(Uint8List bytes) {
    final excel=Excel.decodeBytes(bytes);
    int recurring=0,anchors=0,holidays=0,debts=0,repayments=0;
    final recurringSheet=excel.tables['Recurring Payments'];
    if(recurringSheet!=null){
      for(var r=4;r<recurringSheet.maxRows;r++){
        if(_text(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:r)).value).isNotEmpty)recurring++;
      }
    }
    final correctionSheet=excel.tables['Balance Correction'];
    if(correctionSheet!=null){
      for(var r=4;r<correctionSheet.maxRows;r++){
        if(_dateValue(correctionSheet.cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:r)).value)!=null)anchors++;
      }
    }
    final holidaySheet=excel.tables['Bank Holidays'];
    if(holidaySheet!=null){
      for(var r=2;r<holidaySheet.maxRows;r++){
        if(_dateValue(holidaySheet.cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:r)).value)!=null)holidays++;
      }
    }
    final repaymentSheet=excel.tables['Repayments'];
    if(repaymentSheet!=null){
      if(_number(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex:1,rowIndex:2)).value)>0)debts=1;
      for(var r=7;r<repaymentSheet.maxRows;r++){
        final d=_dateValue(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:r)).value);
        final a=_number(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex:1,rowIndex:r)).value);
        if(d!=null&&a>0)repayments++;
      }
    }
    return ImportSummary(recurring:recurring,anchors:anchors,holidays:holidays,debts:debts,repayments:repayments);
  }

  static ImportSummary importMoneyCalendar(Uint8List bytes, LocalDatabase store) {
    final excel = Excel.decodeBytes(bytes);
    store.clearFinancialData();

    var recurringCount = 0;
    final recurringSheet = excel.tables['Recurring Payments'];
    if (recurringSheet != null) {
      for (var r = 4; r < recurringSheet.maxRows; r++) {
        final name = _text(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value);
        if (name.isEmpty) continue;
        final amount = _number(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r)).value);
        final frequency = _text(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: r)).value);
        final dueDay = _intOrNull(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r)).value);
        final start = _dateValue(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: r)).value);
        final working = _normalizeWorkingRule(_text(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: r)).value));
        final active = _text(recurringSheet.cell(CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: r)).value).toLowerCase() != 'no';
        store.addRecurring(RecurringPayment(
          name: name,
          amountCents: (amount * 100).round(),
          frequency: _normalizeFrequency(frequency),
          dueDay: dueDay,
          startDate: start,
          workingDayRule: working,
          active: active,
        ));
        recurringCount++;
      }
    }

    var holidayCount = 0;
    final holidaySheet = excel.tables['Bank Holidays'];
    if (holidaySheet != null) {
      for (var r = 2; r < holidaySheet.maxRows; r++) {
        final date = _dateValue(holidaySheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value);
        if (date == null) continue;
        final name = _text(holidaySheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r)).value);
        store.insertHoliday(date, name.isEmpty ? 'Bank holiday' : name);
        holidayCount++;
      }
    }

    var anchorCount = 0;
    final correctionSheet = excel.tables['Balance Correction'];
    if (correctionSheet != null) {
      for (var r = 4; r < correctionSheet.maxRows; r++) {
        final date = _dateValue(correctionSheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value);
        if (date == null) continue;
        final combined = _number(correctionSheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r)).value);
        store.addAnchor(BalanceAnchor(date: date, totalCents: (combined * 100).round(), note: 'Imported from original Money Calendar'));
        anchorCount++;
      }
    }

    var debtCount = 0;
    var repaymentCount = 0;
    final repaymentSheet = excel.tables['Repayments'];
    if (repaymentSheet != null) {
      final totalBorrowed = _number(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 2)).value);
      final defaultPayment = _number(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2)).value);
      if (totalBorrowed > 0) {
        final debtId = store.insertDebt('Borrowed balance', (totalBorrowed * 100).round(), (defaultPayment * 100).round(), paymentStartDate: DateTime.now());
        debtCount = 1;
        for (var r = 7; r < repaymentSheet.maxRows; r++) {
          final date = _dateValue(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r)).value);
          final amount = _number(repaymentSheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r)).value);
          if (date == null || amount <= 0) continue;
          store.insertRepayment(debtId, date, (amount * 100).round());
          repaymentCount++;
        }
      }
    }

    store.setImportedExcel();
    return ImportSummary(recurring: recurringCount, anchors: anchorCount, holidays: holidayCount, debts: debtCount, repayments: repaymentCount);
  }

  static String _text(CellValue? value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  static double _number(CellValue? value) {
    if (value == null) return 0;
    final raw = value.toString().replaceAll(',', '').replaceAll('£', '').trim();
    return double.tryParse(raw) ?? 0;
  }

  static int? _intOrNull(CellValue? value) {
    final n = _number(value);
    return n == 0 ? null : n.round();
  }

  static DateTime? _dateValue(CellValue? value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    final iso = DateTime.tryParse(raw);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);
    final serial = double.tryParse(raw);
    if (serial != null && serial > 0) {
      return DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
    }
    return null;
  }

  static String _normalizeFrequency(String value) {
    final v = value.toLowerCase();
    if (v.contains('4') && v.contains('week')) return 'every_4_weeks';
    return 'monthly';
  }

  static String _normalizeWorkingRule(String value) {
    final v = value.toLowerCase().trim();
    if (v.contains('last working')) return 'last_working_day';
    if (v.contains('first working')) return 'first_working_day';
    if (v.contains('previous working')) return 'previous_working_day';
    if (v.contains('next working')) return 'next_working_day';
    return 'exact';
  }
}
