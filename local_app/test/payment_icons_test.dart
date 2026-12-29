import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/category_colours.dart';
import 'package:money_calendar/finance/payment_icons.dart';

void main() {
  test('every icon has its own key, a real category and a picture', () {
    expect(paymentIconsByKey, hasLength(paymentIcons.length));
    final pictures = File(
      'lib/features/shared/payment_labels.dart',
    ).readAsStringSync();
    for (final icon in paymentIcons) {
      expect(categoryColours.keys, contains(icon.category));
      expect(pictures, contains("'${icon.key}': Icons."), reason: icon.key);
    }
    for (final category in categoryColours.keys) {
      final icon = paymentIconFor(
        key: iconForCategory(category),
        category: category,
      );
      expect(icon.category, category);
    }
  });

  test('names find the right category and icon', () {
    const wanted = {
      'Netflix': ('Subscriptions', 'tv'),
      'TV licence': ('Subscriptions', 'tv'),
      'Spotify': ('Subscriptions', 'music'),
      'YouTube Music': ('Subscriptions', 'music'),
      'Claude Pro': ('Subscriptions', 'ai'),
      'ChatGPT': ('Subscriptions', 'ai'),
      'Xbox Game Pass': ('Subscriptions', 'games'),
      'iCloud': ('Subscriptions', 'cloud'),
      'Gym': ('Subscriptions', 'gym'),
      'Rent': ('Housing', 'rent'),
      'Council tax': ('Housing', 'council'),
      'British Gas': ('Utilities', 'gas'),
      'Water': ('Utilities', 'water'),
      'Car insurance': ('Insurance', 'car_insurance'),
      'Insurance': ('Insurance', 'cover'),
      'Car loan': ('Debt', 'car_loan'),
      'Car tax': ('Transport', 'car_tax'),
      'Petrol': ('Transport', 'fuel'),
      "Sainsbury's": ('Food', 'shop'),
      'Music lessons': ('Education', 'lessons'),
      'School fees': ('Education', 'study'),
      'Something else': ('Other', 'general'),
    };
    for (final e in wanted.entries) {
      final (category, key) = guessCategory(e.key, moneyIn: false);
      final icon = paymentIconFor(key: key, category: category, name: e.key);
      expect((category, icon.key), e.value, reason: e.key);
    }
  });

  test('the icon belongs with the category, unless it was picked', () {
    // Streaming saved by an older version now shows what it is.
    expect(
      paymentIconFor(
        key: 'streaming',
        category: 'Subscriptions',
        name: 'Spotify',
      ).key,
      'music',
    );
    // The name suggests food, but the user filed it under Health.
    expect(
      paymentIconFor(
        key: iconForCategory('Health'),
        category: 'Health',
        name: 'Tesco',
      ).category,
      'Health',
    );
    expect(
      paymentIconFor(key: 'ai', category: 'Education', name: 'Tutor').key,
      'ai',
    );
    // Chosen in an older version, so it stays.
    expect(
      paymentIconFor(key: 'phone', category: 'Other', name: 'Gift').key,
      'phone',
    );
  });

  test('debts show what they were for', () {
    String debt(String name) =>
        paymentIconFor(key: 'debt', category: 'Debt', name: name).key;
    expect(debt('Car'), 'car_loan');
    expect(debt('Student loan'), 'student_loan');
    expect(debt('Barclaycard'), 'card');
    expect(debt('Sofa'), 'furniture');
    expect(debt('Bob'), 'loan');
  });
}
