/// TYPE STUB ONLY (no behaviour). Signatures copied from the official
/// juliansteenbakker/flutter_secure_storage source, tag
/// flutter_secure_storage-v11.2.0 (commit 805638b, 2026-09-16), so our single
/// adapter can be type-checked without the Flutter SDK. Only the parts we use
/// are present. If something here differs from the real plugin, the stub is
/// wrong: fix the stub from the real source.
library;

class AppleOptions {
  const AppleOptions();
  static const AppleOptions defaultOptions = AppleOptions();
}

class IOSOptions extends AppleOptions {
  const IOSOptions();
  static const IOSOptions defaultOptions = IOSOptions();
}

class MacOsOptions extends AppleOptions {
  const MacOsOptions();
  static const MacOsOptions defaultOptions = MacOsOptions();
}

class LinuxOptions {
  const LinuxOptions();
  static const LinuxOptions defaultOptions = LinuxOptions();
}

class WindowsOptions {
  const WindowsOptions();
  static const WindowsOptions defaultOptions = WindowsOptions();
}

class WebOptions {
  const WebOptions();
  static const WebOptions defaultOptions = WebOptions();
}

class AndroidOptions {
  const AndroidOptions({
    bool resetOnError = true,
    bool migrateOnAlgorithmChange = true,
    bool migrateWithBackup = false,
    bool enforceBiometrics = false,
  });
  static const AndroidOptions defaultOptions = AndroidOptions();
}

class FlutterSecureStorage {
  const FlutterSecureStorage({
    this.iOptions = IOSOptions.defaultOptions,
    this.aOptions = AndroidOptions.defaultOptions,
    this.lOptions = LinuxOptions.defaultOptions,
    this.wOptions = WindowsOptions.defaultOptions,
    this.webOptions = WebOptions.defaultOptions,
    this.mOptions = MacOsOptions.defaultOptions,
  });

  final IOSOptions iOptions;
  final AndroidOptions aOptions;
  final LinuxOptions lOptions;
  final WindowsOptions wOptions;
  final WebOptions webOptions;
  final AppleOptions mOptions;

  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}

  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      null;

  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}
}
