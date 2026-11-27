import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../native/native_bridge.dart';

/// Battery + smoothness rules for the whole app (session 16).
///
/// What it does:
/// - knows when Fyleon is in the background ([inBackground]) so background work (thumbnails...) waits instead of running
/// - keeps the picture memory (image cache) small, and shrinks it while the app is in the background
///   and when Android reports low memory (less memory = less garbage collection = less lag)
/// - "Battery saver" mode ([lite]): no list entrance animations, instant page changes; on by the user's switch or
///   automatically when the phone's own battery saver is on.
///
/// Flutter already stops drawing and animations by itself while the app is not visible.
class PowerManager with WidgetsBindingObserver {
  PowerManager._();

  static final PowerManager instance = PowerManager._();

  static const _keyMode = 'power_mode_v1'; // 'auto' (default) | 'on' | 'off'
  static const _normalCacheBytes = 64 << 20; // 64 MB of decoded pictures (Flutter default: 100 MB)
  static const _normalCacheCount = 400;
  static const _backgroundCacheBytes = 16 << 20;

  /// true while Fyleon is not on screen.
  final ValueNotifier<bool> inBackground = ValueNotifier<bool>(false);

  /// true = fewer animations, less background work.
  final ValueNotifier<bool> lite = ValueNotifier<bool>(false);

  SharedPreferences? _prefs;
  String _mode = 'auto';
  bool _phoneSaver = false;
  bool _installed = false;

  String get mode => _mode;

  bool get phoneSaverOn => _phoneSaver;

  /// Call once in main() after WidgetsFlutterBinding.ensureInitialized().
  void install(SharedPreferences prefs) {
    if (_installed) return;
    _installed = true;
    _prefs = prefs;
    _mode = prefs.getString(_keyMode) ?? 'auto';
    WidgetsBinding.instance.addObserver(this);
    _setCache(background: false);
    _update();
    unawaited(_checkPhoneSaver());
  }

  Future<void> setMode(String mode) async {
    _mode = const {'auto', 'on', 'off'}.contains(mode) ? mode : 'auto';
    await _prefs?.setString(_keyMode, _mode);
    _update();
  }

  void _update() => lite.value = liteFor(_mode, _phoneSaver);

  /// Pure rule (tested).
  static bool liteFor(String mode, bool phoneSaver) => mode == 'on' || (mode == 'auto' && phoneSaver);

  Future<void> _checkPhoneSaver() async {
    _phoneSaver = await NativeBridge.instance.isPowerSave();
    _update();
  }

  void _setCache({required bool background}) {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSizeBytes = background ? _backgroundCacheBytes : _normalCacheBytes;
    cache.maximumSize = _normalCacheCount;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bg = state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.detached;
    if (bg == inBackground.value) {
      if (state == AppLifecycleState.resumed) unawaited(_checkPhoneSaver());
      return;
    }
    inBackground.value = bg;
    _setCache(background: bg); // in the background: drop most decoded pictures (Android may kill big apps first)
    if (!bg) unawaited(_checkPhoneSaver()); // the phone's battery saver may have changed meanwhile
  }

  @override
  void didHaveMemoryPressure() {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
  }

  /// Waits until Fyleon is in the foreground again (no polling).
  Future<void> whileInBackground() {
    if (!inBackground.value) return Future.value();
    final c = Completer<void>();
    void l() {
      if (!inBackground.value && !c.isCompleted) {
        inBackground.removeListener(l);
        c.complete();
      }
    }

    inBackground.addListener(l);
    return c.future;
  }
}

/// Animation length that respects Battery saver (and Android's "Remove animations").
Duration motion(BuildContext context, Duration normal) {
  if (PowerManager.instance.lite.value || MediaQuery.disableAnimationsOf(context)) return Duration.zero;
  return normal;
}
