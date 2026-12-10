import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where secrets live (Android Keystore / iOS Keychain via flutter_secure_storage). Never SharedPreferences, never files in a project.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class PlatformSecretStore implements SecretStore {
  PlatformSecretStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// For tests only.
class MemorySecretStore implements SecretStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

final _tokenPattern = RegExp(r'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})\b');

/// Removes anything that looks like a GitHub token (and the exact [secrets]) from a text before it is shown or logged.
String redactSecrets(String text, {Iterable<String> secrets = const []}) {
  var out = text.replaceAll(_tokenPattern, '***');
  for (final s in secrets) {
    if (s.length >= 6) out = out.replaceAll(s, '***');
  }
  return out;
}
