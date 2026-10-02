import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel_plus/excel_plus.dart';

import 'database.dart';
import 'finance/import_validation.dart';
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
    repayments: debts.fold<int>(0, (sum, debt) => sum + debt.repayments.length),
  );

  ImportSummary apply(LocalDatabase store) {
    return store.replaceFinancialDataAtomically(() {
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
  }
}

class ExcelImporter {
  static const int maxWorkbookBytes = 25 * 1024 * 1024;
  static const int maxExpandedWorkbookBytes = 128 * 1024 * 1024;
  static const int maxZipEntries = 4096;
  static const int maxWorksheets = 32;
  static const int maxRowsPerSheet = 20000;
  static const int maxColumnsPerSheet = 128;
  static const int maxWorkbookCells = 500000;

  static Future<PreparedExcelImport> prepareMoneyCalendar(
    Uint8List bytes,
  ) async {
    _preflightContainer(bytes);
    final excel = await Excel.decodeBytesAsync(bytes);
    _validateWorkbookShape(excel);
    return _prepare(excel);
  }

  static void _preflightContainer(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxWorkbookBytes) {
      throw const FormatException(
        'Workbook exceeds the safe compressed-size limit.',
      );
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('Workbook is not a readable XLSX container.');
    }

    try {
      if (archive.length > maxZipEntries) {
        throw const FormatException(
          'Workbook contains too many internal files to import safely.',
        );
      }

      var expanded = 0;
      final names = <String>{};
      for (final entry in archive) {
        names.add(entry.name);
        if (!entry.isFile) continue;
        if (entry.size < 0 || entry.size > maxExpandedWorkbookBytes) {
          throw const FormatException(
            'Workbook contains an oversized internal file.',
          );
        }
        expanded += entry.size;
        if (expanded > maxExpandedWorkbookBytes) {
          throw const FormatException(
            'Workbook expands beyond the safe import limit.',
          );
        }
      }

      if (!names.contains('[Content_Types].xml') ||
          !names.contains('xl/workbook.xml')) {
        throw const FormatException(
          'Workbook is missing required XLSX structure.',
        );
      }
    } finally {
      archive.clearSync();
    }
  }

  static void _validateWorkbookShape(Excel excel) {
    if (excel.tables.length > maxWorksheets) {
      throw const FormatException(
        'Workbook contains too many worksheets to import safely.',
      );
    }

    var totalCells = 0;
    for (final entry in excel.tables.entries) {
      final rows = entry.value.maxRows;
      final columns = entry.value.maxColumns;
      if (rows > maxRowsPerSheet) {
        throw FormatException(
          'Worksheet "${entry.key}" contains too many rows.',
        );
      }
      if (columns > maxColumnsPerSheet) {
        throw FormatException(
          'Worksheet "${entry.key}" contains too many columns.',
        );
      }
      totalCells += rows * columns;
      if (totalCells > maxWorkbookCells) {
        throw const FormatException(
          'Workbook contains too many populated cells to import safely.',
        );
      }
    }
  }

  static PreparedExcelImport _prepare(Excel excel) {
    final recurring = <RecurringPayment>[];
    final anchors = <BalanceAnchor>[];
    final holidays = <_HolidayImport>[];
    final debts = <_DebtImport>[];
    final errors = <String>[];

    void recordError(Object error) {
      errors.add(error.toString());
    }

    final recurringSheet = excel.tables['Recurring Payments'];
    if (recurringSheet != null) {
      for (var row = 4; row < recurringSheet.maxRows; row++) {
        final displayRow = row + 1;
        final name = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
              .value,
        );
        final amountRaw = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
              .value,
        );
        final frequencyRaw = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: row))
              .value,
        );
        final dueDayRaw = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
              .value,
        );
        final startValue = recurringSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: row))
            .value;
        final startRaw = _text(startValue);
        final workingRaw = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: row))
              .value,
        );
        final activeRaw = _text(
          recurringSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: row))
              .value,
        );

        final rowHasData = <String>[
          name,
          amountRaw,
          frequencyRaw,
          dueDayRaw,
          startRaw,
          workingRaw,
          activeRaw,
        ].any((value) => value.isNotEmpty);
        if (!rowHasData) continue;
        var rowValid = true;
        if (name.isEmpty) {
          errors.add(
            'Recurring Payments row $displayRow: Payment name is required.',
          );
          rowValid = false;
        }

        int? amountCents;
        try {
          amountCents = parseImportedMoney(
            amountRaw,
            sheet: 'Recurring Payments',
            row: displayRow,
            field: 'Amount',
            allowZero: false,
          );
        } catch (error) {
          recordError(error);
          rowValid = false;
        }

        String? frequency;
        try {
          frequency = normalizeImportedFrequency(
            frequencyRaw,
            sheet: 'Recurring Payments',
            row: displayRow,
          );
        } catch (error) {
          recordError(error);
          rowValid = false;
        }

        String? working;
        try {
          working = normalizeImportedWorkingRule(
            workingRaw,
            sheet: 'Recurring Payments',
            row: displayRow,
          );
        } catch (error) {
          recordError(error);
          rowValid = false;
        }

        int? dueDay;
        try {
          dueDay = parseImportedDueDay(
            dueDayRaw,
            sheet: 'Recurring Payments',
            row: displayRow,
            required: frequency == 'monthly',
          );
        } catch (error) {
          recordError(error);
          rowValid = false;
        }

        final startDate = _dateValue(startValue);
        if (startRaw.isNotEmpty && startDate == null) {
          errors.add(
            'Recurring Payments row $displayRow: Start date is invalid.',
          );
          rowValid = false;
        }

        bool? active;
        try {
          active = parseImportedActive(
            activeRaw,
            sheet: 'Recurring Payments',
            row: displayRow,
          );
        } catch (error) {
          recordError(error);
          rowValid = false;
        }

        if (frequency != null) {
          try {
            validateImportedRecurringSchedule(
              frequency: frequency,
              dueDay: dueDay,
              dueDayProvided: dueDayRaw.isNotEmpty,
              startDate: startDate,
              sheet: 'Recurring Payments',
              row: displayRow,
            );
          } catch (error) {
            recordError(error);
            rowValid = false;
          }
        }

        if (rowValid &&
            amountCents != null &&
            frequency != null &&
            working != null &&
            active != null) {
          recurring.add(
            RecurringPayment(
              name: name,
              amountCents: amountCents,
              frequency: frequency,
              dueDay: dueDay,
              startDate: startDate,
              workingDayRule: working,
              active: active,
            ),
          );
        }
      }
    }

    final correctionSheet = excel.tables['Balance Correction'];
    if (correctionSheet != null) {
      for (var row = 4; row < correctionSheet.maxRows; row++) {
        final displayRow = row + 1;
        final dateValue = correctionSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
            .value;
        final dateRaw = _text(dateValue);
        final amountRaw = _text(
          correctionSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
              .value,
        );
        if (dateRaw.isEmpty && amountRaw.isEmpty) continue;
        try {
          final date = _dateValue(dateValue);
          if (date == null) {
            throw ImportFieldException(
              'Balance Correction row $displayRow: date is invalid.',
            );
          }
          final totalCents = parseImportedMoney(
            amountRaw,
            sheet: 'Balance Correction',
            row: displayRow,
            field: 'Combined balance',
          );
          anchors.add(
            BalanceAnchor(
              date: date,
              totalCents: totalCents,
              note: 'Imported from original Money Calendar',
            ),
          );
        } catch (error) {
          recordError(error);
        }
      }
    }

    final holidaySheet = excel.tables['Bank Holidays'];
    if (holidaySheet != null) {
      for (var row = 2; row < holidaySheet.maxRows; row++) {
        final displayRow = row + 1;
        final dateValue = holidaySheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
            .value;
        final dateRaw = _text(dateValue);
        final name = _text(
          holidaySheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
              .value,
        );
        if (dateRaw.isEmpty && name.isEmpty) continue;
        final date = _dateValue(dateValue);
        if (date == null) {
          errors.add('Bank Holidays row $displayRow: date is invalid.');
          continue;
        }
        holidays.add(
          _HolidayImport(date, name.isEmpty ? 'Bank holiday' : name),
        );
      }
    }

    final repaymentSheet = excel.tables['Repayments'];
    if (repaymentSheet != null) {
      final totalRaw = _text(
        repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 2))
            .value,
      );
      final defaultRaw = _text(
        repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2))
            .value,
      );
      if (totalRaw.isNotEmpty || defaultRaw.isNotEmpty) {
        try {
          final totalBorrowed = parseImportedMoney(
            totalRaw,
            sheet: 'Repayments',
            row: 3,
            field: 'Total borrowed',
            allowZero: false,
            allowNegative: false,
          );
          final defaultPayment = parseImportedMoney(
            defaultRaw,
            sheet: 'Repayments',
            row: 3,
            field: 'Default payment',
            allowZero: false,
            allowNegative: false,
          );
          final repayments = <DebtRepayment>[];
          for (var row = 7; row < repaymentSheet.maxRows; row++) {
            final displayRow = row + 1;
            final dateValue = repaymentSheet
                .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
                .value;
            final dateRaw = _text(dateValue);
            final amountRaw = _text(
              repaymentSheet
                  .cell(
                    CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row),
                  )
                  .value,
            );
            if (dateRaw.isEmpty && amountRaw.isEmpty) continue;
            try {
              final date = _dateValue(dateValue);
              if (date == null) {
                throw ImportFieldException(
                  'Repayments row $displayRow: payment date is invalid.',
                );
              }
              final amountCents = parseImportedMoney(
                amountRaw,
                sheet: 'Repayments',
                row: displayRow,
                field: 'Payment amount',
                allowZero: false,
                allowNegative: false,
              );
              repayments.add(
                DebtRepayment(date: date, amountCents: amountCents),
              );
            } catch (error) {
              recordError(error);
            }
          }
          if (errors
              .where((error) => error.startsWith('Repayments row '))
              .isEmpty) {
            final start = repayments.isNotEmpty
                ? repayments.first.date
                : DateTime.now();
            debts.add(
              _DebtImport(
                name: 'Borrowed balance',
                originalBalanceCents: totalBorrowed,
                defaultPaymentCents: defaultPayment,
                paymentStartDate: start,
                repayments: repayments,
              ),
            );
          }
        } catch (error) {
          recordError(error);
        }
      }
    }

    if (errors.isNotEmpty) {
      throw FormatException(
        'Import validation failed:\n- ' + errors.join('\n- '),
      );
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

  static DateTime? _dateValue(CellValue? value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    final iso = DateTime.tryParse(raw);
    if (iso != null) {
      final explicitDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
      if (explicitDate != null) {
        final expectedYear = int.parse(explicitDate.group(1)!);
        final expectedMonth = int.parse(explicitDate.group(2)!);
        final expectedDay = int.parse(explicitDate.group(3)!);
        if (iso.year != expectedYear ||
            iso.month != expectedMonth ||
            iso.day != expectedDay) {
          return null;
        }
      }
      return DateTime(iso.year, iso.month, iso.day);
    }
    final serial = double.tryParse(raw);
    if (serial != null && serial > 0) {
      return DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
    }
    return null;
  }
}
