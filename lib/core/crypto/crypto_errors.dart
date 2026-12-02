/// Errors from the crypto layer. Messages never contain keys, plaintext or
/// personal data (they may end up in logs).
library;

final class CryptoException implements Exception {
  const CryptoException(this.message);

  final String message;

  @override
  String toString() => 'CryptoException: $message';
}

/// Why the OS secret store refused. [locked] means "the user can fix it"
/// (for example a Linux keyring that is locked or not running).
enum KeyStoreFailure { locked, failed }

/// The secret store failed, or returned something we cannot trust.
///
/// IMPORTANT: a failing store must never look like "no key yet". Code that
/// reads a key treats `null` as "first run" and would then create a NEW
/// identity, so every error here is thrown, never turned into `null`.
/// Messages never contain key bytes or the backend's own error text.
final class KeyStoreException implements Exception {
  const KeyStoreException(this.message, {this.kind = KeyStoreFailure.failed});

  final String message;
  final KeyStoreFailure kind;

  @override
  String toString() => 'KeyStoreException: $message';
}
