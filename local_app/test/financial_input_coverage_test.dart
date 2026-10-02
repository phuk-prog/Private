import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/finance/financial_input.dart';

void main() {
  test(
    'financial parser covers empty, signs, range, and negative overflow',
    () {
      expect(parseFinancialAmount('   ').error, FinancialInputError.empty);
      expect(parseFinancialAmount('+1.20').minorUnits, 120);
      expect(parseFinancialAmount('1.').minorUnits, 100);
      expect(
        () => parseFinancialAmount('1', minorUnitDigits: -1),
        throwsRangeError,
      );
      expect(
        () => parseFinancialAmount('1', minorUnitDigits: 10),
        throwsRangeError,
      );
      expect(
        parseFinancialAmount(
          '-92233720368547758.08',
          allowNegative: true,
        ).error,
        FinancialInputError.overflow,
      );
    },
  );

  test(
    'financial formatter validates precision bounds and signed zero-digit values',
    () {
      expect(formatFinancialAmount(-7, minorUnitDigits: 0), '-7');
      expect(
        () => formatFinancialAmount(1, minorUnitDigits: -1),
        throwsRangeError,
      );
      expect(
        () => formatFinancialAmount(1, minorUnitDigits: 10),
        throwsRangeError,
      );
    },
  );

  test('financial error text covers every validation state', () {
    expect(
      financialInputErrorText(FinancialInputError.empty, fieldName: 'Rent'),
      'Rent is required.',
    );
    expect(
      financialInputErrorText(
        FinancialInputError.invalidFormat,
        fieldName: 'Rent',
      ),
      contains('digits and a decimal point'),
    );
    expect(
      financialInputErrorText(
        FinancialInputError.tooManyFractionDigits,
        fieldName: 'Count',
        minorUnitDigits: 0,
      ),
      'Count must be a whole number.',
    );
    expect(
      financialInputErrorText(
        FinancialInputError.negativeNotAllowed,
        fieldName: 'Rent',
      ),
      'Rent cannot be negative.',
    );
    expect(
      financialInputErrorText(
        FinancialInputError.zeroNotAllowed,
        fieldName: 'Rent',
      ),
      'Rent must be greater than zero.',
    );
    expect(
      financialInputErrorText(FinancialInputError.overflow, fieldName: 'Rent'),
      'Rent is too large.',
    );
    expect(financialInputErrorText(null), '');
  });
}
