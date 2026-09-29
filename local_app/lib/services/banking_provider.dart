import '../models.dart';

abstract interface class ReadOnlyBankProvider {
  String get providerKey;
  Future<BankConsentResult> requestReadOnlyConsent();
  Future<List<ProviderTransactionFact>> fetchTransactions({
    required String connectionRef,
    DateTime? since,
  });
  Future<void> revoke(String connectionRef);
}

class BankConsentResult {
  final String connectionRef;
  final DateTime? expiresAt;
  const BankConsentResult({required this.connectionRef, this.expiresAt});
}

class ProviderTransactionFact {
  final String providerTransactionId;
  final DateTime bookedAt;
  final int amountCents;
  final String description;
  final String currencyCode;

  const ProviderTransactionFact({
    required this.providerTransactionId,
    required this.bookedAt,
    required this.amountCents,
    required this.description,
    required this.currencyCode,
  });
}

class BankingProviderRegistry {
  final Map<String, ReadOnlyBankProvider> _providers = {};

  void register(ReadOnlyBankProvider provider) {
    if (_providers.containsKey(provider.providerKey)) {
      throw StateError('Bank provider already registered.');
    }
    _providers[provider.providerKey] = provider;
  }

  ReadOnlyBankProvider? provider(String key) => _providers[key];
  List<String> get providerKeys => List.unmodifiable(_providers.keys);
}
