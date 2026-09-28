import '../models.dart';

DateTime calendarDefaultAddDate({
  required DateTime? selectedDay,
  required DateTime visibleMonth,
  required DateTime today,
}) {
  DateTime normalized(DateTime value) =>
      DateTime(value.year, value.month, value.day);
  bool inVisibleMonth(DateTime value) =>
      value.year == visibleMonth.year && value.month == visibleMonth.month;

  if (selectedDay != null && inVisibleMonth(selectedDay)) {
    return normalized(selectedDay);
  }
  if (inVisibleMonth(today)) {
    return normalized(today);
  }
  return DateTime(visibleMonth.year, visibleMonth.month, 1);
}

bool canMutateCalendarTransaction(OneOffTransaction transaction) =>
    !transaction.isBankTransaction;

bool canMutateCalendarBalanceAnchor(BalanceAnchor anchor) =>
    !anchor.isBankCorrection;
