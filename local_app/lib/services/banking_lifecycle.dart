import '../database.dart';
import '../models.dart';

class BankRetryPolicy {
  static Duration nextDelay(int failureCount) {
    if (failureCount <= 1) return const Duration(minutes: 1);
    if (failureCount == 2) return const Duration(minutes: 5);
    if (failureCount == 3) return const Duration(minutes: 15);
    if (failureCount == 4) return const Duration(hours: 1);
    return const Duration(hours: 6);
  }
}

String bankConnectionStatusLabel(String status) {
  switch (status) {
    case 'active':
      return 'Connected';
    case 'expiring_soon':
      return 'Renewal needed soon';
    case 'reauth_required':
      return 'Reconnect required';
    case 'expired':
      return 'Consent expired';
    case 'disconnected':
      return 'Disconnected';
    case 'error':
      return 'Sync unavailable';
    default:
      return 'Status unavailable';
  }
}

String _safeBankErrorCode(String value) {
  final normalized = value.trim().toLowerCase();
  final safe = RegExp(r'^[a-z0-9][a-z0-9_.-]{0,63}$');
  return safe.hasMatch(normalized) ? normalized : 'unspecified_error';
}

class BankingLifecycleService {
  final LocalDatabase store;

  const BankingLifecycleService(this.store);

  void refreshConsentState(String connectionRef, {DateTime? now}) {
    final current = store.bankConnectionState(connectionRef);
    if (current == null || current.status == 'disconnected') return;

    final clock = (now ?? DateTime.now()).toUtc();
    final expiry = current.consentExpiresAt?.toUtc();
    var status = current.status;
    var nextRetryAt = current.nextRetryAt;

    if (expiry != null && !expiry.isAfter(clock)) {
      status = 'expired';
      nextRetryAt = null;
    } else if (status == 'active' ||
        status == 'expiring_soon' ||
        status == 'expired') {
      if (expiry != null &&
          !expiry.isAfter(clock.add(const Duration(days: 7)))) {
        status = 'expiring_soon';
      } else {
        status = 'active';
      }
    }

    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: current.connectionRef,
        providerKey: current.providerKey,
        status: status,
        consentExpiresAt: current.consentExpiresAt,
        lastSuccessfulSyncAt: current.lastSuccessfulSyncAt,
        nextRetryAt: nextRetryAt,
        failureCount: current.failureCount,
        lastErrorCode: current.lastErrorCode,
        disconnectedAt: current.disconnectedAt,
      ),
    );
  }

  void recordSyncFailure(
    String connectionRef, {
    required String failureClass,
    required String sanitizedCode,
    DateTime? now,
  }) {
    final current = store.bankConnectionState(connectionRef);
    if (current == null) {
      throw ArgumentError('Unknown bank connection.');
    }
    if (current.status == 'disconnected') return;

    final clock = (now ?? DateTime.now()).toUtc();
    final failure = failureClass.trim().toLowerCase();
    final failures = current.failureCount + 1;
    final authBlocked = failure == 'auth' || failure == 'consent';
    final configBlocked = failure == 'configuration';
    final retryable =
        failure == 'transient' ||
        failure == 'network' ||
        failure == 'server' ||
        failure == 'rate_limit' ||
        failure == '429' ||
        failure == '5xx';

    String status;
    DateTime? nextRetryAt;
    if (authBlocked) {
      status = 'reauth_required';
      nextRetryAt = null;
    } else if (configBlocked || !retryable) {
      status = 'error';
      nextRetryAt = null;
    } else {
      status = 'error';
      nextRetryAt = clock.add(BankRetryPolicy.nextDelay(failures));
    }

    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: current.connectionRef,
        providerKey: current.providerKey,
        status: status,
        consentExpiresAt: current.consentExpiresAt,
        lastSuccessfulSyncAt: current.lastSuccessfulSyncAt,
        nextRetryAt: nextRetryAt,
        failureCount: failures,
        lastErrorCode: _safeBankErrorCode(sanitizedCode),
        disconnectedAt: current.disconnectedAt,
      ),
    );
  }

  void disconnect(
    String connectionRef, {
    bool deleteImportedHistory = false,
    DateTime? now,
  }) {
    store.disconnectBankConnection(
      connectionRef,
      deleteImportedHistory: deleteImportedHistory,
      disconnectedAt: (now ?? DateTime.now()).toUtc(),
    );
  }
}
