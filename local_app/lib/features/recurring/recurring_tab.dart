part of '../../main.dart';

class _RecurringTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _RecurringTab({super.key, required this.store, required this.onChanged});
  @override State<_RecurringTab> createState() => _RecurringTabState();
}
class _RecurringTabState extends State<_RecurringTab> {
  void beginEditById(int id){
    for(final r in widget.store.recurringPayments()){
      if(r.id==id){
        edit(r);
        return;
      }
    }
  }

  final name=TextEditingController(), amount=TextEditingController(), customEvery=TextEditingController(text:'1'), search=TextEditingController();
  int dueDay=1;
  String frequency='monthly', rule='next_working_day', customUnit='days', sortBy='next';
  String direction='out', category='Other', iconKey='repeat';
  DateTime? startDate, endDate;
  int? editingId;
  bool editingActive=true;
  String editEffective='next';
  static const freqs={'weekly':'Weekly','every_2_weeks':'Every 2 weeks','monthly':'Monthly','every_4_weeks':'Every 4 weeks','quarterly':'Quarterly','yearly':'Yearly','custom':'Custom','other':'Other'};
  static const categories=_paymentCategories;
  static const icons=_paymentIconLabels;

  @override void dispose(){name.dispose();amount.dispose();customEvery.dispose();search.dispose();super.dispose();}

  void edit(RecurringPayment r){
    name.text=r.name; amount.text=formatFinancialAmount(r.amountCents.abs()); customEvery.text=(r.customEvery??1).toString();
    setState((){
      editingId=r.id;
      editingActive=r.active;
      editEffective='next';
      dueDay=r.dueDay??1;
      frequency=r.frequency;
      rule=r.workingDayRule;
      customUnit=r.customUnit??'days';
      startDate=r.startDate;
      endDate=r.endDate;
      direction=r.direction;
      category=r.category;
      iconKey=r.iconKey;
    });
  }

  void duplicate(RecurringPayment r){
    name.text='${r.name} copy'; amount.text=formatFinancialAmount(r.amountCents.abs()); customEvery.text=(r.customEvery??1).toString();
    setState((){
      editingId=null;
      editingActive=r.active;
      editEffective='next';
      dueDay=r.dueDay??1;
      frequency=r.frequency;
      direction=r.direction;
      category=r.category;
      iconKey=r.iconKey;
      rule=r.workingDayRule;
      customUnit=r.customUnit??'days';
      startDate=r.startDate;
      endDate=r.endDate;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content:Text(
          'Schedule copied exactly. Review the name and dates before saving the duplicate.',
        ),
      ),
    );
  }

  void reset(){name.clear();amount.clear();customEvery.text='1';setState((){editingId=null;editingActive=true;editEffective='next';dueDay=1;frequency='monthly';direction='out';category='Other';iconKey='repeat';rule='next_working_day';customUnit='days';startDate=null;endDate=null;});}
  Future<void> cancelEdit() async {
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),
      content:const Text('Changes made to this recurring payment have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(ok==true)reset();
  }

