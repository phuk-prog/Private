import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/finance/financial_input.dart';

void main() {
  group('parseFinancialAmount', () {
    test('parses whole and decimal values exactly', () {
      expect(parseFinancialAmount('12').minorUnits, 1200);
      expect(parseFinancialAmount('12.3').minorUnits, 1230);
      expect(parseFinancialAmount('12.34').minorUnits, 1234);
      expect(parseFinancialAmount('0.10').minorUnits, 10);
      expect(parseFinancialAmount('  5.00  ').minorUnits, 500);
    });

    test('does not silently round excess fractional digits', () {
      final result = parseFinancialAmount('1.005');
      expect(result.isValid, isFalse);
      expect(result.error, FinancialInputError.tooManyFractionDigits);
    });

    test('rejects grouping separators and currency symbols', () {
      expect(
        parseFinancialAmount('1,000.00').error,
        FinancialInputError.invalidFormat,
      );
      expect(
        parseFinancialAmount('£10.00').error,
        FinancialInputError.invalidFormat,
      );
    });

    test('enforces negative and zero policies', () {
      expect(
        parseFinancialAmount('-1.00').error,
        FinancialInputError.negativeNotAllowed,
      );
      expect(
        parseFinancialAmount('0', allowZero: false).error,
        FinancialInputError.zeroNotAllowed,
      );
      expect(
        parseFinancialAmount('-1.00', allowNegative: true).minorUnits,
        -100,
      );
    });

    test('supports currencies with different minor-unit digits', () {
      expect(
        parseFinancialAmount('123', minorUnitDigits: 0).minorUnits,
        123,
      );
      expect(
        parseFinancialAmount('1.234', minorUnitDigits: 3).minorUnits,
        1234,
      );
      expect(
        parseFinancialAmount('1.2', minorUnitDigits: 3).minorUnits,
        1200,
      );
      expect(
        parseFinancialAmount('123.0', minorUnitDigits: 0).error,
        FinancialInputError.tooManyFractionDigits,
      );
    });

    test('rejects values outside SQLite integer range', () {
      expect(
        parseFinancialAmount('92233720368547758.08').error,
        FinancialInputError.overflow,
      );
    });
  });

  group('formatFinancialAmount', () {
    test('formats without floating point conversion', () {
      expect(formatFinancialAmount(1234), '12.34');
      expect(formatFinancialAmount(-5), '-0.05');
      expect(formatFinancialAmount(7, minorUnitDigits: 0), '7');
      expect(formatFinancialAmount(1234, minorUnitDigits: 3), '1.234');
    });
  });

  group('financialInputErrorText', () {
    test('returns a clear field-specific message', () {
      expect(
        financialInputErrorText(
          FinancialInputError.tooManyFractionDigits,
          fieldName: 'Payment',
        ),
        'Payment can have at most 2 decimal places.',
      );
    });
  });
}
