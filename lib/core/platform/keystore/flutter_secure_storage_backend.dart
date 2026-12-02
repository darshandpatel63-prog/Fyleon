/// The ONLY file that touches the `flutter_secure_storage` plugin (pinned
/// 11.2.0, D-075). Everything else uses [SecureKeyStore].
///
/// Android: `resetOnError: false`. The plugin's default (true) silently WIPES
/// the stored data when the Keystore misbehaves, and our code would then make
/// a new device key = a new identity. With `false` the error is thrown, and
/// the app can ask the person to re-pair instead.
/// Android also needs `android:allowBackup="false"` in the manifest
/// (`scripts/patch_android_security.py`), as the plugin README requires.
///
/// Linux needs libsecret and a running keyring (gnome-keyring or KWallet).
/// Windows builds need the C++ ATL libraries. Neither is tested on a device.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_key_store.dart';

final class FlutterSecureStorageBackend implements SecureStringBackend {
  FlutterSecureStorageBackend({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: false),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
