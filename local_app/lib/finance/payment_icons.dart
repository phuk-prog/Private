import '../app/category_colours.dart' show normalisedCategory;

/// One icon a payment can have.
class PaymentIcon {
  /// What is saved with the payment.
  final String key;
  final String label;
  final String category;

  /// Words in a payment's name that mean this icon. Every word of a phrase
  /// has to be there.
  final List<String> names;
  const PaymentIcon(this.key, this.label, this.category, this.names);
}

/// Listed so that the first match is the closest one: "car insurance" comes
/// before "insurance", which comes before "car".
const paymentIcons = <PaymentIcon>[
  PaymentIcon('car_insurance', 'Car insurance', 'Insurance', [
    'car insurance',
    'van insurance',
    'motor insurance',
    'admiral',
    'hastings',
  ]),
  PaymentIcon('home_insurance', 'Home insurance', 'Insurance', [
    'home insurance',
    'house insurance',
    'contents insurance',
    'buildings insurance',
  ]),
  PaymentIcon('pet_insurance', 'Pet insurance', 'Insurance', [
    'pet insurance',
    'dog insurance',
    'cat insurance',
    'petplan',
  ]),
  PaymentIcon('travel_insurance', 'Travel insurance', 'Insurance', [
    'travel insurance',
    'holiday insurance',
  ]),
  PaymentIcon('phone_insurance', 'Phone insurance', 'Insurance', [
    'phone insurance',
    'mobile insurance',
    'gadget insurance',
  ]),
  PaymentIcon('life_insurance', 'Life insurance', 'Insurance', [
    'life insurance',
    'life cover',
  ]),
  PaymentIcon('breakdown', 'Breakdown cover', 'Insurance', [
    'breakdown',
    'rac',
    'aa',
  ]),
  PaymentIcon('cover', 'Insurance', 'Insurance', [
    'insurance',
    'cover',
    'warranty',
  ]),
  PaymentIcon('car_loan', 'Car finance', 'Debt', [
    'car loan',
    'car finance',
    'van loan',
    'pcp',
  ]),
  PaymentIcon('student_loan', 'Student loan', 'Debt', ['student loan']),
  PaymentIcon('loan', 'Loan', 'Debt', ['loan', 'finance', 'debt']),
  PaymentIcon('pay_later', 'Buy now, pay later', 'Debt', [
    'klarna',
    'clearpay',
    'laybuy',
    'catalogue',
    'pay later',
  ]),
  PaymentIcon('card', 'Credit card', 'Debt', [
    'credit',
    'barclaycard',
    'amex',
    'mastercard',
    'visa',
  ]),
  PaymentIcon('overdraft', 'Overdraft', 'Debt', ['overdraft']),
  PaymentIcon('owed', 'Money I owe someone', 'Debt', ['owed']),
  PaymentIcon('music', 'Music streaming', 'Subscriptions', [
    'spotify',
    'deezer',
    'tidal',
    'soundcloud',
    'apple music',
    'youtube music',
    'amazon music',
    'music',
  ]),
  PaymentIcon('audiobooks', 'Books and audiobooks', 'Subscriptions', [
    'audible',
    'kindle',
    'audiobook',
    'audiobooks',
    'scribd',
  ]),
  PaymentIcon('film', 'Films and cinema', 'Subscriptions', [
    'cinema',
    'odeon',
    'cineworld',
    'film',
    'films',
    'movie',
    'movies',
  ]),
  PaymentIcon('tv', 'TV streaming', 'Subscriptions', [
    'netflix',
    'disney',
    'prime',
    'youtube',
    'streaming',
    'tv',
    'hulu',
    'britbox',
    'paramount',
    'itvx',
    'crunchyroll',
    'hayu',
    'discovery',
    'dazn',
  ]),
  PaymentIcon('ai', 'AI', 'Subscriptions', [
    'ai',
    'chatgpt',
    'openai',
    'claude',
    'anthropic',
    'gemini',
    'copilot',
    'midjourney',
    'perplexity',
    'grok',
    'gpt',
  ]),
  PaymentIcon('games', 'Games', 'Subscriptions', [
    'xbox',
    'playstation',
    'psn',
    'nintendo',
    'steam',
    'gaming',
    'games',
    'game',
    'roblox',
    'fortnite',
    'twitch',
  ]),
  PaymentIcon('cloud', 'Cloud storage', 'Subscriptions', [
    'icloud',
    'dropbox',
    'onedrive',
    'cloud',
    'storage',
    'google one',
  ]),
  PaymentIcon('software', 'Apps and software', 'Subscriptions', [
    'adobe',
    'microsoft',
    'office',
    'canva',
    'notion',
    'software',
    'app',
    'apps',
    'github',
    'photoshop',
  ]),
  PaymentIcon('news', 'News and magazines', 'Subscriptions', [
    'news',
    'newspaper',
    'times',
    'guardian',
    'telegraph',
    'magazine',
  ]),
  PaymentIcon('podcasts', 'Podcasts', 'Subscriptions', [
    'podcast',
    'podcasts',
    'patreon',
  ]),
  PaymentIcon('gym', 'Gym', 'Subscriptions', [
    'gym',
    'fitness',
    'puregym',
    'strava',
    'peloton',
    'yoga',
    'pilates',
    'swimming',
  ]),
  PaymentIcon('sports_club', 'Sports club', 'Subscriptions', [
    'football',
    'rugby',
    'golf',
    'tennis',
    'cricket',
    'club',
  ]),
  PaymentIcon('delivery_pass', 'Delivery pass', 'Subscriptions', [
    'delivery',
    'deliveroo plus',
    'amazon',
  ]),
  PaymentIcon('security', 'Security and VPN', 'Subscriptions', [
    'vpn',
    'nordvpn',
    'norton',
    'mcafee',
    'antivirus',
    'password',
  ]),
  PaymentIcon('website', 'Website', 'Subscriptions', [
    'website',
    'domain',
    'hosting',
    'squarespace',
    'wix',
  ]),
  PaymentIcon('dating', 'Dating', 'Subscriptions', [
    'dating',
    'tinder',
    'hinge',
    'bumble',
  ]),
  PaymentIcon('lottery', 'Lottery', 'Subscriptions', [
    'lottery',
    'lotto',
    'raffle',
  ]),
  PaymentIcon('membership', 'Membership', 'Subscriptions', [
    'subscription',
    'membership',
    'trust',
  ]),
  PaymentIcon('mortgage', 'Mortgage', 'Housing', ['mortgage']),
  PaymentIcon('council', 'Council tax', 'Housing', ['council']),
  PaymentIcon('rent', 'Rent', 'Housing', ['rent', 'landlord', 'letting']),
  PaymentIcon('repairs', 'Repairs', 'Housing', [
    'repair',
    'repairs',
    'plumber',
    'builder',
    'decorating',
    'diy',
  ]),
  PaymentIcon('cleaning', 'Cleaning', 'Housing', [
    'cleaner',
    'cleaning',
    'window cleaner',
  ]),
  PaymentIcon('garden', 'Garden', 'Housing', [
    'garden',
    'gardener',
    'gardening',
  ]),
  PaymentIcon('furniture', 'Furniture', 'Housing', [
    'furniture',
    'sofa',
    'ikea',
  ]),
  PaymentIcon('house', 'Home', 'Housing', [
    'housing',
    'house',
    'home',
    'ground rent',
  ]),
  PaymentIcon('phone', 'Mobile phone', 'Utilities', [
    'phone',
    'mobile',
    'o2',
    'ee',
    'vodafone',
    'three',
    'giffgaff',
    'sim',
    'tesco mobile',
    'lebara',
    'voxi',
    'smarty',
  ]),
  PaymentIcon('internet', 'Internet', 'Utilities', [
    'broadband',
    'wifi',
    'internet',
    'bt',
    'sky',
    'virgin',
    'talktalk',
    'plusnet',
    'fibre',
  ]),
  PaymentIcon('water', 'Water', 'Utilities', ['water', 'sewage']),
  PaymentIcon('gas', 'Gas', 'Utilities', ['gas', 'boiler', 'heating', 'oil']),
  PaymentIcon('electricity_bill', 'Electricity', 'Utilities', [
    'electric',
    'electricity',
    'energy',
    'octopus',
    'edf',
    'ovo',
    'eon',
    'power',
  ]),
  PaymentIcon('bins', 'Bins', 'Utilities', ['bins', 'bin', 'rubbish']),
  PaymentIcon('landline', 'Landline', 'Utilities', ['landline']),
  PaymentIcon('takeaway', 'Takeaway', 'Food', [
    'takeaway',
    'deliveroo',
    'justeat',
    'ubereats',
    'just eat',
    'pizza',
    'dominos',
    'uber eats',
  ]),
  PaymentIcon('coffee', 'Coffee', 'Food', [
    'coffee',
    'costa',
    'starbucks',
    'cafe',
    'greggs',
    'pret',
  ]),
  PaymentIcon('drinks', 'Drinks', 'Food', [
    'pub',
    'drinks',
    'wine',
    'beer',
    'bar',
  ]),
  PaymentIcon('eating_out', 'Eating out', 'Food', [
    'restaurant',
    'dinner',
    'meal',
    'nandos',
    'mcdonalds',
    'kfc',
  ]),
  PaymentIcon('lunch', 'Lunches', 'Food', ['lunch', 'lunches']),
  PaymentIcon('meal_box', 'Meal box', 'Food', [
    'hellofresh',
    'gousto',
    'mindful chef',
  ]),
  PaymentIcon('shop', 'Groceries', 'Food', [
    'food',
    'groceries',
    'grocery',
    'shopping',
    'tesco',
    'asda',
    'aldi',
    'lidl',
    'sainsburys',
    'morrisons',
    'waitrose',
    'iceland',
    'ocado',
    'coop',
  ]),
  PaymentIcon('ev', 'Electric car charging', 'Transport', [
    'charging',
    'charger',
  ]),
  PaymentIcon('fuel', 'Fuel', 'Transport', [
    'fuel',
    'petrol',
    'diesel',
    'shell',
    'esso',
  ]),
  PaymentIcon('parking', 'Parking', 'Transport', ['parking', 'permit']),
  PaymentIcon('train', 'Train', 'Transport', [
    'train',
    'trainline',
    'railcard',
    'rail',
    'tram',
    'metro',
    'tube',
  ]),
  PaymentIcon('bus', 'Bus', 'Transport', ['bus', 'stagecoach']),
  PaymentIcon('taxi', 'Taxi', 'Transport', ['taxi', 'uber', 'cab']),
  PaymentIcon('bike', 'Bike', 'Transport', [
    'bike',
    'cycle',
    'cycling',
    'scooter',
  ]),
  PaymentIcon('car_tax', 'Car tax', 'Transport', [
    'car tax',
    'road tax',
    'dvla',
  ]),
  PaymentIcon('garage', 'MOT and repairs', 'Transport', [
    'mot',
    'garage',
    'tyres',
  ]),
  PaymentIcon('vehicle', 'Car', 'Transport', ['car', 'van']),
  PaymentIcon('flights', 'Flights', 'Transport', [
    'flight',
    'flights',
    'ryanair',
    'easyjet',
    'jet2',
  ]),
  PaymentIcon('dentist', 'Dentist', 'Health', ['dentist', 'dental']),
  PaymentIcon('medicine', 'Medicine', 'Health', [
    'prescription',
    'prescriptions',
    'medicine',
    'pharmacy',
    'boots',
  ]),
  PaymentIcon('optician', 'Optician', 'Health', [
    'optician',
    'opticians',
    'glasses',
    'specsavers',
    'lenses',
  ]),
  PaymentIcon('therapy', 'Therapy', 'Health', [
    'therapy',
    'therapist',
    'counselling',
  ]),
  PaymentIcon('hair', 'Hair and beauty', 'Health', [
    'hair',
    'haircut',
    'barber',
    'nails',
    'beauty',
  ]),
  PaymentIcon('doctor', 'Doctor', 'Health', ['doctor', 'hospital', 'physio']),
  PaymentIcon('wellbeing', 'Health', 'Health', [
    'health',
    'healthcare',
    'bupa',
  ]),
  PaymentIcon('childcare', 'Childcare', 'Education', [
    'childcare',
    'nursery',
    'childminder',
  ]),
  PaymentIcon('lessons', 'Lessons', 'Education', [
    'music lessons',
    'lesson',
    'lessons',
    'tuition',
    'tutor',
  ]),
  PaymentIcon('course', 'Course', 'Education', ['course', 'duolingo', 'udemy']),
  PaymentIcon('study', 'School', 'Education', [
    'school',
    'college',
    'university',
  ]),
  PaymentIcon('investments', 'Investments', 'Savings', [
    'invest',
    'investment',
    'investments',
    'shares',
    'trading212',
    'vanguard',
  ]),
  PaymentIcon('pension', 'Pension', 'Savings', ['pension']),
  PaymentIcon('trip', 'Holiday', 'Savings', ['holiday', 'holidays', 'trip']),
  PaymentIcon('deposit', 'House deposit', 'Savings', [
    'house deposit',
    'deposit',
  ]),
  PaymentIcon('rainy_day', 'Rainy day', 'Savings', ['emergency', 'rainy']),
  PaymentIcon('pot', 'Savings', 'Savings', ['savings', 'saving', 'isa']),
  PaymentIcon('charity', 'Charity', 'Other', [
    'charity',
    'donation',
    'oxfam',
    'unicef',
  ]),
  PaymentIcon('pets', 'Pets', 'Other', [
    'pet',
    'pets',
    'dog',
    'cat',
    'vet',
    'vets',
  ]),
  PaymentIcon('gift', 'Gifts', 'Other', [
    'gift',
    'gifts',
    'present',
    'birthday',
  ]),
  PaymentIcon('party', 'Celebrations', 'Other', [
    'christmas',
    'party',
    'wedding',
  ]),
  PaymentIcon('clothes', 'Clothes', 'Other', [
    'clothes',
    'clothing',
    'shoes',
    'vinted',
    'primark',
  ]),
  PaymentIcon('baby', 'Baby', 'Other', ['baby', 'nappies']),
  PaymentIcon('children', 'Children', 'Other', [
    'kids',
    'children',
    'toys',
    'pocket money',
  ]),
  PaymentIcon('shopping', 'Shopping', 'Other', ['ebay', 'argos']),
  PaymentIcon('bank_fees', 'Bank fees', 'Other', ['bank', 'fee', 'fees']),
  PaymentIcon('tax', 'Tax', 'Other', ['tax', 'hmrc']),
  PaymentIcon('fines', 'Fines', 'Other', ['fine', 'fines']),
  PaymentIcon('general', 'General', 'Other', []),
  PaymentIcon('wages', 'Wages', 'Income', ['wages', 'wage', 'salary', 'pay']),
  PaymentIcon('side_job', 'Side job', 'Income', ['freelance', 'overtime']),
  PaymentIcon('benefits', 'Benefits', 'Income', [
    'benefit',
    'benefits',
    'universal credit',
    'child benefit',
    'pip',
  ]),
  PaymentIcon('pension_in', 'Pension', 'Income', ['pension']),
  PaymentIcon('refund', 'Refund', 'Income', ['refund', 'cashback']),
  PaymentIcon('interest', 'Interest', 'Income', ['interest', 'dividend']),
  PaymentIcon('gift_in', 'Money gift', 'Income', ['gift', 'birthday']),
  PaymentIcon('sold', 'Something sold', 'Income', [
    'sold',
    'sale',
    'ebay',
    'vinted',
  ]),
  PaymentIcon('rent_in', 'Rent received', 'Income', ['rent', 'lodger']),
];

