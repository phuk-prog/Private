part of '../../main.dart';

extension _SettingsPlanning on _SettingsTabState {
  Future<void> _showCalendarSettings() async {
    await _showSettingsSection(
      'Calendar & planning',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: const Text('Low balance threshold'),
            subtitle: Text(
              'Highlight calendar days below ${_money(widget.store.lowBalanceThresholdCents)}',
            ),
            trailing: TextButton(
              onPressed: () async {
                final c = TextEditingController(
                  text: formatFinancialAmount(
                    widget.store.lowBalanceThresholdCents,
                  ),
                );
                final v = await showDialog<int>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Low balance threshold'),
                    content: TextField(
                      controller: c,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount $_currencySymbol',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          final result = parseFinancialAmount(
                            c.text,
                            allowNegative: true,
                          );
                          if (!result.isValid) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  financialInputErrorText(
                                    result.error,
                                    fieldName: 'Low balance threshold',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(d, result.minorUnits);
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                c.dispose();
                if (v != null) {
                  widget.store.setLowBalanceThresholdCents(v);
                  widget.onChanged();
                  if (mounted) _updateSettings(() {});
                }
              },
              child: const Text('Change'),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Bank balance correction threshold'),
            subtitle: Text(
              'When connected banking is enabled, replace the calculated cash balance when the bank differs by at least ${_money(widget.store.bankBalanceCorrectionThresholdCents)}.',
            ),
            trailing: TextButton(
              onPressed: () async {
                final c = TextEditingController(
                  text: formatFinancialAmount(
                    widget.store.bankBalanceCorrectionThresholdCents,
                  ),
                );
                final v = await showDialog<int>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Bank balance correction threshold'),
                    content: TextField(
                      controller: c,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: false,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount $_currencySymbol',
                        helperText:
                            'One app-wide threshold for all connected accounts.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          final result = parseFinancialAmount(c.text);
                          if (!result.isValid) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  financialInputErrorText(
                                    result.error,
                                    fieldName: 'Correction threshold',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.pop(d, result.minorUnits);
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                c.dispose();
                if (v != null) {
                  widget.store.setBankBalanceCorrectionThresholdCents(v);
                  if (mounted) _updateSettings(() {});
                }
              },
              child: const Text('Change'),
            ),
          ),
          const SizedBox(height: 8),
          const SizedBox(height: 10),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Working-day rules'),
            subtitle: Text(
              'Regional bank holidays are used when recurring payments apply their working-day adjustment.',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMoneySettings() async {
    void saved() {
      if (!mounted) return;
      widget.onAppSettingsChanged();
      _updateSettings(() {});
    }

    await _showSettingsSection(
      'Money & regional settings',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.currencyCode,
            decoration: const InputDecoration(labelText: 'Currency'),
            items: const [
              DropdownMenuItem(value: 'GBP', child: Text('GBP (£)')),
              DropdownMenuItem(value: 'EUR', child: Text('Euro (€)')),
              DropdownMenuItem(value: 'USD', child: Text('Dollar (\$)')),
            ],
            onChanged: widget.store.hasFinancialData
                ? null
                : (v) {
                    if (v != null) {
                      widget.store.setCurrencyCode(v);
                      saved();
                    }
                  },
          ),
          if (widget.store.hasFinancialData)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Currency is locked because financial amounts already exist. '
                'Changing currency requires an explicit conversion, not a symbol change.',
              ),
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.dateFormat,
            decoration: const InputDecoration(labelText: 'Date format'),
            items: const [
              DropdownMenuItem(value: 'DD/MM/YYYY', child: Text('DD/MM/YYYY')),
              DropdownMenuItem(value: 'MM/DD/YYYY', child: Text('MM/DD/YYYY')),
              DropdownMenuItem(value: 'YYYY-MM-DD', child: Text('YYYY-MM-DD')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setDateFormat(v);
                saved();
              }
            },
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.region,
            decoration: const InputDecoration(
              labelText: 'Location / bank holidays',
            ),
            items: const [
              DropdownMenuItem(
                value: 'england_wales',
                child: Text('England & Wales'),
              ),
              DropdownMenuItem(value: 'scotland', child: Text('Scotland')),
              DropdownMenuItem(
                value: 'northern_ireland',
                child: Text('Northern Ireland'),
              ),
            ],
            onChanged: (v) async {
              if (v == null || v == widget.store.region) return;
              final through = day(
                DateTime.now(),
              ).subtract(const Duration(days: 1));
              final frozen = buildRegionHistoryFreeze(
                recurring: widget.store.recurringPayments(),
                oldRegion: widget.store.region,
                customHolidays: widget.store.holidays(),
                through: through,
              );
              widget.store.setRegionPreservingHistory(
                v,
                through: through,
                frozenOccurrences: frozen,
              );
              widget.onChanged();
              if (mounted) _updateSettings(() {});
            },
          ),
        ],
      ),
    );
  }
}
