import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'backup_service.dart';
import 'database.dart';
import 'engine.dart';
import 'excel_importer.dart';
import 'models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await LocalDatabase.open();
  runApp(MoneyCalendarApp(store: db));
}

class MoneyCalendarApp extends StatelessWidget {
  final LocalDatabase store;
  const MoneyCalendarApp({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Money Calendar',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF355A7A)), useMaterial3: true),
      home: MoneyCalendarHome(store: store),
    );
  }
}

class MoneyCalendarHome extends StatefulWidget {
  final LocalDatabase store;
  const MoneyCalendarHome({super.key, required this.store});

  @override
  State<MoneyCalendarHome> createState() => _MoneyCalendarHomeState();
}

class _MoneyCalendarHomeState extends State<MoneyCalendarHome> {
  late DateTime selectedMonth;
  int tab = 0;
  MonthProjection? projection;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    selectedMonth = DateTime(now.year, now.month, 1);
    _refresh();
  }

  void _refresh() {
    setState(() {
      projection = projectMonth(
        year: selectedMonth.year,
        month: selectedMonth.month,
        thresholdCents: widget.store.lowBalanceThresholdCents,
        anchors: widget.store.anchors(),
        recurring: widget.store.recurringPayments(),
        oneOffs: widget.store.oneOffs(),
        debts: widget.store.debts(),
        holidays: widget.store.holidays(),
      );
    });
  }

  Future<void> _importExcel() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['xlsx']);
    if (file == null) return;
    setState(() => busy = true);
    try {
      final bytes = await file.readAsBytes();
      final summary = ExcelImporter.importMoneyCalendar(bytes, widget.store);
      _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Imported ${summary.recurring} recurring payments, ${summary.anchors} balance checks, ${summary.repayments} repayments and ${summary.holidays} bank holidays.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imported = widget.store.hasImportedExcel || widget.store.recurringPayments().isNotEmpty || widget.store.anchors().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Money Calendar'),
        actions: [
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text('OFFLINE', style: TextStyle(fontWeight: FontWeight.bold)))),
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
        ],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : !imported
              ? _Welcome(onImport: _importExcel, onStartFresh: () { widget.store.setImportedExcel(); _refresh(); })
              : IndexedStack(index: tab, children: [
                  _CalendarTab(store: widget.store, projection: projection!, selectedMonth: selectedMonth, onChanged: _refresh, onMonthChanged: (m) { setState(() => selectedMonth = m); _refresh(); }),
                  _RecurringTab(store: widget.store, onChanged: _refresh),
                  _ReconcileTab(store: widget.store, onChanged: _refresh),
                  _DebtsTab(store: widget.store),
                  _SettingsTab(store: widget.store, onImport: _importExcel),
                ]),
      bottomNavigationBar: imported ? NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.calendar_month), label: 'Calendar'),
          NavigationDestination(icon: Icon(Icons.repeat), label: 'Recurring'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: 'Balance'),
          NavigationDestination(icon: Icon(Icons.payments), label: 'Debts'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ) : null,
    );
  }
}

class _Welcome extends StatelessWidget {
  final VoidCallback onImport;
  final VoidCallback onStartFresh;
  const _Welcome({required this.onImport, required this.onStartFresh});

  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 560),
    child: Card(margin: const EdgeInsets.all(24), child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Private by design', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('Money Calendar stores its database only on this device. It has no server, account, telemetry or network requirement.'),
        const SizedBox(height: 20),
        FilledButton.icon(onPressed: onImport, icon: const Icon(Icons.file_open), label: const Text('Import existing Money Calendar.xlsx')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: onStartFresh, child: const Text('Start with an empty calendar')),
      ]),
    )),
  ));
}