final Map<String, PaymentIcon> paymentIconsByKey = {
  for (final icon in paymentIcons) icon.key: icon,
};

/// Icons from before there was one for each kind of payment.
const _older = {
  'salary': 'wages',
  'home': 'house',
  'electricity': 'electricity_bill',
  'wifi': 'internet',
  'car': 'vehicle',
  'groceries': 'shop',
  'streaming': 'tv',
  'insurance': 'cover',
  'savings': 'pot',
  'health': 'wellbeing',
  'education': 'study',
  'subscription': 'membership',
  'debt': 'loan',
  'repeat': 'general',
};

/// The icon to start from in each category. It is saved until the user picks
/// one, and means the name decides.
String iconForCategory(String category) => switch (category) {
  'Income' => 'salary',
  'Housing' => 'home',
  'Utilities' => 'electricity',
  'Food' => 'groceries',
  'Transport' => 'car',
  'Insurance' => 'insurance',
  'Subscriptions' => 'subscription',
  'Savings' => 'savings',
  'Debt' => 'debt',
  'Health' => 'health',
  'Education' => 'education',
  _ => 'repeat',
};

/// Whether the user picked this icon, rather than leaving it to the name.
bool isChosenIcon(String key, String category) =>
    paymentIconsByKey.containsKey(key) ||
    (_older.containsKey(key) &&
        !const {'repeat', 'streaming', 'subscription'}.contains(key) &&
        key != iconForCategory(category));

