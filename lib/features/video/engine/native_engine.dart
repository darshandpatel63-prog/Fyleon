import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/platform_utils.dart';
import 'fy_controller.dart';
import 'fy_models.dart';

const MethodChannel _ch = MethodChannel('fyleon/video');
final Map<int, NativeFyController> _players = {};
bool _handlerSet = false;

void _ensureHandler() {
  if (_handlerSet) return;
  _handlerSet = true;
  _ch.setMethodCallHandler((call) async {
    if (call.method == 'event' && call.arguments is Map) {
      final m = (call.arguments as Map).cast<Object?, Object?>();
      final id = m['id'];
      if (id is int) _players[id]?._onEvent(m);
    }
    return null;
  });
}

int _int(Object? v) => v is num ? v.toInt() : 0;

/// The quality engine (Media3 ExoPlayer in Kotlin). Events come from the phone, commands go to it.
class NativeFyController extends FyController {
  NativeFyController._(this.id);

  final int id;

  /// Set when the engine is missing / broken: no more tries in this run of the app.
  static bool unavailable = false;

  FyValue _v = const FyValue();
  List<FyTrack> _tracks = const [];
  final Completer<void> _ready = Completer<void>();
  final ValueNotifier<bool> _useTexture = ValueNotifier<bool>(false);
  bool _disposed = false;

  static Future<NativeFyController?> create(String path, {String decoder = 'hw'}) async {
    if (!isAndroid || unavailable) return null;
    _ensureHandler();
    try {
      final ok = await _ch.invokeMethod<bool>('available');
      if (ok != true) {
        unavailable = true;
        return null;
      }
      final id = await _ch.invokeMethod<int>('create', {'path': path, 'decoder': decoder});
      if (id == null) return null;
      final c = NativeFyController._(id);
      _players[id] = c;
      c.decoderUse.value = DecoderUse(mode: decoder == 'sw' ? 'sw' : 'hw');
      // the effects are attached inside 'create' (before Dart knew the id): ask for their info now
      unawaited(c._fetchFxInfo());
      return c;
    } catch (_) {
      unavailable = true;
      return null;
    }
  }

