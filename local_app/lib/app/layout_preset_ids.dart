const moneyLayoutPresetIds=<String>[
  'ocean_tide','sun_glow','forest_cabin','desert_ledger',
  'sakura_pastel','tropical_bento','aurora_glass','mountain_scenic',
  'midnight_neon','coastal_breeze','sunset_copper','garden_mint',
  'arctic_blue','vintage_ledger','lavender_mist','slate_executive',
];

String moneyLayoutPresetIdForIndex(int index) =>
    moneyLayoutPresetIds[index.clamp(0,moneyLayoutPresetIds.length-1).toInt()];

int moneyLayoutIndexForPresetId(String? id) {
  final normalized=id?.trim().toLowerCase();
  final index=normalized==null?-1:moneyLayoutPresetIds.indexOf(normalized);
  return index<0?0:index;
}

String normalizeMoneyLayoutPresetId(String? id) =>
    moneyLayoutPresetIdForIndex(moneyLayoutIndexForPresetId(id));
