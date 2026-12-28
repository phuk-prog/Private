import 'package:flutter/material.dart';

/// One fixed colour per payment category, shared by every Colour Blocks
/// screen so a colour always means the same thing.
const Map<String, Color> categoryColours = {
  'Income': Color(0xFF0B7A5B),
  'Housing': Color(0xFF3A45D6),
  'Utilities': Color(0xFFF5C022),
  'Food': Color(0xFFF47B4B),
  'Transport': Color(0xFF6CC5F0),
  'Insurance': Color(0xFF12717F),
  'Subscriptions': Color(0xFFB8358F),
  'Savings': Color(0xFFBBA8F7),
  'Debt': Color(0xFF8A1C3A),
  'Health': Color(0xFFF7A8C4),
  'Education': Color(0xFF7D4E24),
  'Other': Color(0xFF5B6685),
};

/// Lighter versions of the darkest colours, so they stay visible against the
/// dark background.
const Map<String, Color> _darkOverrides = {
  'Income': Color(0xFF12966F),
  'Housing': Color(0xFF6671F5),
  'Insurance': Color(0xFF2A98A8),
  'Subscriptions': Color(0xFFD257A9),
  'Debt': Color(0xFFC43A60),
  'Education': Color(0xFFB57C46),
  'Other': Color(0xFF7F8BB0),
};

String normalisedCategory(String category) {
  final wanted = category.trim().toLowerCase();
  for (final name in categoryColours.keys) {
    if (name.toLowerCase() == wanted) return name;
  }
  return 'Other';
}

Color categoryColour(String category, Brightness brightness) {
  final name = normalisedCategory(category);
  if (brightness == Brightness.dark) {
    return _darkOverrides[name] ?? categoryColours[name]!;
  }
  return categoryColours[name]!;
}