class _CalendarTab extends StatelessWidget {
  final LocalDatabase store;
  final MonthProjection projection;
  final DateTime selectedMonth;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onChanged;
  const _CalendarTab({required this.store, required this.projection, required this.selectedMonth, required this.onMonthChanged, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final firstWeekday = DateTime(selectedMonth.year, selectedMonth.month, 1).weekday;
    final now = DateTime.now();
    return ListView(padding: const EdgeInsets.all(10), children: [
      Card(child: ListTile(title: const Text('Opening balance'), trailing: Text(_money(projection.openingBalanceCents), style: Theme.of(context).textTheme.titleLarge))),
      Row(children: [
        IconButton(onPressed: () => onMonthChanged(DateTime(selectedMonth.year, selectedMonth.month - 1, 1)), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Center(child: Text(_monthName(selectedMonth), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)))),
        IconButton(onPressed: () => onMonthChanged(DateTime(selectedMonth.year, selectedMonth.month + 1, 1)), icon: const Icon(Icons.chevron_right)),
      ]),
      Container(color: const Color(0xFF123C63), child: Row(children: const [
        for (final x in ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'])
          Expanded(child: Padding(padding: EdgeInsets.symmetric(vertical:8), child: Text(x,textAlign:TextAlign.center,style:TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.bold))))
      ])),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: .55, crossAxisSpacing: 2, mainAxisSpacing: 2),
        itemCount: (firstWeekday - 1) + projection.days.length,
        itemBuilder: (context, index) {
          if (index < firstWeekday - 1) return Container(color: const Color(0xFFEAF4FB));
          final d = projection.days[index - (firstWeekday - 1)];
          final today = sameDay(d.date, now);
          return Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: today ? const Color(0xFFFFE28A) : Colors.white,
              border: Border.all(color: d.lowBalance ? Colors.red : const Color(0xFF9FC2DD), width: d.lowBalance ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${d.date.day}', style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final e in d.events.take(2)) Text('${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}', style: TextStyle(fontSize:8,color:e.amountCents>=0?Colors.green:Colors.red)),
              const Spacer(),
              const Text('End', style: TextStyle(fontSize:7,color:Colors.black54)),
              Text(_money(d.closingBalanceCents), style: TextStyle(fontSize:8,fontWeight:FontWeight.bold,color:d.lowBalance?Colors.red:const Color(0xFF123C63))),
            ]),
          );
        },
      ),
      Card(child: ListTile(title: const Text('Closing balance'), trailing: Text(_money(projection.closingBalanceCents), style: Theme.of(context).textTheme.titleLarge))),
      Card(color: const Color(0xFFFFF7DD), child: ListTile(
        title: const Text('Low balance alert'),
        subtitle: Text('Alert me below ${_money(store.lowBalanceThresholdCents)}'),
        trailing: TextButton(onPressed: () async {
          final c=TextEditingController(text:(store.lowBalanceThresholdCents/100).toStringAsFixed(2));
          final v=await showDialog<double>(context:context,builder:(context)=>AlertDialog(title:const Text('Low balance alert'),content:TextField(controller:c,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount £')),actions:[
            TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(context,double.tryParse(c.text)),child:const Text('Save')),
          ]));
          if(v!=null){store.setLowBalanceThresholdCents((v*100).round());onChanged();}
        }, child: const Text('Change')),
      )),
    ]);
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  const _Metric(this.label, this.value);
  @override
  Widget build(BuildContext context) => SizedBox(width: 150, child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label), Text(value, style: Theme.of(context).textTheme.titleLarge)]))));
}

class _RecurringTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _RecurringTab({required this.store, required this.onChanged});
  @override
  State<_RecurringTab> createState() => _RecurringTabState();
}

class _RecurringTabState extends State<_RecurringTab> {
  final name = TextEditingController();
  final amount = TextEditingController();
  int dueDay = 1;
  String frequency = 'monthly';
  String rule = 'exact';

  @override
  Widget build(BuildContext context) {
    final rows = widget.store.recurringPayments();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, runSpacing: 8, children: [
        SizedBox(width: 220, child: TextField(controller: name, decoration: const InputDecoration(labelText: 'Name'))),
        SizedBox(width: 140, child: TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount £', helperText: 'Use - for outgoing'))),
        DropdownButton<String>(value: frequency, items: const [DropdownMenuItem(value: 'monthly', child: Text('Monthly')), DropdownMenuItem(value: 'every_4_weeks', child: Text('Every 4 weeks'))], onChanged: (v) => setState(() => frequency = v!)),
        if (frequency == 'monthly') DropdownButton<int>(value: dueDay, items: [for (var i=1;i<=31;i++) DropdownMenuItem(value:i, child:Text('Day $i'))], onChanged: (v)=>setState(()=>dueDay=v!)),
        DropdownButton<String>(value: rule, items: const [
          DropdownMenuItem(value:'exact', child:Text('Exact date')),
          DropdownMenuItem(value:'next_working_day', child:Text('Next working day')),
          DropdownMenuItem(value:'previous_working_day', child:Text('Previous working day')),
          DropdownMenuItem(value:'first_working_day', child:Text('First working day')),
          DropdownMenuItem(value:'last_working_day', child:Text('Last working day')),
        ], onChanged:(v)=>setState(()=>rule=v!)),
        FilledButton(onPressed: () {
          final pounds = double.tryParse(amount.text.trim());
          if (name.text.trim().isEmpty || pounds == null) return;
          widget.store.addRecurring(RecurringPayment(name:name.text.trim(), amountCents:(pounds*100).round(), frequency:frequency, dueDay:frequency=='monthly'?dueDay:null, startDate:frequency=='every_4_weeks'?DateTime.now():null, workingDayRule:rule));
          name.clear(); amount.clear(); widget.onChanged(); setState((){});
        }, child: const Text('Add')),
      ]))),
      for (final r in rows) ListTile(
        title: Text(r.name),
        subtitle: Text('${_money(r.amountCents)} • ${r.frequency.replaceAll('_', ' ')} • ${r.workingDayRule.replaceAll('_', ' ')}'),
        trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () { if (r.id != null) widget.store.deleteRecurring(r.id!); widget.onChanged(); setState((){}); }),
      ),
    ]);
  }
}

