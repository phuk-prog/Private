part of '../../main.dart';

/// Day breakdown, day dialog and day/add quick menus.
extension _CalendarDayDetails on _CalendarTabState {
  Widget _dayDetails(
    BuildContext context,
    DayProjection d, {
    VoidCallback? onContentChanged,
  }) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final detailRadius = layout.id == 0
        ? 14.0
        : layout.radius.clamp(4.0, 28.0).toDouble();
    final start = _startingBalance(d);
    final end = d.closingBalanceCents;
    final movement = dayAdjustmentCents(d);
    final anchorAdjustment = balanceAnchorAdjustmentCents(d);
    final anchor = _anchorFor(d.date);
    return Padding(
      padding: EdgeInsets.all(4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _dateText(d.date),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await _showOneOffEditor(
                    initialDate: d.date,
                    initialDirection: 'out',
                  );
                  onContentChanged?.call();
                },
                icon: const Icon(Icons.north_east_rounded),
                label: const Text('Money out'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await _showOneOffEditor(
                    initialDate: d.date,
                    initialDirection: 'in',
                  );
                  onContentChanged?.call();
                },
                icon: const Icon(Icons.south_west_rounded),
                label: const Text('Money in'),
              ),
              OutlinedButton.icon(
                onPressed: () => widget.onBalanceCheckRequested(d.date),
                icon: const Icon(Icons.account_balance_wallet_rounded),
                label: const Text('Balance check'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(detailRadius),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.play_arrow_rounded, color: colors.muted),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Starting balance',
                    style: TextStyle(
                      color: colors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _money(start),
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 10),
          if (d.events.where((e) => e.kind != 'balance_anchor').isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No payments or one-off adjustments on this day.',
                style: TextStyle(color: colors.muted),
              ),
            )
          else ...[
            Text(
              'Payments & adjustments',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 4),
            for (final e in d.events.where((e) => e.kind != 'balance_anchor'))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color:
                        (e.amountCents >= 0 ? colors.positive : colors.negative)
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _eventIcon(e),
                    size: 20,
                    color: e.amountCents >= 0
                        ? colors.positive
                        : colors.negative,
                  ),
                ),
                title: Text(
                  e.name,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _eventStatus(e),
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}',
                      style: TextStyle(
                        color: e.amountCents >= 0
                            ? colors.positive
                            : colors.negative,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (e.kind == 'one_off') ...[
                      SizedBox(width: 2),
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        tooltip: 'Transaction actions',
                        onSelected: (v) async {
                          final tx = _oneOffForEvent(e);
                          if (tx == null) return;
                          if (v == 'edit') {
                            await _showOneOffEditor(
                              initialDate: tx.date,
                              existing: tx,
                            );
                          }
                          if (v == 'delete') await _deleteOneOff(tx);
                          onContentChanged?.call();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
          Divider(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total adjustment',
                  style: TextStyle(
                    color: colors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${movement >= 0 ? '+' : ''}${_money(movement)}',
                style: TextStyle(
                  color: movement >= 0 ? colors.positive : colors.negative,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (anchor != null) ...[
            SizedBox(height: 10),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(detailRadius),
                border: Border.all(
                  color: colors.secondary.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        color: colors.secondary,
                        size: 19,
                      ),
                      SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Balance check resets this day',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Payments above are shown for context. The saved balance check is the source of truth for this date, so they are not counted again after the reset.',
                    style: TextStyle(color: colors.muted, fontSize: 11),
                  ),
                  SizedBox(height: 7),
                  Text(
                    'Saved balance',
                    style: TextStyle(
                      color: colors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      _money(anchor.totalCents),
                      style: TextStyle(
                        color: colors.secondary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (anchorAdjustment != null) ...[
                    Text(
                      'Reconciliation difference',
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${anchorAdjustment >= 0 ? '+' : ''}${_money(anchorAdjustment)}',
                        style: TextStyle(
                          color: anchorAdjustment >= 0
                              ? colors.positive
                              : colors.negative,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          SizedBox(height: 10),
          Container(
            padding: EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: d.lowBalance
                  ? const Color(0xFFF2C94C).withValues(alpha: 0.11)
                  : colors.positive.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(detailRadius),
              border: Border.all(
                color: d.lowBalance ? const Color(0xFFF2C94C) : colors.positive,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      d.lowBalance
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 20,
                      color: d.lowBalance ? colors.negative : colors.positive,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        d.lowBalance
                            ? 'End-of-day balance • Low balance'
                            : 'End-of-day balance • Above threshold',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _money(end),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: d.lowBalance ? colors.negative : colors.positive,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDayDialog(DayProjection d) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          var current = d;
          for (final item in widget.projection.days) {
            if (sameDay(item.date, d.date)) {
              current = item;
              break;
            }
          }
          return AlertDialog(
            title: const Text('Day breakdown'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: _dayDetails(
                  context,
                  current,
                  onContentChanged: () => setDialogState(() {}),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showDayQuickMenu(DayProjection d, {required bool wide}) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.north_east_rounded),
                ),
                title: const Text('Money out'),
                subtitle: Text('One-off expense on ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'out'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.south_west_rounded),
                ),
                title: const Text('Money in'),
                subtitle: Text('One-off income on ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'in'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_wallet_rounded),
                ),
                title: const Text('Balance check'),
                subtitle: Text('Set the real balance for ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'balance'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.open_in_full_rounded),
                ),
                title: const Text('Open day'),
                subtitle: const Text('View the full day breakdown'),
                onTap: () => Navigator.pop(sheetContext, 'open'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'in' || action == 'out') {
      await _showOneOffEditor(initialDate: d.date, initialDirection: action!);
    } else if (action == 'balance') {
      widget.onBalanceCheckRequested(d.date);
    } else if (action == 'open') {
      _update(() => selectedDayDate = d.date);
      if (!wide) await _showDayDialog(d);
    }
  }

  Future<void> _showAddMenu(DateTime date) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.north_east_rounded),
                ),
                title: const Text('Money out'),
                subtitle: Text('One-off expense on ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'out'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.south_west_rounded),
                ),
                title: const Text('Money in'),
                subtitle: Text('One-off income on ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'in'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_wallet_rounded),
                ),
                title: const Text('Balance check'),
                subtitle: Text('Set the real balance for ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'balance'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'in' || action == 'out') {
      await _showOneOffEditor(initialDate: date, initialDirection: action!);
    } else if (action == 'balance') {
      widget.onBalanceCheckRequested(date);
    }
  }
}
