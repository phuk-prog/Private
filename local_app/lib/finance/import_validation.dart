import 'financial_input.dart';

class ImportFieldException implements Exception {
  final String message;
  const ImportFieldException(this.message);

  @override
  String toString() => message;
}

int parseImportedMoney(
  String raw, {
  required String sheet,
  required int row,
  required String field,
  bool allowZero = true,
  bool allowNegative = true,
}) {
  var value = raw.trim();
  if (value.contains('€') || value.contains(String.fromCharCode(36))) {
    throw ImportFieldException(
      '$sheet row $row: $field uses an unsupported currency symbol.',
    );
  }
  value = value.replaceAll(',', '').replaceAll('£', '').trim();
  final parsed = parseFinancialAmount(
    value,
    allowNegative: allowNegative,
    allowZero: allowZero,
  );
  if (!parsed.isValid) {
    throw ImportFieldException(
      '$sheet row $row: $field is not a valid exact money amount.',
    );
  }
  return parsed.minorUnits!;
}

String normalizeImportedFrequency(
  String raw, {
  required String sheet,
  required int row,
}) {
  final value = raw.trim().toLowerCase().replaceAll('_', ' ');
  if (value == 'weekly' || value == 'week') return 'weekly';
  if (value == 'every 2 weeks' ||
      value == '2 weeks' ||
      value == 'fortnightly') {
    return 'every_2_weeks';
  }
  if (value == 'every 4 weeks' || value == '4 weeks') return 'every_4_weeks';
  if (value == 'monthly' || value == 'month') return 'monthly';
  if (value == 'quarterly' || value == 'quarter') return 'quarterly';
  if (value == 'yearly' ||
      value == 'annual' ||
      value == 'annually' ||
      value == 'year') {
    return 'yearly';
  }
  throw ImportFieldException(
    '$sheet row $row: Frequency "$raw" is unsupported.',
  );
}

String normalizeImportedWorkingRule(
  String raw, {
  required String sheet,
  required int row,
}) {
  final value = raw.trim().toLowerCase().replaceAll('_', ' ');
  if (value.isEmpty ||
      value == 'exact' ||
      value == 'exact date' ||
      value == 'none') {
    return 'exact';
  }
  if (value == 'next working day') return 'next_working_day';
  if (value == 'previous working day' || value == 'prior working day') {
    return 'previous_working_day';
  }
  if (value == 'first working day') return 'first_working_day';
  if (value == 'last working day') return 'last_working_day';
  throw ImportFieldException(
    '$sheet row $row: Working-day rule "$raw" is unsupported.',
  );
}

int? parseImportedDueDay(
  String raw, {
  required String sheet,
  required int row,
  required bool required,
}) {
  final value = raw.trim();
  if (value.isEmpty) {
    if (required) {
      throw ImportFieldException('$sheet row $row: Due day is required.');
    }
    return null;
  }
  final numeric = double.tryParse(value);
  if (numeric == null || numeric != numeric.roundToDouble()) {
    throw ImportFieldException(
      '$sheet row $row: Due day must be a whole number from 1 to 31.',
    );
  }
  final day = numeric.toInt();
  if (day < 1 || day > 31) {
    throw ImportFieldException(
      '$sheet row $row: Due day must be between 1 and 31.',
    );
  }
  return day;
}

bool parseImportedActive(
  String raw, {
  required String sheet,
  required int row,
}) {
  final value = raw.trim().toLowerCase();
  if (value.isEmpty ||
      value == 'yes' ||
      value == 'y' ||
      value == 'true' ||
      value == '1' ||
      value == 'active') {
    return true;
  }
  if (value == 'no' ||
      value == 'n' ||
      value == 'false' ||
      value == '0' ||
      value == 'inactive') {
    return false;
  }
  throw ImportFieldException(
    '$sheet row $row: Active must be Yes/No, True/False, 1/0 or blank.',
  );
}

void validateImportedRecurringSchedule({
  required String frequency,
  required int? dueDay,
  required bool dueDayProvided,
  required DateTime? startDate,
  required String sheet,
  required int row,
}) {
  if (frequency == 'monthly') {
    if (dueDay == null) {
      throw ImportFieldException(
        '$sheet row $row: Due day is required for monthly payments.',
      );
    }
    return;
  }

  if (startDate == null) {
    throw ImportFieldException(
      '$sheet row $row: Start date is required for $frequency.',
    );
  }
  if (dueDayProvided) {
    throw ImportFieldException(
      '$sheet row $row: Due day is only valid for monthly payments; '
      '$frequency uses Start date as its schedule anchor.',
    );
  }
}
