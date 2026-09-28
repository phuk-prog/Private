import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/finance/import_validation.dart';

void main() {
  test('import money uses exact minor units and rejects excess precision', () {
    expect(
      parseImportedMoney(
        '£1,234.56',
        sheet: 'Recurring Payments',
        row: 5,
        field: 'Amount',
      ),
      123456,
    );
    expect(
      () => parseImportedMoney(
        '1.001',
        sheet: 'Recurring Payments',
        row: 6,
        field: 'Amount',
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('import money rejects unsupported currency symbols', () {
    expect(
      () => parseImportedMoney(
        '€10.00',
        sheet: 'Recurring Payments',
        row: 5,
        field: 'Amount',
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('unknown frequency does not silently become monthly', () {
    expect(
      () => normalizeImportedFrequency(
        'sometimes',
        sheet: 'Recurring Payments',
        row: 5,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('unknown working-day rule does not silently become exact', () {
    expect(
      () => normalizeImportedWorkingRule(
        'nearest nice day',
        sheet: 'Recurring Payments',
        row: 5,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('monthly due day is bounded to calendar days', () {
    expect(
      parseImportedDueDay(
        '31',
        sheet: 'Recurring Payments',
        row: 5,
        required: true,
      ),
      31,
    );
    expect(
      () => parseImportedDueDay(
        '32',
        sheet: 'Recurring Payments',
        row: 5,
        required: true,
      ),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('active flag rejects ambiguous values instead of assuming active', () {
    expect(parseImportedActive('', sheet: 'Recurring Payments', row: 5), true);
    expect(
      parseImportedActive('No', sheet: 'Recurring Payments', row: 5),
      false,
    );
    expect(
      () => parseImportedActive('Maybe', sheet: 'Recurring Payments', row: 5),
      throwsA(isA<ImportFieldException>()),
    );
  });

  test('non-monthly schedules require start anchor and reject due day', () {
    expect(
      () => validateImportedRecurringSchedule(
        frequency: 'weekly',
        dueDay: null,
        dueDayProvided: false,
        startDate: null,
        sheet: 'Recurring Payments',
        row: 5,
      ),
      throwsA(isA<ImportFieldException>()),
    );
    expect(
      () => validateImportedRecurringSchedule(
        frequency: 'weekly',
        dueDay: 12,
        dueDayProvided: true,
        startDate: DateTime(2026, 9, 12),
        sheet: 'Recurring Payments',
        row: 6,
      ),
      throwsA(isA<ImportFieldException>()),
    );
    expect(
      () => validateImportedRecurringSchedule(
        frequency: 'weekly',
        dueDay: null,
        dueDayProvided: false,
        startDate: DateTime(2026, 9, 12),
        sheet: 'Recurring Payments',
        row: 7,
      ),
      returnsNormally,
    );
  });
}
