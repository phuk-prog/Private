part of '../../main.dart';

/// Ticks a payment off, or takes the tick away.
void _tickBill(_Hub hub, BillItem bill) {
  final today = day(DateTime.now());
  if (bill.kind == 'debt') {
    if (bill.paid) {
      _removeDebtPayment(hub, _debtById(hub.store, bill.sourceId), bill.date);
      // Ticked on another day than it was due, so it goes back.
      if (bill.manual || bill.dueDate.isAfter(today)) {
        hub.store.movePayment('debt', bill.sourceId, bill.dueDate, null);
      }
    } else {
      final debt = _debtById(hub.store, bill.sourceId);
      if (debt == null) return;
      hub.store.moveDebtPayment(
        debt,
        due: bill.dueDate,
        from: bill.date,
        to: bill.manual || bill.date.isAfter(today) ? today : bill.date,
        amountCents: bill.amountCents.abs(),
        now: today,
      );
    }
  } else if (bill.paid) {
    hub.store.untickBill(bill.kind, bill.sourceId, bill.dueDate);
  } else {
    hub.store.tickBill(
      BillTick(
        kind: bill.kind,
        sourceId: bill.sourceId,
        dueDate: bill.dueDate,
        paidOn: today,
      ),
    );
  }
  hub.changed();
}

MoneyEvent _eventForBill(BillItem b) => MoneyEvent(
  b.date,
  b.name,
  b.amountCents,
  b.kind == 'debt'
      ? (b.paid ? 'debt_recorded' : 'debt_repayment')
      : b.history
      ? 'actual_recurring'
      : b.kind,
  sourceId: b.sourceId,
  scheduledDate: b.isMoved ? b.dueDate : null,
);

