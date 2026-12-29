part of '../../main.dart';

const _widgetAmounts = 'widgets.amounts';

String _homeWidgetData(LocalDatabase store) {
  final today = day(DateTime.now());
  final to = forecastEndForMonths(today, 3);
  final inputs = _allInputs(store);
  final holidays = _holidays(store, today, to);
  return homeWidgetData(
    safe: safeToSpend(
      inputs.forecast(
        start: today,
        end: to,
        thresholdCents: store.lowBalanceThresholdCents,
        holidays: holidays,
      ),
      keepBack: store.lowBalanceThresholdCents,
      budgets: _budgetsHeld(store, null),
      savings: _savingsForecast(store, inputs, null, to),
    ),
    bills: buildBills(
      inputs: _allInputs(store, ticks: false),
      ticks: store.billTicks(),
      today: today,
      from: today,
      to: addCalendarDays(today, 31),
      income: true,
      manual: store.manualPayments(),
      holidays: holidays,
    ),
    today: today,
    showAmounts: store.option(_widgetAmounts) == '1',
    money: _shortMoney,
    dateText: _shortDay,
    colours: (category) {
      final colour = categoryColour(category, Brightness.light);
      return (
        colour: colour.toARGB32(),
        ink: moneyReadableForeground(colour).toARGB32(),
      );
    },
  );
}

/// Nothing is written outside the encrypted database unless a widget is on the
/// home screen, or is about to be.
Future<void> _updateWidgets(LocalDatabase store, {bool adding = false}) async {
  if (adding || await PhoneLink.widgetsInUse()) {
    await PhoneLink.setWidgets(_homeWidgetData(store));
  }
}

class _WidgetsPage extends StatefulWidget {
  final _Hub hub;
  const _WidgetsPage({required this.hub});

  @override
  State<_WidgetsPage> createState() => _WidgetsPageState();
}

class _WidgetsPageState extends State<_WidgetsPage> {
  LocalDatabase get store => widget.hub.store;

  Future<void> _add(String kind) async {
    if (kind != 'add') await _updateWidgets(store, adding: true);
    final asked = await PhoneLink.pinWidget(kind);
    if (!asked && mounted) {
      _say(
        context,
        'Your phone cannot add it from here. Hold an empty space on your home '
        'screen, tap Widgets, then find BudgetMate.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Widgets',
    children: [
      const _Note('Tap one to put it on your phone’s home screen.'),
      _RowsCard([
        _LinkRow(
          'Safe to spend',
          detail: 'What you can use after bills',
          onTap: () => _add('safe'),
        ),
        _LinkRow(
          'Quick add',
          detail: 'Buttons for money out and money in',
          onTap: () => _add('add'),
        ),
        _LinkRow(
          'Coming up',
          detail: 'Your next payments, day by day',
          onTap: () => _add('coming'),
        ),
      ]),
      _RowsCard([
        _SwitchRow(
          'Show amounts',
          'Off keeps your money hidden',
          store.option(_widgetAmounts) == '1',
          (v) async {
            setState(() => store.setOption(_widgetAmounts, v ? '1' : '0'));
            await _updateWidgets(store);
          },
        ),
      ]),
      const _Note(
        'Anyone who can see your home screen can see your widgets, even with a '
        'PIN on BudgetMate. Coming up shows the names of your payments. '
        'Widgets keep a small copy of what they show outside the encrypted '
        'data, on this phone only.',
      ),
    ],
  );
}
