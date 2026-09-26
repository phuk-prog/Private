import 'package:sqlite3/sqlite3.dart';

/// Explicit SQLite/sqlite3mc runtime settings for the live Money Calendar DB.
///
/// Money Calendar deliberately remains on rollback-journal mode until WAL has
/// separate encrypted migration/backup/crash-recovery evidence. Financial data
/// safety takes priority over the possible concurrency gain from WAL.
class DatabaseRuntimeProfile {
  static const int busyTimeoutMs = 5000;
  static const String journalMode = 'delete';
  static const int synchronousLevel = 3; // SQLite EXTRA.
  static const int tempStore = 2; // SQLite MEMORY.
  static const String lockingMode = 'normal';

  static void apply(Database database) {
    database.execute('PRAGMA foreign_keys=ON');
    database.execute('PRAGMA busy_timeout=$busyTimeoutMs');

    final journal = database
        .select('PRAGMA journal_mode=DELETE')
        .single
        .values
        .single
        .toString()
        .toLowerCase();
    if (journal != journalMode) {
      throw StateError(
        'SQLite refused required journal mode: $journal.',
      );
    }

    database.execute('PRAGMA synchronous=EXTRA');
    database.execute('PRAGMA temp_store=MEMORY');
    database.execute('PRAGMA locking_mode=NORMAL');
    verify(database);
  }

  static void verify(Database database) {
    final foreignKeys = _intPragma(database, 'foreign_keys');
    final busyTimeout = _intPragma(database, 'busy_timeout');
    final synchronous = _intPragma(database, 'synchronous');
    final tempStoreValue = _intPragma(database, 'temp_store');
    final journal = _textPragma(database, 'journal_mode').toLowerCase();
    final locking = _textPragma(database, 'locking_mode').toLowerCase();

    if (foreignKeys != 1) {
      throw StateError('SQLite foreign-key enforcement is not enabled.');
    }
    if (busyTimeout != busyTimeoutMs) {
      throw StateError(
        'SQLite busy timeout is $busyTimeout ms; expected $busyTimeoutMs ms.',
      );
    }
    if (journal != journalMode) {
      throw StateError(
        'SQLite journal mode is $journal; expected $journalMode.',
      );
    }
    if (synchronous != synchronousLevel) {
      throw StateError(
        'SQLite synchronous level is $synchronous; '
        'expected $synchronousLevel.',
      );
    }
    if (tempStoreValue != tempStore) {
      throw StateError(
        'SQLite temp_store is $tempStoreValue; expected $tempStore.',
      );
    }
    if (locking != lockingMode) {
      throw StateError(
        'SQLite locking mode is $locking; expected $lockingMode.',
      );
    }
  }

  static int _intPragma(Database database, String name) {
    final value = database.select('PRAGMA $name').single.values.single;
    if (value is int) return value;
    return int.parse(value.toString());
  }

  static String _textPragma(Database database, String name) =>
      database.select('PRAGMA $name').single.values.single.toString();
}