PaymentIcon? _byName(String name, bool Function(PaymentIcon icon) allowed) {
  final words = name
      .toLowerCase()
      .replaceAll(RegExp("['’]"), '')
      .split(RegExp('[^a-z0-9]+'))
      .toSet();
  // A phrase says more than a single word, wherever it is in the list.
  for (final phrases in const [true, false]) {
    for (final icon in paymentIcons) {
      if (!allowed(icon)) continue;
      for (final match in icon.names) {
        if (match.contains(' ') == phrases &&
            match.split(' ').every(words.contains)) {
          return icon;
        }
      }
    }
  }
  return null;
}

/// The icon to show. One that was picked is kept. Otherwise the name decides,
/// as long as it belongs with the category.
PaymentIcon paymentIconFor({
  required String key,
  required String category,
  String name = '',
}) {
  final group = normalisedCategory(category);
  if (isChosenIcon(key, group)) {
    return paymentIconsByKey[key] ?? paymentIconsByKey[_older[key]]!;
  }
  final named = _byName(
    name,
    (icon) =>
        icon.category == group ||
        (group == 'Other' && icon.category != 'Income'),
  );
  return named ??
      (group == 'Debt'
          ? paymentIconsByKey[_debtThing(name)]!
          : paymentIconsByKey[_older[iconForCategory(group)]]!);
}

/// What a debt was for, when its name says only that: "Sofa", "Honda".
String _debtThing(String name) =>
    switch (_byName(name, (icon) => icon.category != 'Income')?.key) {
      'vehicle' || 'garage' => 'car_loan',
      final String key when !const {'general', 'cover'}.contains(key) => key,
      _ => 'loan',
    };

/// Suggests a category and starting icon from the payment's name.
(String, String) guessCategory(String name, {required bool moneyIn}) {
  final category = moneyIn
      ? 'Income'
      : _byName(name, (icon) => icon.category != 'Income')?.category ?? 'Other';
  return (category, iconForCategory(category));
}