  Future<void> pickStart() async {
    final x=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime(2100),initialDate:startDate??DateTime.now());
    if(x!=null)setState(()=>startDate=x);
  }

  Future<void> pickEnd() async {
    final x=await showDatePicker(context:context,firstDate:startDate??DateTime.now(),lastDate:DateTime(2100),initialDate:endDate??startDate??DateTime.now());
    if(x!=null)setState(()=>endDate=x);
  }

  RecurringPayment? draftRule(){
    final amountResult=parseFinancialAmount(amount.text);
    final p=amountResult.minorUnits, ce=int.tryParse(customEvery.text.trim());
    if(name.text.trim().isEmpty||p==null) return null;
    if(startDate==null) return null;
    if((frequency=='custom'||frequency=='other')&&(ce==null||ce<=0)) return null;
    return RecurringPayment(
      id:editingId,name:name.text.trim(),amountCents:signedPaymentAmount(p,direction),
      direction:direction,category:category,iconKey:iconKey,frequency:frequency,
      dueDay:frequency=='monthly'?dueDay:null,startDate:startDate,
      endDate:endDate,workingDayRule:rule,customEvery:(frequency=='custom'||frequency=='other')?ce:null,customUnit:(frequency=='custom'||frequency=='other')?customUnit:null,active:editingActive,
    );
  }

  List<DateTime> previewDates(RecurringPayment r,{int count=3}){
    final now=day(DateTime.now());
    final holidays=holidaysForRange(now,now.add(const Duration(days:1100)),widget.store.region,widget.store.holidays());
    final events=recurringOccurrences(r,now,now.add(const Duration(days:1100)),holidays);
    return events.take(count).map((e)=>e.date).toList();
  }

  ({DateTime through,List<PaymentOccurrence> occurrences})
      historySnapshot(
        RecurringPayment r, {
        DateTime? through,
      }){
    final cutoff=through??day(DateTime.now()).subtract(const Duration(days:1));
    final start=
        r.frozenThrough?.add(const Duration(days:1)) ??
        r.startDate ??
        DateTime(2000,1,1);
    if(start.isAfter(cutoff)){
      return (through:cutoff,occurrences:<PaymentOccurrence>[]);
    }
    final holidays=holidaysForRange(
      start,
      cutoff,
      widget.store.region,
      widget.store.holidays(),
    );
    final events=recurringOccurrences(r,start,cutoff,holidays);
    return (
      through:cutoff,
      occurrences:[
        for(final e in events)
          PaymentOccurrence(
            recurringPaymentId:r.id,
            date:e.date,
            name:r.name,
            amountCents:e.amountCents,
            direction:r.direction,
            category:r.category,
            iconKey:r.iconKey,
          ),
      ],
    );
  }

  void save(){
    final amountResult=parseFinancialAmount(amount.text);
    if(!amountResult.isValid){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        financialInputErrorText(amountResult.error,fieldName:'Amount'),
      )));
      return;
    }
    if(startDate==null){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:Text('Choose the first/effective payment date.'),
        ),
      );
      return;
    }
    final item=draftRule();
    if(item==null){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Check the payment name and schedule.')));
      return;
    }
    if(editingId==null){
      widget.store.addRecurring(item);
    }else{
      final old=
          widget.store.recurringPayments().firstWhere((r)=>r.id==editingId);
      final today=day(DateTime.now());
      final history=historySnapshot(
        old,
        through:editEffective=='next'
          ?today
          :today.subtract(const Duration(days:1)),
      );
      widget.store.updateRecurringWithFrozenHistory(
        old,
        item.copyWith(frozenThrough:history.through),
        history.occurrences,
        history.through,
      );
    }
    widget.onChanged(); reset();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Saved')));
  }

  Future<void> toggleActive(RecurringPayment r) async {
    if(r.id==null)return;
    final nextActive=!r.active;
    final choice=await showDialog<String>(
      context:context,
      builder:(dialogContext)=>AlertDialog(
        title:Text(nextActive?'Resume recurring payment?':'Pause recurring payment?'),
        content:Text(
          nextActive
            ?'Choose whether the recurring payment can appear today, if today matches its schedule.'
            :'Choose whether an unrecorded occurrence scheduled for today stays in today’s plan.',
        ),
        actions:[
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext),
            child:const Text('Cancel'),
          ),
          TextButton(
            onPressed:()=>Navigator.pop(dialogContext,'today'),
            child:Text(nextActive?'Resume today':'Effective today'),
          ),
          FilledButton(
            onPressed:()=>Navigator.pop(dialogContext,'next'),
            child:Text(nextActive?'Resume after today':'After today’s occurrence'),
          ),
        ],
      ),
    );
    if(choice==null)return;
    final today=day(DateTime.now());
    final cutoff=choice=='next'
        ?today
        :today.subtract(const Duration(days:1));
    final history=historySnapshot(r,through:cutoff);
    widget.store.updateRecurringWithFrozenHistory(
      r,
      r.copyWith(
        active:nextActive,
        frozenThrough:history.through,
      ),
      history.occurrences,
      history.through,
    );
    widget.onChanged();
    if(mounted)setState((){});
  }

  Future<void> remove(RecurringPayment r) async {
    if(r.id==null)return;
    final history=historySnapshot(r);
    final deletedRule=r.copyWith(frozenThrough:history.through);
    widget.store.deleteRecurringWithFrozenHistory(
      r,
      history.occurrences,
      history.through,
    );
    widget.onChanged();
    if(mounted)setState((){});
    final messenger=ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content:const Text('Recurring payment deleted'),
      action:SnackBarAction(label:'Undo',onPressed:(){
        widget.store.restoreRecurring(deletedRule);
        widget.onChanged();
        if(mounted)setState((){});
      }),
    ));
  }

  @override Widget build(BuildContext context){
    final layout=moneyLayout(widget.store.layoutStyle);
    final colors=moneyLayoutColors(context,layout);
    final itemRadius=layout.id==0?12.0:(layout.buttonRadius*0.72).clamp(2.0,18.0).toDouble();

    var rows=widget.store.recurringPayments().where((r)=>r.name.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
    DateTime? calculateNextDate(RecurringPayment r){
      final preview=previewDates(r,count:1);
      return preview.isEmpty?null:preview.first;
    }
    final nextDates=<RecurringPayment,DateTime?>{
      for(final r in rows) r:calculateNextDate(r),
    };
    DateTime? nextDate(RecurringPayment r)=>nextDates[r];
    rows.sort((a,b){
      if(sortBy=='name') return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if(sortBy=='amount') return a.amountCents.abs().compareTo(b.amountCents.abs());
      final ad=nextDate(a),bd=nextDate(b);
      if(ad==null&&bd==null)return a.name.compareTo(b.name);
      if(ad==null)return 1;if(bd==null)return -1;return ad.compareTo(bd);
    });
    final draft=draftRule();
    final preview=draft==null?<DateTime>[]:previewDates(draft);
    return ListView(padding:EdgeInsets.all(12),children:[
      Card(child:Padding(padding:EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(editingId==null?'Add recurring payment':'Edit recurring payment',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold)),
        SizedBox(height:8),TextField(controller:name,decoration:InputDecoration(labelText:'Payment name'),onChanged:(_)=>setState((){})),
        SizedBox(height:8),
        DropdownButtonFormField<String>(
          value:direction,
          decoration:InputDecoration(labelText:'Payment direction'),
          items:const[
            DropdownMenuItem(value:'in',child:Text('Money in')),
            DropdownMenuItem(value:'out',child:Text('Money out')),
          ],
          onChanged:(v)=>setState((){
            direction=v!;
            rule=defaultWorkingDayRuleForDirection(direction);
            if(category=='Other'&&direction=='in'){category='Income';iconKey='salary';}
          }),
        ),
        SizedBox(height:8),
        TextField(controller:amount,keyboardType:TextInputType.numberWithOptions(decimal:true,signed:false),decoration:InputDecoration(labelText:'Amount $_currencySymbol',helperText:'Enter a positive amount. Money Calendar applies ${direction=='in'?'+':'−'} automatically.'),onChanged:(_)=>setState((){})),
        SizedBox(height:8),
        LayoutBuilder(builder:(context,constraints){
          Widget categoryField()=>DropdownButtonFormField<String>(
            value:category,
            isExpanded:true,
            decoration:InputDecoration(labelText:'Category'),
            items:[for(final c in categories)DropdownMenuItem(value:c,child:Text(c,maxLines:1,overflow:TextOverflow.ellipsis))],
            onChanged:(v)=>setState(()=>category=v!),
          );
          Widget iconField()=>DropdownButtonFormField<String>(
            value:iconKey,
            isExpanded:true,
            decoration:InputDecoration(labelText:'Icon'),
            items:[for(final e in icons.entries)DropdownMenuItem(value:e.key,child:Text(e.value,maxLines:1,overflow:TextOverflow.ellipsis))],
            onChanged:(v)=>setState(()=>iconKey=v!),
          );
          if(constraints.maxWidth<430){
            return Column(children:[
              categoryField(),
              SizedBox(height:8),
              iconField(),
            ]);
          }
          return Row(children:[
            Expanded(child:categoryField()),
            SizedBox(width:8),
            Expanded(child:iconField()),
          ]);
        }),
        SizedBox(height:8),DropdownButtonFormField<String>(value:frequency,decoration:InputDecoration(labelText:'Repeat'),items:[for(final e in freqs.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:(v)=>setState(()=>frequency=v!)),
        if(frequency=='monthly'&&
           rule!='first_working_day'&&
           rule!='last_working_day')
          DropdownButtonFormField<int>(
            value:dueDay,
            decoration:const InputDecoration(labelText:'Due day'),
            items:[
              for(var i=1;i<=31;i++)
                DropdownMenuItem(value:i,child:Text('Day $i')),
            ],
            onChanged:(v)=>setState(()=>dueDay=v!),
          ),
        if(frequency=='monthly'&&
           (rule=='first_working_day'||rule=='last_working_day'))
          Padding(
            padding:const EdgeInsets.only(top:6,bottom:4),
            child:Text(
              rule=='first_working_day'
                ?'This payment uses the first working day of each month; a separate due-day number is not used.'
                :'This payment uses the last working day of each month; a separate due-day number is not used.',
            ),
          ),
        OutlinedButton.icon(
          onPressed:pickStart,
          icon:Icon(Icons.calendar_today),
          label:Text(
            startDate==null
              ?'Choose first / effective payment date'
              :'First / effective date: ${_dateText(startDate!)}',
          ),
        ),
        if(frequency=='custom'||frequency=='other')...[
          SizedBox(height:8),
          Row(children:[Expanded(child:TextField(controller:customEvery,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:'Every'),onChanged:(_)=>setState((){}))),SizedBox(width:8),Expanded(child:DropdownButtonFormField<String>(value:customUnit,decoration:InputDecoration(labelText:'Unit'),items:const[DropdownMenuItem(value:'days',child:Text('Days')),DropdownMenuItem(value:'weeks',child:Text('Weeks')),DropdownMenuItem(value:'months',child:Text('Months'))],onChanged:(v)=>setState(()=>customUnit=v!)))])
        ],
        SizedBox(height:8),DropdownButtonFormField<String>(value:rule,isExpanded:true,decoration:InputDecoration(labelText:'Working-day rule',helperText:direction=='in'?'Default: previous working day':'Default: next working day'),items:const[
          DropdownMenuItem(value:'exact',child:Text('Exact date')),DropdownMenuItem(value:'next_working_day',child:Text('Next working day')),DropdownMenuItem(value:'previous_working_day',child:Text('Previous working day')),DropdownMenuItem(value:'first_working_day',child:Text('First working day')),DropdownMenuItem(value:'last_working_day',child:Text('Last working day'))
        ],onChanged:(v)=>setState(()=>rule=v!)),
        if(startDate!=null)Padding(
          padding:const EdgeInsets.only(top:6),
          child:Text(
            'The first/effective date controls when this rule begins; it does not rewrite earlier history.',
            style:Theme.of(context).textTheme.bodySmall,
          ),
        ),
        OutlinedButton.icon(onPressed:pickEnd,icon:Icon(Icons.event_busy),label:Text(endDate==null?'Optional end date':'Ends: ${_dateText(endDate!)}')),
        if(endDate!=null)TextButton(onPressed:()=>setState(()=>endDate=null),child:Text('Remove end date')),
        if(preview.isNotEmpty)Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Next dates: ${preview.map(_dateText).join(' • ')}')),
        if(editingId!=null)...[
          const SizedBox(height:8),
          DropdownButtonFormField<String>(
            value:editEffective,
            decoration:const InputDecoration(
              labelText:'Existing schedule change',
              helperText:'Choose what happens to an unrecorded occurrence scheduled for today.',
            ),
            items:const[
              DropdownMenuItem(
                value:'next',
                child:Text('After today’s occurrence'),
              ),
              DropdownMenuItem(
                value:'today',
                child:Text('Effective today'),
              ),
            ],
            onChanged:(value){
              if(value!=null)setState(()=>editEffective=value);
            },
          ),
        ],
        SizedBox(height:8),FilledButton(onPressed:save,child:Text(editingId==null?'Add payment':'Save changes')),if(editingId!=null)TextButton(onPressed:cancelEdit,child:Text('Cancel'))
      ]))),
      Row(children:[
        Expanded(child:TextField(controller:search,decoration:InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search recurring payments'),onChanged:(_)=>setState((){}))),
        SizedBox(width:8),
        DropdownButton<String>(value:sortBy,items:const[
          DropdownMenuItem(value:'next',child:Text('Next date')),DropdownMenuItem(value:'name',child:Text('Name')),DropdownMenuItem(value:'amount',child:Text('Amount'))
        ],onChanged:(v)=>setState(()=>sortBy=v!))
      ]),
      for(final r in rows)Card(child:ListTile(
        leading:Container(
          width:42,height:42,
          decoration:BoxDecoration(
            color:(r.direction=='in'?colors.positive:colors.negative).withValues(alpha:0.12),
            borderRadius:BorderRadius.circular(itemRadius),
          ),
          child:Icon(_paymentIcon(r.iconKey),color:r.direction=='in'?colors.positive:colors.negative),
        ),
        title:Text(r.name,style:TextStyle(decoration:r.active?null:TextDecoration.lineThrough)),
        subtitle:Text('${r.direction=='in'?'Money in':'Money out'} • ${r.category}\n${_money(r.amountCents)} • ${_frequencyText(r)} • ${nextDate(r)==null?'No future payment':'Next ${_dateText(nextDate(r)!)}'}',style:TextStyle(color:r.active?null:colors.muted)),
        isThreeLine:true,
        trailing:PopupMenuButton<String>(
          onSelected:(v){
            if(v=='toggle')toggleActive(r);
            if(v=='edit')edit(r);if(v=='duplicate')duplicate(r);if(v=='delete')remove(r);
          },
          itemBuilder:(context)=>[
            PopupMenuItem(value:'toggle',child:Text(r.active?'Pause':'Resume')),
            PopupMenuItem(value:'edit',child:Text('Edit')),
            PopupMenuItem(value:'duplicate',child:Text('Duplicate')),
            PopupMenuItem(value:'delete',child:Text('Delete')),
          ],
        )
      ))
    ]);
  }
}
