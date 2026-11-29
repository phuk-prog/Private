part of '../../main.dart';

// Appearance/display settings are kept separate from Settings orchestration so
// future theme/layout changes do not require rewriting the full Settings file.
mixin _SettingsAppearanceModule on State<_SettingsTab> {
  bool _appearanceDefaultsBusy = false;

  Future<void> _showSettingsSection(String title, Widget child);

  Future<void> _chooseAppLayout() async {
    final current = widget.store.layoutStyle
        .clamp(0, moneyLayouts.length - 1)
        .toInt();
    final chosen = await showDialog<int>(
      context: context,
      builder: (_) => MoneyLayoutPicker(current: current),
    );
    if (chosen == null || chosen == current || !mounted) return;

    final target = moneyLayout(chosen);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Use ${target.name}?'),
        content: const Text(
          'Saving will reload Money Calendar’s interface to apply the new layout. '
          'Your financial data will not be changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save & apply'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;

    widget.store.setLayoutStyle(chosen);

    // Close Appearance before rebuilding MaterialApp. Wait for Flutter to
    // finish the frame that processes the pop instead of relying on a
    // device-speed-dependent fixed delay.
    Navigator.of(context).pop();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    widget.onAppSettingsChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${target.name} applied. Your data was not affected.'),
      ),
    );
  }

  Future<void> _restorePresetDefaults() async {
    if (_appearanceDefaultsBusy) return;
    _appearanceDefaultsBusy = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Restore preset defaults?'),
          content: const Text(
            'Restore this preset’s accent colour and comfortable spacing. '
            'Keep your selected layout, theme mode, brightness, text size, '
            'high contrast and Reduce animation preferences. '
            'Your financial data, currency and date format stay unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Restore defaults'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      widget.store.resetAppearanceOverrides();
      Navigator.of(context).pop();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      widget.onAppSettingsChanged();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preset defaults restored.')),
      );
    } finally {
      _appearanceDefaultsBusy = false;
    }
  }

  Future<void> _showAppearance() async {
    Widget groupTitle(String label) => Builder(
      builder: (sectionContext) {
        final theme = Theme.of(sectionContext);
        final foreground = moneyReadableHighlight(
          theme.colorScheme.onSurface,
          theme.scaffoldBackgroundColor,
          minimumRatio: 5,
        );
        return Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(
              label,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w900,
                color: foreground,
              ),
            ),
          ),
        );
      },
    );

    void saved() {
      if (!mounted) return;
      widget.onAppSettingsChanged();
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Appearance applied.')));
    }

    final activeLayout = moneyLayout(widget.store.layoutStyle);
    await _showSettingsSection(
      'Appearance & display',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          groupTitle('Presets'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.palette_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('App layout'),
            subtitle: Text('${activeLayout.name}\n${activeLayout.description}'),
            isThreeLine: true,
            trailing: OutlinedButton(
              onPressed: _chooseAppLayout,
              child: const Text('Change'),
            ),
          ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                '16 themed layouts • miniature previews use demo data only.',
                style: TextStyle(fontSize: 11),
              ),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.restore),
            title: const Text('Restore preset defaults'),
            subtitle: const Text(
              'Reset accent and spacing; keep accessibility preferences.',
            ),
            onTap: _restorePresetDefaults,
          ),
          groupTitle('Colour & Brightness'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.themeMode,
            decoration: const InputDecoration(labelText: 'Theme mode'),
            items: const [
              DropdownMenuItem(value: 'dark', child: Text('Dark')),
              DropdownMenuItem(value: 'light', child: Text('Light')),
              DropdownMenuItem(value: 'system', child: Text('System')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setThemeMode(v);
                saved();
              }
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: widget.store.brightnessLevel,
            decoration: const InputDecoration(labelText: 'App brightness'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('Level 1 • darkest')),
              DropdownMenuItem(value: 2, child: Text('Level 2')),
              DropdownMenuItem(value: 3, child: Text('Level 3 • brightest')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setBrightnessLevel(v);
                saved();
              }
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.accentColor,
            decoration: const InputDecoration(labelText: 'Accent colour'),
            items: const [
              DropdownMenuItem(value: 'teal', child: Text('Preset accent')),
              DropdownMenuItem(value: 'blue', child: Text('Blue')),
              DropdownMenuItem(value: 'purple', child: Text('Purple')),
              DropdownMenuItem(value: 'orange', child: Text('Orange')),
              DropdownMenuItem(value: 'coral', child: Text('Coral')),
              DropdownMenuItem(value: 'pink', child: Text('Pink')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setAccentColor(v);
                saved();
              }
            },
          ),
          groupTitle('Surfaces & Borders'),
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Surface depth, borders and component geometry come from the '
                'selected preset. Preset accent restores its native emphasis colour.',
              ),
            ),
          ),
          groupTitle('Layout & Navigation'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.layoutDensity,
            decoration: const InputDecoration(labelText: 'Layout density'),
            items: const [
              DropdownMenuItem(
                value: 'comfortable',
                child: Text('Comfortable'),
              ),
              DropdownMenuItem(value: 'compact', child: Text('Compact')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setLayoutDensity(v);
                saved();
              }
            },
          ),
          groupTitle('Calendar Display'),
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
          groupTitle('Accessibility'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: widget.store.textSize,
            decoration: const InputDecoration(labelText: 'Text size'),
            items: const [
              DropdownMenuItem(value: 'small', child: Text('Small')),
              DropdownMenuItem(value: 'normal', child: Text('Normal')),
              DropdownMenuItem(value: 'large', child: Text('Large')),
            ],
            onChanged: (v) {
              if (v != null) {
                widget.store.setTextSize(v);
                saved();
              }
            },
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.contrast),
            title: const Text('High contrast'),
            subtitle: const Text(
              'Increase edge and text contrast for readability',
            ),
            value: widget.store.highContrast,
            onChanged: (v) {
              widget.store.setHighContrast(v);
              saved();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.animation),
            title: const Text('Reduce animation'),
            subtitle: const Text(
              'Minimise motion effects and animated transitions',
            ),
            value: widget.store.reduceAnimation,
            onChanged: (v) {
              widget.store.setReduceAnimation(v);
              saved();
            },
          ),
        ],
      ),
    );
  }
}
