part of '../../main.dart';

mixin _SettingsAppearanceModule on State<_SettingsPage> {
  Future<void> _showSettingsSection(String title, Widget Function() build);

  Widget _pickRow<T>(
    String label,
    Map<T, String> options,
    T value,
    ValueChanged<T>? apply,
  );

  Future<void> _showAppearance() async {
    void apply(VoidCallback change) {
      change();
      widget.onAppSettingsChanged();
      if (mounted) setState(() {});
    }

    await _showSettingsSection('Look and text size', () {
      final store = widget.store;
      return _RowsCard([
        _pickRow(
          'Light or dark',
          const {'light': 'Light', 'dark': 'Dark', 'system': 'Same as phone'},
          store.themeMode,
          (v) => apply(() => store.setThemeMode(v)),
        ),
        _pickRow(
          'Text size',
          const {'small': 'Small', 'normal': 'Normal', 'large': 'Large'},
          store.textSize,
          (v) => apply(() => store.setTextSize(v)),
        ),
        _pickRow(
          'Brightness',
          const {1: 'Normal', 2: 'Brighter', 3: 'Brightest'},
          store.brightnessLevel,
          (v) => apply(() => store.setBrightnessLevel(v)),
        ),
        _SwitchRow(
          'High contrast',
          'Stronger edges and text',
          store.highContrast,
          (v) => apply(() => store.setHighContrast(v)),
        ),
        _SwitchRow(
          'Less movement',
          'Pages change without sliding',
          store.reduceAnimation,
          (v) => apply(() => store.setReduceAnimation(v)),
        ),
      ]);
    });
  }
}
