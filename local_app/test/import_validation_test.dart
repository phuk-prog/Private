import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/finance/import_validation.dart';

void main() {
  test('import money uses exact minor units and rejects excess precision', () {
    expect(
      parseImportedMoney(
        '£1,234.56',
        sheet:'Recurring Payments',
        row:5,
        field:'Amount',
      ),
      123456,
    );
    expect(
      ()=>parseImportedMoney(
        '1.001',
        sheet:'Recurring Payments',
        row:6,
        field:'Amount',
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('import money rejects unsupported currency symbols', () {
    expect(
      ()=>parseImportedMoney(
        '€10.00',
        sheet:'Recurring Payments',
        row:5,
        field:'Amount',
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('unknown frequency does not silently become monthly', () {
    expect(
      ()=>normalizeImportedFrequency(
        'sometimes',
        sheet:'Recurring Payments',
        row:5,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('unknown working-day rule does not silently become exact', () {
    expect(
      ()=>normalizeImportedWorkingRule(
        'nearest nice day',
        sheet:'Recurring Payments',
        row:5,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('monthly due day is bounded to calendar days', () {
    expect(
      parseImportedDueDay(
        '31',
        sheet:'Recurring Payments',
        row:5,
        required:true,
      ),
      31,
    );
    expect(
      ()=>parseImportedDueDay(
        '32',
        sheet:'Recurring Payments',
        row:5,
        required:true,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });
}
