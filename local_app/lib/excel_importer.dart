import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import 'database.dart';
import 'finance/financial_input.dart';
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

class ExcelImportValidationException extends FormatException {
  final List<String> issues;

  ExcelImportValidationException(List<String> issues)
      : issues=List<String>.unmodifiable(issues),
        super(
          'Workbook validation failed:\n'
          '${issues.map((issue)=>'• $issue').join('\n')}',
        );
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
    final issues=<String>[];

    final recurringSheet = excel.tables['Recurring Payments'];
    if (recurringSheet != null) {
      for (var row = 4; row < recurringSheet.maxRows; row++) {
        final values=[
          for(var column=0;column<=6;column++)
            recurringSheet
                .cell(CellIndex.indexByColumnRow(
                  columnIndex:column,
                  rowIndex:row,
                ))
                .value,
        ];
        if(values.every((value)=>_raw(value).isEmpty))continue;

        final rowLabel='Recurring Payments row ${row+1}';
        final issueStart=issues.length;
        final name=_raw(values[0]);
        if(name.isEmpty){
          issues.add('$rowLabel: Payment name is required.');
        }

        final amountCents=_moneyCents(
          values[1],
          issues,
          '$rowLabel amount',
          allowNegative:true,
          allowZero:false,
        );
        final frequency=_frequency(
          _raw(values[2]),
          issues,
          '$rowLabel frequency',
        );
        final dueDay=_dueDay(
          values[3],
          issues,
          '$rowLabel due day',
          required:frequency=='monthly',
        );
        final start=_dateValue(
          values[4],
          issues,
          '$rowLabel first payment date',
          required:frequency!=null&&frequency!='monthly',
        );
        final working=_workingRule(
          _raw(values[5]),
          issues,
          '$rowLabel working-day rule',
        );
        final active=_activeValue(
          _raw(values[6]),
          issues,
          '$rowLabel active flag',
        );

        if(frequency=='monthly'&&dueDay==null){
          // _dueDay already recorded the precise validation issue.
        }
        if(frequency!=null&&frequency!='monthly'&&start==null){
          // _dateValue already recorded the precise validation issue.
        }

        if(issues.length==issueStart &&
            amountCents!=null &&
            frequency!=null &&
            working!=null &&
            active!=null){
          recurring.add(
            RecurringPayment(
              name:name,
              amountCents:amountCents,
              frequency:frequency,
              dueDay:frequency=='monthly'?dueDay:null,
              startDate:start,
              workingDayRule:working,
              active:active,
            ),
          );
        }
      }
    }

    final correctionSheet = excel.tables['Balance Correction'];
    if (correctionSheet != null) {
      for (var row = 4; row < correctionSheet.maxRows; row++) {
        final dateValue=correctionSheet
            .cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:row))
            .value;
        final balanceValue=correctionSheet
            .cell(CellIndex.indexByColumnRow(columnIndex:3,rowIndex:row))
            .value;
        if(_raw(dateValue).isEmpty&&_raw(balanceValue).isEmpty)continue;

        final rowLabel='Balance Correction row ${row+1}';
        final issueStart=issues.length;
        final date=_dateValue(
          dateValue,
          issues,
          '$rowLabel date',
          required:true,
        );
        final combined=_moneyCents(
          balanceValue,
          issues,
          '$rowLabel combined balance',
          allowNegative:true,
          allowZero:true,
        );
        if(date!=null&&_isFutureDay(date)){
          issues.add(
            '$rowLabel date cannot be in the future for a trusted real balance.',
          );
        }

