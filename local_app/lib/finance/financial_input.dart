const int _maxSqliteInteger = 9223372036854775807;

enum FinancialInputError {
  empty,
  invalidFormat,
  tooManyFractionDigits,
  negativeNotAllowed,
  zeroNotAllowed,
  overflow,
}

class FinancialAmountParseResult {
  const FinancialAmountParseResult._({this.minorUnits, this.error});

  const FinancialAmountParseResult.valid(int minorUnits)
    : this._(minorUnits: minorUnits);

  const FinancialAmountParseResult.invalid(FinancialInputError error)
    : this._(error: error);

  final int? minorUnits;
  final FinancialInputError? error;

  bool get isValid => minorUnits != null && error == null;
}

FinancialAmountParseResult parseFinancialAmount(
  String input, {
  int minorUnitDigits = 2,
  bool allowNegative = false,
  bool allowZero = true,
}) {
  if (minorUnitDigits < 0 || minorUnitDigits > 9) {
    throw RangeError.range(minorUnitDigits, 0, 9, 'minorUnitDigits');
  }

  final raw = input.trim();
  if (raw.isEmpty) {
    return const FinancialAmountParseResult.invalid(FinancialInputError.empty);
  }

  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(raw);
  if (match == null) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.invalidFormat,
    );
  }

  final sign = match.group(1) ?? '';
  final fraction = match.group(3) ?? '';
  if (fraction.length > minorUnitDigits) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.tooManyFractionDigits,
    );
  }
  if (minorUnitDigits == 0 && match.group(3) != null) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.tooManyFractionDigits,
    );
  }

  final whole = BigInt.parse(match.group(2)!);
  final scale = BigInt.from(10).pow(minorUnitDigits);
  final paddedFraction = fraction.padRight(minorUnitDigits, '0');
  final fractionValue = paddedFraction.isEmpty
      ? BigInt.zero
      : BigInt.parse(paddedFraction);

  var value = (whole * scale) + fractionValue;
  if (sign == '-') {
    value = -value;
  }

  if (value.isNegative && !allowNegative) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.negativeNotAllowed,
    );
  }
  if (value == BigInt.zero && !allowZero) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.zeroNotAllowed,
    );
  }

  final max = BigInt.from(_maxSqliteInteger);
  if (value > max || value < -max) {
    return const FinancialAmountParseResult.invalid(
      FinancialInputError.overflow,
    );
  }

  return FinancialAmountParseResult.valid(value.toInt());
}

String formatFinancialAmount(int minorUnits, {int minorUnitDigits = 2}) {
  if (minorUnitDigits < 0 || minorUnitDigits > 9) {
    throw RangeError.range(minorUnitDigits, 0, 9, 'minorUnitDigits');
  }

  final negative = minorUnits < 0;
  final absolute = BigInt.from(minorUnits).abs();
  if (minorUnitDigits == 0) {
    return '${negative ? '-' : ''}$absolute';
  }

  final scale = BigInt.from(10).pow(minorUnitDigits);
  final whole = absolute ~/ scale;
  final fraction = (absolute % scale).toString().padLeft(minorUnitDigits, '0');
  return '${negative ? '-' : ''}$whole.$fraction';
}

String financialInputErrorText(
  FinancialInputError? error, {
  String fieldName = 'Amount',
  int minorUnitDigits = 2,
}) {
  switch (error) {
    case FinancialInputError.empty:
      return '$fieldName is required.';
    case FinancialInputError.invalidFormat:
      return 'Enter $fieldName using digits and a decimal point only.';
    case FinancialInputError.tooManyFractionDigits:
      return minorUnitDigits == 0
          ? '$fieldName must be a whole number.'
          : '$fieldName can have at most $minorUnitDigits decimal places.';
    case FinancialInputError.negativeNotAllowed:
      return '$fieldName cannot be negative.';
    case FinancialInputError.zeroNotAllowed:
      return '$fieldName must be greater than zero.';
    case FinancialInputError.overflow:
      return '$fieldName is too large.';
    case null:
      return '';
  }
}
