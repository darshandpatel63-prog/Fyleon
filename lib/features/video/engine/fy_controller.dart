import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../core/utils/platform_utils.dart';
import 'fy_models.dart';
import 'native_engine.dart';

/// One player, whatever engine is behind it. The screen only talks to this.
/// - quality engine (`NativeFyController`): Media3, own picture surface, tracks, sound effects, Picture-in-Picture
/// - standard engine (`VideoPlayerAdapter`): the `video_player` plugin (the fallback that always worked)
abstract class FyController extends ChangeNotifier {
  FyValue get value;

  /// 'quality' or 'standard'
  String get engineName;

  bool get isNative => engineName == 'quality';

  Future<void> initialize();

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setLooping(bool looping);

  Future<void> setPlaybackSpeed(double speed);

  Widget buildView();

  // ---- quality engine only (the standard engine ignores these) ----

  /// The streams inside the file.
  List<FyTrack> get tracks => const [];

  /// Text of the subtitle that is inside the video right now.
  final ValueNotifier<String> cueText = ValueNotifier<String>('');

  /// Equalizer bands etc. (null until the phone reports them).
  final ValueNotifier<FxInfo?> fxInfo = ValueNotifier<FxInfo?>(null);

  /// Which decoders are used (quality engine reports them; the standard engine says 'std').
  late final ValueNotifier<DecoderUse> decoderUse = ValueNotifier<DecoderUse>(DecoderUse(mode: isNative ? 'hw' : 'std'));

  Future<void> selectTrack(FyTrack track) async {}

  Future<void> disableTrack(String kind) async {}

  Future<void> autoTrack(String kind) async {}

  Future<void> setMaxVideoSize(int width, int height) async {}

  /// contrast / brightness / saturation -1..1
  Future<void> setEnhance(double contrast, double brightness, double saturation) async {}

  Future<void> setAudioFx(Map<String, Object?> fx) async {}

  Future<void> setSkipSilence(bool on) async {}

  /// Player volume 0..1 (0 = mute). Does not change the phone's media volume.
  Future<void> setVolume(double volume) async {}

  @override
  void dispose() {
    cueText.dispose();
    fxInfo.dispose();
    decoderUse.dispose();
    super.dispose();
  }
}

/// The `video_player` plugin behind the common interface.
class VideoPlayerAdapter extends FyController {
  VideoPlayerAdapter(File file) : _c = VideoPlayerController.file(file) {
    _c.addListener(notifyListeners);
  }

  final VideoPlayerController _c;

  @override
  String get engineName => 'standard';

  @override
  FyValue get value {
    final v = _c.value;
    return FyValue(
      position: v.position,
      duration: v.duration,
      size: v.size,
      isInitialized: v.isInitialized,
      isPlaying: v.isPlaying,
      isBuffering: v.isBuffering,
      isLooping: v.isLooping,
      hasError: v.hasError,
      errorDescription: v.errorDescription,
      speed: v.playbackSpeed,
      renderedFirstFrame: v.isInitialized,
    );
  }

  @override
  Future<void> initialize() => _c.initialize();

  @override
  Future<void> play() => _c.play();

  @override
  Future<void> pause() => _c.pause();

  @override
  Future<void> seekTo(Duration position) => _c.seekTo(position);

  @override
  Future<void> setLooping(bool looping) => _c.setLooping(looping);

  @override
  Future<void> setPlaybackSpeed(double speed) => _c.setPlaybackSpeed(speed);

  @override
  Future<void> setVolume(double volume) => _c.setVolume(volume.clamp(0.0, 1.0));

  @override
  Widget buildView() => VideoPlayer(_c);

  @override
  void dispose() {
    _c.removeListener(notifyListeners);
    unawaited(_c.dispose());
    super.dispose();
  }
}

/// Opens [path] with the quality engine when wanted and possible, otherwise (or when it fails to start)
/// with the standard engine. Throws only when BOTH fail (damaged / unsupported file).
/// [decoder] 'hw' (hardware first) or 'sw' (software first), quality engine only.
Future<FyController> openController(String path, {required bool preferQuality, String decoder = 'hw'}) async {
  if (preferQuality && isAndroid) {
    final n = await NativeFyController.create(path, decoder: decoder);
    if (n != null) {
      try {
        await n.initialize();
        return n;
      } catch (_) {
        n.dispose();
      }
    }
  }
  final a = VideoPlayerAdapter(File(path));
  try {
    await a.initialize();
  } catch (_) {
    a.dispose();
    rethrow;
  }
  return a;
}