        if(issues.length==issueStart&&date!=null&&combined!=null){
          anchors.add(
            BalanceAnchor(
              date:date,
              totalCents:combined,
              note:'Imported from original Money Calendar',
            ),
          );
        }
      }
    }

    final holidaySheet = excel.tables['Bank Holidays'];
    if (holidaySheet != null) {
      for (var row = 2; row < holidaySheet.maxRows; row++) {
        final dateValue=holidaySheet
            .cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:row))
            .value;
        final nameValue=holidaySheet
            .cell(CellIndex.indexByColumnRow(columnIndex:1,rowIndex:row))
            .value;
        if(_raw(dateValue).isEmpty&&_raw(nameValue).isEmpty)continue;

        final rowLabel='Bank Holidays row ${row+1}';
        final issueStart=issues.length;
        final date=_dateValue(
          dateValue,
          issues,
          '$rowLabel date',
          required:true,
        );
        final name=_raw(nameValue);
        if(issues.length==issueStart&&date!=null){
          holidays.add(
            _HolidayImport(
              date,
              name.isEmpty?'Bank holiday':name,
            ),
          );
        }
      }
    }

    final repaymentSheet = excel.tables['Repayments'];
    if (repaymentSheet != null) {
      final totalValue=repaymentSheet
          .cell(CellIndex.indexByColumnRow(columnIndex:1,rowIndex:2))
          .value;
      final defaultValue=repaymentSheet
          .cell(CellIndex.indexByColumnRow(columnIndex:3,rowIndex:2))
          .value;
      final hasDebtHeader=
          _raw(totalValue).isNotEmpty||_raw(defaultValue).isNotEmpty;

      int? totalBorrowed;
      int? defaultPayment;
      if(hasDebtHeader){
        totalBorrowed=_moneyCents(
          totalValue,
          issues,
          'Repayments row 3 total borrowed',
          allowNegative:false,
          allowZero:false,
        );
        defaultPayment=_moneyCents(
          defaultValue,
          issues,
          'Repayments row 3 default payment',
          allowNegative:false,
          allowZero:false,
        );
      }

      final repayments=<DebtRepayment>[];
      for (var row = 7; row < repaymentSheet.maxRows; row++) {
        final dateValue=repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex:0,rowIndex:row))
            .value;
        final amountValue=repaymentSheet
            .cell(CellIndex.indexByColumnRow(columnIndex:1,rowIndex:row))
            .value;
        if(_raw(dateValue).isEmpty&&_raw(amountValue).isEmpty)continue;

        final rowLabel='Repayments row ${row+1}';
        final issueStart=issues.length;
        final date=_dateValue(
          dateValue,
          issues,
          '$rowLabel date',
          required:true,
        );
        final amount=_moneyCents(
          amountValue,
          issues,
          '$rowLabel amount',
          allowNegative:false,
          allowZero:false,
        );
        if(date!=null&&_isFutureDay(date)){
          issues.add(
            '$rowLabel is future-dated and cannot be imported as an actual recorded payment.',
          );
        }
        if(issues.length==issueStart&&date!=null&&amount!=null){
          repayments.add(
            DebtRepayment(
              date:date,
              amountCents:amount,
            ),
          );
        }
      }

      if(hasDebtHeader&&totalBorrowed!=null&&defaultPayment!=null){
        final sorted=[...repayments]..sort((a,b)=>a.date.compareTo(b.date));
        debts.add(
          _DebtImport(
            name:'Borrowed balance',
            originalBalanceCents:totalBorrowed,
            defaultPaymentCents:defaultPayment,
            paymentStartDate:
                sorted.isNotEmpty?sorted.first.date:_today(),
            repayments:sorted,
          ),
        );
      }else if(!hasDebtHeader&&repayments.isNotEmpty){
        issues.add(
          'Repayments row 3: total borrowed and default payment are required '
          'when repayment rows are present.',
        );
      }
    }

    if(issues.isNotEmpty){
      throw ExcelImportValidationException(issues);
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

  static String _raw(CellValue? value) =>
      value?.toString().trim() ?? '';

  static int? _moneyCents(
    CellValue? value,
    List<String> issues,
    String field, {
    required bool allowNegative,
    required bool allowZero,
  }) {
    final result=parseFinancialAmount(
      _raw(value),
      allowNegative:allowNegative,
      allowZero:allowZero,
    );
    if(result.isValid)return result.minorUnits;
    issues.add(
      '${financialInputErrorText(result.error,fieldName:field)} '
      'Use plain digits with at most two decimal places.',
    );
    return null;
  }

  static int? _dueDay(
    CellValue? value,
    List<String> issues,
    String field, {
    required bool required,
  }) {
    final raw=_raw(value);
    if(raw.isEmpty){
      if(required)issues.add('$field is required for a monthly payment.');
      return null;
    }
    final parsed=int.tryParse(raw);
    if(parsed==null||parsed<1||parsed>31){
      issues.add('$field must be a whole number from 1 to 31.');
      return null;
    }
    return parsed;
  }

  static DateTime? _dateValue(
    CellValue? value,
    List<String> issues,
    String field, {
    required bool required,
  }) {
    final raw=_raw(value);
    if(raw.isEmpty){
      if(required)issues.add('$field is required.');
      return null;
    }

    final iso=DateTime.tryParse(raw);
    if(iso!=null)return DateTime(iso.year,iso.month,iso.day);

    final serial=double.tryParse(raw);
    if(serial!=null&&serial>0&&serial==serial.floorToDouble()){
      final date=DateTime(1899,12,30).add(Duration(days:serial.toInt()));
      return DateTime(date.year,date.month,date.day);
    }

    issues.add(
      '$field is not a recognised calendar date. '
      'Use an Excel date or an ISO date such as 2026-09-26.',
    );
    return null;
  }

  static String? _frequency(
    String value,
    List<String> issues,
    String field,
  ) {
    final v=value.toLowerCase().trim().replaceAll('_',' ');
    if(v=='monthly'||v=='month')return 'monthly';
    if(v=='weekly'||v=='week')return 'weekly';
    if(v=='every 2 weeks'||v=='every two weeks'||
        v=='fortnightly'||v=='two weekly'){
      return 'every_2_weeks';
    }
    if(v=='every 4 weeks'||v=='every four weeks'||v=='four weekly'){
      return 'every_4_weeks';
    }
    if(v=='quarterly'||v=='quarter')return 'quarterly';
    if(v=='yearly'||v=='annually'||v=='annual'||v=='year'){
      return 'yearly';
    }
    issues.add(
      '$field is unsupported: "${value.isEmpty?'blank':value}". '
      'Use weekly, every 2 weeks, monthly, every 4 weeks, quarterly or yearly.',
    );
    return null;
  }

  static String? _workingRule(
    String value,
    List<String> issues,
    String field,
  ) {
    final v=value.toLowerCase().trim().replaceAll('_',' ');
    if(v.isEmpty||v=='exact'||v=='exact date'||v=='none')return 'exact';
    if(v=='last working day')return 'last_working_day';
    if(v=='first working day')return 'first_working_day';
    if(v=='previous working day')return 'previous_working_day';
    if(v=='next working day')return 'next_working_day';
    issues.add(
      '$field is unsupported: "$value". '
      'Use exact, next working day, previous working day, '
      'first working day or last working day.',
    );
    return null;
  }

  static bool? _activeValue(
    String value,
    List<String> issues,
    String field,
  ) {
    final v=value.toLowerCase().trim();
    if(v.isEmpty||v=='yes'||v=='true'||v=='1'||v=='active')return true;
    if(v=='no'||v=='false'||v=='0'||v=='inactive')return false;
    issues.add('$field must be Yes or No.');
    return null;
  }

  static DateTime _today(){
    final now=DateTime.now();
    return DateTime(now.year,now.month,now.day);
  }

  static bool _isFutureDay(DateTime date)=>date.isAfter(_today());
}