  Future<void> _fetchFxInfo() async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('fxInfo', {'id': id});
      if (m != null && !_disposed) fxInfo.value = FxInfo.fromMap(m);
    } catch (_) {}
  }

  @override
  String get engineName => 'quality';

  @override
  FyValue get value => _v;

  @override
  List<FyTrack> get tracks => _tracks;

  @override
  Future<void> initialize() => _ready.future.timeout(const Duration(seconds: 12));

  void _set(FyValue v) {
    _v = v;
    if (!_disposed) notifyListeners();
  }

  void _onEvent(Map<Object?, Object?> m) {
    if (_disposed) return;
    switch (m['type']) {
      case 'initialized':
        _v = _v.copyWith(
          isInitialized: true,
          duration: Duration(milliseconds: _int(m['durationMs'])),
          size: _sizeOf(m) ?? _v.size,
        );
        if (!_ready.isCompleted) _ready.complete();
        notifyListeners();
      case 'state':
        _set(_v.copyWith(isPlaying: m['playing'] == true, isBuffering: m['buffering'] == true));
      case 'position':
        final dur = _int(m['dur']);
        _set(_v.copyWith(position: Duration(milliseconds: _int(m['pos'])), duration: dur > 0 ? Duration(milliseconds: dur) : null));
      case 'size':
        final s = _sizeOf(m);
        if (s != null) _set(_v.copyWith(size: s));
      case 'tracks':
        final list = <FyTrack>[];
        final raw = m['tracks'];
        if (raw is List) {
          for (final t in raw) {
            if (t is Map) {
              final tr = FyTrack.fromMap(t.cast<Object?, Object?>());
              if (tr != null) list.add(tr);
            }
          }
        }
        _tracks = list;
        notifyListeners();
      case 'cues':
        cueText.value = (m['text'] as String?) ?? '';
      case 'firstFrame':
        _set(_v.copyWith(renderedFirstFrame: true));
      case 'completed':
        _set(_v.copyWith(isPlaying: false, position: _v.duration));
      case 'fxInfo':
        fxInfo.value = FxInfo.fromMap(m);
      case 'decoder':
        decoderUse.value = DecoderUse.fromMap(m);
      case 'error':
        final text = describeNativeError((m['code'] as String?) ?? '');
        if (!_ready.isCompleted) _ready.completeError(StateError(text));
        _set(_v.copyWith(hasError: true, errorDescription: text));
    }
  }

  Size? _sizeOf(Map<Object?, Object?> m) {
    final w = _int(m['width']);
    final h = _int(m['height']);
    return w > 0 && h > 0 ? Size(w.toDouble(), h.toDouble()) : null;
  }

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    if (_disposed) return;
    try {
      await _ch.invokeMethod<Object?>(method, {'id': id, ...?args});
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    _set(_v.copyWith(isPlaying: true));
    await _call('play');
  }

  @override
  Future<void> pause() async {
    _set(_v.copyWith(isPlaying: false));
    await _call('pause');
  }

  @override
  Future<void> seekTo(Duration position) async {
    _set(_v.copyWith(position: position));
    await _call('seekTo', {'ms': position.inMilliseconds});
  }

  @override
  Future<void> setLooping(bool looping) async {
    _set(_v.copyWith(isLooping: looping));
    await _call('loop', {'on': looping});
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _set(_v.copyWith(speed: speed));
    await _call('speed', {'v': speed});
  }

  @override
  Future<void> selectTrack(FyTrack track) => _call('selectTrack', {'kind': track.type, 'group': track.group, 'track': track.index});

  @override
  Future<void> disableTrack(String kind) => _call('disableTrack', {'kind': kind});

  @override
  Future<void> autoTrack(String kind) => _call('autoTrack', {'kind': kind});

  @override
  Future<void> setMaxVideoSize(int width, int height) => _call('maxSize', {'w': width, 'h': height});

  @override
  Future<void> setEnhance(double contrast, double brightness, double saturation) async {
    if (_disposed) return;
    try {
      final r = await _ch.invokeMethod<bool>('enhance', {'id': id, 'c': contrast, 'b': brightness, 's': saturation});
      final tex = r == true;
      if (_useTexture.value != tex) _useTexture.value = tex;
    } catch (_) {}
  }

  @override
  Future<void> setAudioFx(Map<String, Object?> fx) => _call('audioFx', fx);

  @override
  Future<void> setSkipSilence(bool on) => _call('skipSilence', {'on': on});

  @override
  Future<void> setVolume(double volume) => _call('volume', {'v': volume.clamp(0.0, 1.0)});

  @override
  Widget buildView() => NativeVideoView(id: id, useTexture: _useTexture);

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _players.remove(id);
    unawaited(_ch.invokeMethod<Object?>('dispose', {'id': id}).then<void>((_) {}, onError: (Object _) {}));
    _useTexture.dispose();
    super.dispose();
  }
}

/// The picture of the quality engine: a native SurfaceView (best quality, hardware scaling) or, while the picture colour
/// is changed, a TextureView. Hybrid composition, because a SurfaceView needs it.
class NativeVideoView extends StatelessWidget {
  const NativeVideoView({super.key, required this.id, required this.useTexture});

  final int id;
  final ValueListenable<bool> useTexture;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: useTexture,
      builder: (context, tex, _) {
        return PlatformViewLink(
          key: ValueKey('fyview-$id-$tex'),
          viewType: 'fyleon/video_view',
          surfaceFactory: (context, controller) => AndroidViewSurface(
            controller: controller as AndroidViewController,
            gestureRecognizers: const {},
            hitTestBehavior: PlatformViewHitTestBehavior.transparent,
          ),
          onCreatePlatformView: (params) {
            return PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: 'fyleon/video_view',
              layoutDirection: TextDirection.ltr,
              creationParams: <String, Object?>{'id': id, 'texture': tex},
              creationParamsCodec: const StandardMessageCodec(),
              onFocus: () => params.onFocusChanged(true),
            )
              ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
              ..create();
          },
        );
      },
    );
  }
}

/// Sound effects on ANOTHER player's Android audio session (used for audio-only / background mode, which plays through
/// just_audio). Returns what the phone supports, or null when not possible. Session 17.
Future<FxInfo?> applySessionFx(int session, Map<String, Object?> fx) async {
  if (!isAndroid || session <= 0) return null;
  try {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('sessionFx', {'session': session, 'fx': fx});
    return m == null ? null : FxInfo.fromMap(m);
  } catch (_) {
    return null;
  }
}

Future<void> releaseSessionFx() async {
  if (!isAndroid) return;
  try {
    await _ch.invokeMethod<Object?>('sessionFxRelease');
  } catch (_) {}
}
