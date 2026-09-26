import 'package:sqlite3/sqlite3.dart';

/// Versioned encryption profile for portable Recovery Backups.
///
/// Profile v1 intentionally pins the sqlite3mc defaults Money Calendar used
/// before profile versioning so existing backups remain compatible while
/// future sqlite3mc default changes cannot silently alter new backup crypto.
class RecoveryBackupCrypto {
  static const int profileVersion = 1;
  static const String cipher = 'chacha20';
  static const int kdfIterations = 64007;
  static const int legacyMode = 0;
  static const int plaintextHeaderSize = 0;
  static const int minimumNewPassphraseLength = 15;
  static const int maximumPassphraseLength = 256;
  static const int minimumLegacyRestorePassphraseLength = 8;

  static bool isValidNewPassphrase(String value) {
    final length = value.runes.length;
    return value.trim().isNotEmpty &&
        length >= minimumNewPassphraseLength &&
        length <= maximumPassphraseLength;
  }

  static void applyProfileAndKey(Database database, String passphrase) {
    database.execute("PRAGMA cipher='$cipher'");
    database.execute('PRAGMA legacy=$legacyMode');
    database.execute('PRAGMA kdf_iter=$kdfIterations');
    database.execute('PRAGMA plaintext_header_size=$plaintextHeaderSize');
    database.execute('PRAGMA hmac_check=1');
    _applyKey(database, passphrase);
  }

  /// Compatibility path for unversioned backups created before profile v1.
  /// This intentionally uses the library default configuration that older
  /// Money Calendar builds used.
  static void applyUnversionedCompatibilityKey(
    Database database,
    String passphrase,
  ) {
    _applyKey(database, passphrase);
  }

  static void _applyKey(Database database, String passphrase) {
    final escaped = passphrase.replaceAll("'", "''");
    database.execute("PRAGMA key='$escaped'");
  }
}
