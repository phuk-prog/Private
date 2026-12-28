part of '../../main.dart';

const _paymentCategories = [
  'Income',
  'Housing',
  'Utilities',
  'Food',
  'Transport',
  'Insurance',
  'Subscriptions',
  'Savings',
  'Debt',
  'Health',
  'Education',
  'Other',
];
const _paymentIconLabels = <String, String>{
  'repeat': 'General',
  'salary': 'Salary / work',
  'home': 'Home',
  'electricity': 'Electricity',
  'wifi': 'Internet / Wi-Fi',
  'phone': 'Phone',
  'car': 'Car / transport',
  'groceries': 'Groceries',
  'streaming': 'Streaming',
  'insurance': 'Insurance',
  'savings': 'Savings',
  'health': 'Health',
  'education': 'Education',
  'subscription': 'Subscription',
  'debt': 'Debt / credit',
};

IconData _paymentIcon(String key) {
  switch (key) {
    case 'salary':
      return Icons.work_rounded;
    case 'home':
      return Icons.home_rounded;
    case 'electricity':
      return Icons.bolt_rounded;
    case 'wifi':
      return Icons.wifi_rounded;
    case 'phone':
      return Icons.phone_android_rounded;
    case 'car':
      return Icons.directions_car_rounded;
    case 'groceries':
      return Icons.shopping_basket_rounded;
    case 'streaming':
      return Icons.play_circle_fill_rounded;
    case 'insurance':
      return Icons.shield_rounded;
    case 'savings':
      return Icons.savings_rounded;
    case 'health':
      return Icons.health_and_safety_rounded;
    case 'education':
      return Icons.school_rounded;
    case 'subscription':
      return Icons.subscriptions_rounded;
    case 'debt':
      return Icons.credit_card_rounded;
    default:
      return Icons.repeat_rounded;
  }
}

Widget _automaticRow(bool automatic, ValueChanged<bool> onChanged) =>
    _SwitchRow(
      'Automatic',
      automatic
          ? 'Ticked off for you on the day'
          : 'Waits for you to tick it off',
      automatic,
      onChanged,
    );

const _directions = {'out': 'Money out', 'in': 'Money in'};
Map<String, String> _namesOf(List<String> values) => {
  for (final value in values) value: value,
};
