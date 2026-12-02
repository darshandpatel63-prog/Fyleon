/// [KeyStore] on top of the operating system's secret store (Android
/// Keystore, Windows, Linux Secret Service).
///
/// Pure Dart: the real plugin sits behind [SecureStringBackend], so the rules
/// below are tested without Flutter:
///  - fail closed: a store error is thrown, never returned as `null`
///    (`null` means "first run" and would create a new device identity);
///  - a stored value that is not valid base64 is an error, not "missing";
///  - every write is read back, so a store that silently drops data is caught;
///  - aliases are validated and namespaced (no path tricks, no clashes);
///  - error messages never contain key bytes.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../contracts/contracts.dart';
import '../../crypto/crypto_errors.dart';

/// The small string-only surface we need from the OS secret store.
abstract interface class SecureStringBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Best-effort: the Linux plugin reports a locked or missing keyring with the
/// code `KeyringLocked` (flutter_secure_storage 10.3+ changelog).
KeyStoreFailure classifyKeyStoreError(Object error) =>
    error.toString().contains('KeyringLocked')
        ? KeyStoreFailure.locked
        : KeyStoreFailure.failed;

final class SecureKeyStore implements KeyStore {
  SecureKeyStore({
    required SecureStringBackend backend,
    String namespace = defaultNamespace,
  })  : _backend = backend,
        _namespace = namespace;

  static const String defaultNamespace = 'tuviboo.key.';

  static final RegExp _aliasPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

  final SecureStringBackend _backend;
  final String _namespace;

  @override
  Future<Uint8List?> read(String alias) async {
    final key = _storageKey(alias);
    final text = await _guard('read', () => _backend.read(key));
    if (text == null) {
      return null;
    }
    try {
      final bytes = base64Decode(text);
      if (bytes.isEmpty) {
        throw const FormatException('empty');
      }
      return Uint8List.fromList(bytes);
    } on FormatException {
      throw const KeyStoreException('stored key is corrupt');
    }
  }

  @override
  Future<void> write(String alias, Uint8List bytes) async {
    final key = _storageKey(alias);
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes.length, 'bytes', 'must not be empty');
    }
    final encoded = base64Encode(bytes);
    await _guard('write', () => _backend.write(key, encoded));
    final stored = await _guard('read-back', () => _backend.read(key));
    if (stored != encoded) {
      throw const KeyStoreException('secure storage did not keep the key');
    }
  }

  @override
  Future<void> delete(String alias) async {
    final key = _storageKey(alias);
    await _guard('delete', () => _backend.delete(key));
  }

  String _storageKey(String alias) {
    if (!_aliasPattern.hasMatch(alias)) {
      throw ArgumentError.value(alias, 'alias', 'not a valid key alias');
    }
    return '$_namespace$alias';
  }

  Future<T> _guard<T>(String action, Future<T> Function() run) async {
    try {
      return await run();
    } on KeyStoreException {
      rethrow;
    } on Object catch (error) {
      // Only the error TYPE is kept: the platform text could contain details
      // we do not control.
      throw KeyStoreException(
        'secure storage $action failed (${error.runtimeType})',
        kind: classifyKeyStoreError(error),
      );
    }
  }
}