/// Offers to change just this payment's date, or the payment itself.
Future<void> _openPayment(BuildContext context, _Hub hub, MoneyEvent e) async {
  final id = e.sourceId!;
  final current = day(e.date);
  final debt = e.kind.startsWith('debt') ? _debtById(hub.store, id) : null;
  var due = e.scheduledDate ?? current;
  if (debt != null && e.scheduledDate == null) {
    for (final m in debt.movedDates.entries) {
      if (sameDay(m.value, current)) due = m.key;
    }
  }
  final moved = !sameDay(due, current);
  final rule = debt == null ? _recurringById(hub.store, id) : null;
  final changed = rule?.changedAmounts[day(due)];
  final kind = debt != null ? 'debt' : 'recurring';
  final live = e.kind != 'actual_recurring' && (debt != null || rule != null);
  final manual = hub.store.manualPayments();
  final byHand = live && isManualPayment(manual, kind, id, due);
  final isManual = manual.containsKey('$kind|$id');
  final ticked = hub.store.billTicks().any(
    (t) => t.kind == kind && t.sourceId == id && sameDay(t.dueDate, due),
  );
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      Widget option(String value, IconData icon, String title, String detail) =>
          ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(detail),
            onTap: () => Navigator.pop(sheetContext, value),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  '${e.name}, ${_shortMoney(e.amountCents.abs())}',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                subtitle: Text(
                  moved
                      ? '${_shortDay(current)}, moved from ${_shortDay(due)}'
                      : _shortDay(current),
                ),
              ),
              option(
                'move',
                Icons.edit_calendar_rounded,
                'Change this date only',
                'Later payments stay on their usual dates',
              ),
              if (moved && !(byHand && ticked))
                option(
                  'reset',
                  Icons.undo_rounded,
                  'Put back to ${_shortDay(due)}',
                  'The usual date',
                ),
              if (live && debt == null) ...[
                option(
                  'amount',
                  Icons.payments_rounded,
                  'Change this amount only',
                  changed == null
                      ? 'For a bill that was more or less than usual'
                      : 'It is usually ${_shortMoney(rule!.amountOn(day(due)).abs())}',
                ),
                if (changed != null)
                  option(
                    'usual',
                    Icons.undo_rounded,
                    'Put back to ${_shortMoney(rule!.amountOn(day(due)).abs())}',
                    'The usual amount',
                  ),
                option(
                  'skip',
                  Icons.event_busy_rounded,
                  'Skip this one',
                  'It is left out, and the next one stays the same',
                ),
              ],
              if (e.kind == 'debt_recorded')
                option(
                  'remove',
                  Icons.money_off_rounded,
                  'It was not paid',
                  'Adds the ${_shortMoney(e.amountCents.abs())} back to the debt',
                ),
              if (live)
                option(
                  'mode',
                  isManual
                      ? Icons.event_repeat_rounded
                      : Icons.touch_app_rounded,
                  isManual ? 'Make it automatic' : 'Make it manual',
                  isManual
                      ? 'It is ticked off for you on the day'
                      : 'It waits for you to tick it off each time',
                ),
              option(
                'edit',
                Icons.edit_rounded,
                debt != null ? 'Open the debt' : 'Edit every payment',
                'Amount, dates and account',
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'edit') {
    debt != null
        ? _openDebt(context, hub, id)
        : _openRecurring(context, hub, id);
    return;
  }
  void done(String message) {
    hub.changed();
    _say(context, message);
  }

  if (choice == 'skip') {
    hub.store
      ..untickBill('recurring', id, due)
      ..setPaymentAmount(id, due, 0);
    hub.changed();
    _say(
      context,
      '${e.name} skipped on ${_shortDay(current)}',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          hub.store.setPaymentAmount(id, due, changed);
          if (ticked) {
            hub.store.tickBill(
              BillTick(
                kind: 'recurring',
                sourceId: id,
                dueDate: due,
                paidOn: current,
              ),
            );
          }
          hub.changed();
        },
      ),
    );
    return;
  }
  if (choice == 'usual') {
    hub.store.setPaymentAmount(id, due, null);
    return done('${e.name} is back to its usual amount');
  }
  if (choice == 'amount') {
    await _openPage<void>(
      context,
      'payment/amount',
      _LimitForm(
        title: e.name,
        label: 'How much this time?',
        note:
            'Only the payment on ${_shortDay(current)} changes. The others '
            'stay at ${_shortMoney(rule!.amountOn(day(due)).abs())}.',
        cents: e.amountCents.abs(),
        allowZero: false,
        onSave: (cents) {
          hub.store.setPaymentAmount(
            id,
            due,
            cents == rule.amountOn(day(due)).abs()
                ? null
                : signedPaymentAmount(cents, rule.direction),
          );
          hub.changed();
        },
      ),
    );
    return;
  }
  if (choice == 'mode') {
    hub.store.setManualPayment(kind, id, !isManual, DateTime.now());
    return done(
      isManual
          ? '${e.name} is now ticked off automatically'
          : '${e.name} now waits for you to tick it off',
    );
  }
  if (choice == 'remove') {
    _removeDebtPayment(hub, debt, current);
    return done('${e.name} payment removed');
  }
  var to = due;
  if (choice == 'move') {
    final first = addCalendarDays(due, -60);
    final last = addCalendarDays(due, 60);
    final picked = await showDatePicker(
      context: context,
      helpText: 'New date for this payment',
      initialDate: current,
      firstDate: current.isBefore(first) ? current : first,
      lastDate: current.isAfter(last) ? current : last,
    );
    if (picked == null || !context.mounted) return;
    to = day(picked);
  }
  if (debt != null) {
    hub.store.moveDebtPayment(
      debt,
      due: due,
      from: current,
      to: to,
      amountCents: e.amountCents.abs(),
      now: DateTime.now(),
    );
  } else if (e.kind == 'actual_recurring') {
    hub.store.movePastPayment(id, current, to);
  } else if (byHand && choice == 'move' && !to.isAfter(day(DateTime.now()))) {
    // Giving a day that has been means it was paid then.
    hub.store.tickBill(
      BillTick(kind: 'recurring', sourceId: id, dueDate: due, paidOn: to),
    );
  } else {
    // The chosen date replaces the day it was ticked off.
    hub.store
      ..untickBill('recurring', id, due)
      ..movePayment('recurring', id, due, to);
  }
  done('${e.name} is now on ${_shortDay(to)}');
}

void _removeDebtPayment(_Hub hub, Debt? debt, DateTime date) {
  for (final p in debt?.repayments ?? const <DebtRepayment>[]) {
    if (p.id != null && p.isRecorded && !p.isExtra && sameDay(p.date, date)) {
      hub.store.deleteRepaymentById(p.id!);
      return;
    }
  }
}
