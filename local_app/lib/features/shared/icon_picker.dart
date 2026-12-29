part of '../../main.dart';

/// Shows the icon a payment has, in its category's colour.
class _IconRow extends StatelessWidget {
  final String iconKey;
  final String category;
  final String name;

  /// Given the picked icon, or null to let the name decide again.
  final ValueChanged<PaymentIcon?> onPicked;
  const _IconRow({
    required this.iconKey,
    required this.category,
    required this.name,
    required this.onPicked,
  });

  @override
  Widget build(BuildContext context) {
    final icon = paymentIconFor(key: iconKey, category: category, name: name);
    return _LinkRow(
      'Icon',
      detail: isChosenIcon(iconKey, category)
          ? icon.label
          : '${icon.label}, matched for you',
      trailing: _CategoryChip(category: category, icon: _iconData[icon.key]!),
      onTap: () async {
        final picked = await _openPage<_Picked<PaymentIcon?>>(
          context,
          'payment/icon',
          _IconPage(iconKey: iconKey, category: category, name: name),
        );
        if (picked != null) onPicked(picked.value);
      },
    );
  }
}

/// Every icon, starting with the ones for this payment's category.
class _IconPage extends StatefulWidget {
  final String iconKey;
  final String category;
  final String name;
  const _IconPage({
    required this.iconKey,
    required this.category,
    required this.name,
  });

  @override
  State<_IconPage> createState() => _IconPageState();
}

class _IconPageState extends State<_IconPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pick(PaymentIcon? icon) =>
      Navigator.of(context).pop(_Picked<PaymentIcon?>(icon));

  @override
  Widget build(BuildContext context) {
    final category = normalisedCategory(widget.category);
    final wanted = _search.text.trim().toLowerCase();
    final chosen = isChosenIcon(widget.iconKey, category);
    final current = paymentIconFor(
      key: widget.iconKey,
      category: category,
      name: widget.name,
    );
    final automatic = paymentIconFor(
      key: iconForCategory(category),
      category: category,
      name: widget.name,
    );
    final groups = {
      for (final group in [
        category,
        ..._paymentCategories.where((c) => c != category),
      ])
        group: [
          for (final icon in paymentIcons)
            if (icon.category == group &&
                (wanted.isEmpty ||
                    icon.label.toLowerCase().contains(wanted) ||
                    icon.names.any((n) => n.contains(wanted))))
              icon,
        ],
    };
    return _Page(
      title: 'Choose an icon',
      children: [
        TextField(
          key: const ValueKey('icon-search'),
          controller: _search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Search, such as music or Netflix',
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (wanted.isEmpty)
          _RowsCard([
            _LinkRow(
              'Match it for me',
              detail: 'Uses the name and category',
              trailing: _CategoryChip(
                category: category,
                icon: _iconData[automatic.key]!,
              ),
              onTap: () => _pick(null),
            ),
          ]),
        if (groups.values.every((icons) => icons.isEmpty))
          const _Note('No icons match that search.'),
        for (final group in groups.entries)
          if (group.value.isNotEmpty) ...[
            _Heading(group.key),
            _BlocksCard(
              padding: const EdgeInsets.all(8),
              child: LayoutBuilder(
                builder: (context, box) {
                  final across = _largeText(context)
                      ? 2
                      : math.max(3, box.maxWidth ~/ 96);
                  return Wrap(
                    children: [
                      for (final icon in group.value)
                        SizedBox(
                          width: box.maxWidth / across,
                          child: _tile(
                            icon,
                            selected: chosen && icon.key == current.key,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
      ],
    );
  }

  Widget _tile(PaymentIcon icon, {required bool selected}) {
    final palette = _BlocksPalette.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          key: ValueKey('icon-${icon.key}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _pick(icon),
          child: Container(
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                width: 2,
                color: selected ? palette.primary : Colors.transparent,
              ),
            ),
            child: Column(
              children: [
                _CategoryChip(
                  category: icon.category,
                  icon: _iconData[icon.key]!,
                ),
                const SizedBox(height: 6),
                Text(
                  icon.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
