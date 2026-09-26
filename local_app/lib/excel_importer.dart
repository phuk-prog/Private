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

  const ImportSummary({
    required this.recurring,
    required this.anchors,
    required this.holidays,
    required this.debts,
    required this.repayments,
  });
}

class _HolidayImport {
  final DateTime date;
  final String name;
  const _HolidayImport(this.date, this.name);
}

class _DebtImport {
  final String name;
  final int originalBalanceCents;
  final int defaultPaymentCents;
  final DateTime paymentStartDate;
  final List<DebtRepayment> repayments;

  const _DebtImport({
    required this.name,
    required this.originalBalanceCents,
    required this.defaultPaymentCents,
    required this.paymentStartDate,
    required this.repayments,
  });
}

class PreparedExcelImport {
  final List<RecurringPayment> recurring;
  final List<BalanceAnchor> anchors;
  final List<_HolidayImport> holidays;
  final List<_DebtImport> debts;

  const PreparedExcelImport({
    required this.recurring,
    required this.anchors,
    required this.holidays,
    required this.debts,
  });

  ImportSummary get summary => ImportSummary(
        recurring: recurring.length,
        anchors: anchors.length,
        holidays: holidays.length,
        debts: debts.length,
        repayments:
            debts.fold<int>(0, (sum, debt) => sum + debt.repayments.length),
      );

  ImportSummary apply(LocalDatabase store) {
    final result=store.runAtomicFinancialReplacement<ImportSummary>((){
      store.clearFinancialData();

      for (final payment in recurring) {
        store.addRecurring(payment);
      }
      for (final holiday in holidays) {
        store.insertHoliday(holiday.date, holiday.name);
      }
      for (final anchor in anchors) {
        store.addAnchor(anchor);
      }
      for (final debt in debts) {
        final debtId = store.insertDebt(
          debt.name,
          debt.originalBalanceCents,
          debt.defaultPaymentCents,
          paymentStartDate: debt.paymentStartDate,
        );
        for (final repayment in debt.repayments) {
          store.insertRepayment(
            debtId,
            repayment.date,
            repayment.amountCents,
            status: repayment.status,
          );
        }
      }

      store.setImportedExcel();
      return summary;
    });
    store.refreshFinancialSnapshot();
    return result;
  }
}

class ExcelImporter {
  static Future<PreparedExcelImport> prepareMoneyCalendar(
    Uint8List bytes,
  ) async {
    final excel = await Excel.decodeBytesAsync(bytes);
    return _prepare(excel);
  }

  static PreparedExcelImport _prepare(Excel excel) {
    final recurring = <RecurringPayment>[];
    final anchors = <BalanceAnchor>[];
    final holidays = <_HolidayImport>[];
    final debts = <_DebtImport>[];

    final recurringSheet = excel.tables['Recurring Payments'];
    if (recurringSheet != null) {
      for (var row = 4; row < recurringSheet.maxRows; row++) {
        final name = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
              .value,
        );
        if (name.isEmpty) continue;

        final amount = _number(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
              .value,
        );
        final frequency = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: row))
              .value,
        );
        final dueDay = _intOrNull(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
              .value,
        );
        final start = _dateValue(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: row))
              .value,
        );
        final working = _normalizeWorkingRule(
          _text(
            recurringSheet
                .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: row))
                .value,
          ),
        );
        final active = _text(
              recurringSheet
                  .cell(CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: row))
                  .value,
            ).toLowerCase() !=
            'no';

        recurring.add(
          RecurringPayment(
            name: name,
            amountCents: (amount * 100).round(),
            frequency: _normalizeFrequency(frequency),
            dueDay: dueDay,
            startDate: start,
            workingDayRule: working,
            active: active,
          ),
        );
      }
    }

    final correctionSheet = excel.tables['Balance Correction'];
    if (correctionSheet != null) {
      for (var row = 4; row < correctionSheet.maxRows; row++) {
        final date = _dateValue(
          correctionSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
              .value,
        );
        if (date == null) continue;
        final combined = _number(
          correctionSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
              .value,
        );
        anchors.add(
          BalanceAnchor(
            date: date,
            totalCents: (combined * 100).round(),
            note: 'Imported from original Money Calendar',
          ),
        );
      }
    }

    final holidaySheet = excel.tables['Bank Holidays'];
    if (holidaySheet != null) {
      for (var row = 2; row < holidaySheet.maxRows; row++) {
        final date = _dateValue(
          holidaySheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
              .value,
        );
        if (date == null) continue;
        final name = _text(
          holidaySheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
              .value,
        );
        holidays.add(
          _HolidayImport(date, name.isEmpty ? 'Bank holiday' : name),
        );
      }
    }

    final repaymentSheet = excel.tables['Repayments'];
    if (repaymentSheet != null) {
      final totalBorrowed = _number(
        repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 2))
            .value,
      );
      final defaultPayment = _number(
        repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2))
            .value,
      );
      if (totalBorrowed > 0) {
        final repayments = <DebtRepayment>[];
        for (var row = 7; row < repaymentSheet.maxRows; row++) {
          final date = _dateValue(
            repaymentSheet
                .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
                .value,
          );
          final amount = _number(
            repaymentSheet
                .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
                .value,
          );
          if (date == null || amount <= 0) continue;
          repayments.add(
            DebtRepayment(
              date: date,
              amountCents: (amount * 100).round(),
            ),
          );
        }
        final start = repayments.isNotEmpty
            ? repayments.first.date
            : DateTime.now();
        debts.add(
          _DebtImport(
            name: 'Borrowed balance',
            originalBalanceCents: (totalBorrowed * 100).round(),
            defaultPaymentCents: (defaultPayment * 100).round(),
            paymentStartDate: start,
            repayments: repayments,
          ),
        );
      }
    }

    if (recurring.isEmpty &&
        anchors.isEmpty &&
        holidays.isEmpty &&
        debts.isEmpty) {
      throw const FormatException(
        'No recognised Money Calendar data was found in this workbook.',
      );
    }

    return PreparedExcelImport(
      recurring: recurring,
      anchors: anchors,
      holidays: holidays,
      debts: debts,
    );
  }

  static String _text(CellValue? value) {
    if (value == null) return '';
    return value.toString().trim();
  }

  static double _number(CellValue? value) {
    if (value == null) return 0;
    final raw =
        value.toString().replaceAll(',', '').replaceAll('£', '').trim();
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
    if (v.contains('2') && v.contains('week')) return 'every_2_weeks';
    if (v.contains('week')) return 'weekly';
    if (v.contains('quarter')) return 'quarterly';
    if (v.contains('year')) return 'yearly';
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