class _ReconcileTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _ReconcileTab({required this.store, required this.onChanged});
  @override
  State<_ReconcileTab> createState() => _ReconcileTabState();
}

class _ReconcileTabState extends State<_ReconcileTab> {
  final balance = TextEditingController();
  DateTime date = DateTime.now();
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Balance check', style: Theme.of(context).textTheme.titleLarge),
      const Text('Enter the real combined balance. This becomes the trusted anchor for forecasts after this date.'),
      const SizedBox(height: 12),
      TextButton.icon(onPressed: () async { final x = await showDatePicker(context: context, firstDate: DateTime(2000), lastDate: DateTime(2100), initialDate: date); if (x != null) setState(()=>date=x); }, icon: const Icon(Icons.calendar_today), label: Text('${date.day}/${date.month}/${date.year}')),
      TextField(controller: balance, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Combined balance £')),
      const SizedBox(height: 8),
      FilledButton(onPressed: () { final v=double.tryParse(balance.text); if(v==null)return; widget.store.addAnchor(BalanceAnchor(date:date,totalCents:(v*100).round())); balance.clear(); widget.onChanged(); setState((){}); }, child: const Text('Save balance check')),
    ]))),
    for (final a in widget.store.anchors().reversed) ListTile(title: Text('${a.date.day}/${a.date.month}/${a.date.year}'), trailing: Text(_money(a.totalCents))),
  ]);
}

class _DebtsTab extends StatelessWidget {
  final LocalDatabase store;
  const _DebtsTab({required this.store});
  @override
  Widget build(BuildContext context) {
    final debts = store.debts();
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final d in debts) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(d.name, style: Theme.of(context).textTheme.titleMedium),
        Text('Original: ${_money(d.originalBalanceCents)}'),
        for(final p in d.repayments) Text('${p.date.day}/${p.date.month}/${p.date.year}: ${_money(p.amountCents)} (${p.status})'),
      ]))),
      if (debts.isEmpty) const Center(child: Text('No debts recorded.')),
    ]);
  }
}

class _SettingsTab extends StatelessWidget {
  final LocalDatabase store;
  final VoidCallback onImport;
  const _SettingsTab({required this.store, required this.onImport});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
    const Card(child: ListTile(leading: Icon(Icons.wifi_off), title: Text('Offline-only'), subtitle: Text('No account, server, analytics or internet connection is required.'))),
    Card(child: ListTile(leading: const Icon(Icons.folder), title: const Text('Database location'), subtitle: SelectableText(store.path))),
    Card(child: ListTile(leading: const Icon(Icons.file_open), title: const Text('Import original Excel workbook'), subtitle: const Text('Runs locally and replaces the current local financial records.'), onTap: onImport)),
    Card(child: ListTile(leading: const Icon(Icons.backup), title: const Text('Export local backup'), subtitle: const Text('Choose exactly where the SQLite backup is saved.'), onTap: () async { final uri=await BackupService.exportDatabase(store); if(context.mounted && uri!=null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Backup saved: $uri'))); })),
  ]);
}

String _money(int? cents) {
  if (cents == null) return '—';
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign£${(abs / 100).toStringAsFixed(2)}';
}

String _monthName(DateTime d) {
  const names = ['January','February','March','April','May','June','July','August','September','October','November','December'];
  return '${names[d.month - 1]} ${d.year}';
}
