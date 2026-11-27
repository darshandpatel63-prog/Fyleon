import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/full_screen_stack.dart';
import '../ads/ad_service.dart';
import '../files/domain/file_item.dart';
import '../viewer/audio_engine.dart';
import '../viewer/file_neighbors.dart';
import '../viewer/viewer_chrome.dart';
import '../viewer/viewer_prefs.dart';
import 'engine/fy_controller.dart';
import 'engine/fy_models.dart';
import 'engine/native_engine.dart';
import 'subtitle_parser.dart';
import 'video_models.dart';
import 'video_prefs.dart';
import 'video_quality_sheet.dart';
import 'video_settings_screen.dart';
import 'video_thumbs.dart';
import 'video_tools.dart';

List<String> _listFileNames(String dir) {
  try {
    return Directory(dir).listSync().whereType<File>().map((f) => p.basename(f.path)).toList();
  } catch (_) {
    return const [];
  }
}

class _Hud {
  const _Hud(this.icon, this.text, {this.value, this.alignment = Alignment.center});

  final IconData icon;
  final String text;
  final double? value;
  final Alignment alignment;
}

/// Video player (v1 + v2 engines + v3 tools): own gestures, subtitles, aspect modes, resume, folder queue, audio-only,
/// MX-style quick tool row, auto picture-in-picture on Home, A-B repeat, mirror, night mode, screenshot.
/// No ads are shown WHILE watching. Leaving the player may show one interstitial (AdService.onVideoClosed, capped).
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.item});

  final FileItem item;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> with WidgetsBindingObserver {
  late final VideoHistoryNotifier _history = ref.read(videoHistoryProvider.notifier);
  late VideoSettings _s = ref.read(videoSettingsProvider);
  late FileItem _item = widget.item;

  FyController? _c;
  VideoInfo? _info;
  String? _error;
  bool _loading = true;
  bool _ended = false;
  bool _completing = false;
  bool _lastPlaying = false;

  // queue
  List<FileItem> _queue = [];
  List<int> _order = [];
  int _qIndex = 0;
  VideoRepeat _repeat = VideoRepeat.off;
  bool _shuffle = false;

  // display
  late AspectMode _aspect = _s.defaultAspect;
  double _zoom = 1;
  double _panX = 0;
  double _panY = 0;
  double _speed = 1;
  Size _box = Size.zero;

  // controls
  final ValueNotifier<Duration> _pos = ValueNotifier(Duration.zero);
  final ValueNotifier<int?> _scrub = ValueNotifier(null);
  final ValueNotifier<_Hud?> _hud = ValueNotifier(null);
  bool _controls = true;
  bool _locked = false;
  bool _showRemaining = false;
  Timer? _hideTimer;
  Timer? _hudTimer;
  Duration? _resumedAt;
  Timer? _bannerTimer;
  int _lastSaveSec = 0;

  // gestures
  int _dragMode = 0; // 0 none, 1 seek, 2 brightness, 3 volume, 4 pan, 5 pinch
  Offset _startFocal = Offset.zero;
  double _startZoom = 1;
  double _startPanX = 0;
  double _startPanY = 0;
  Duration _seekStart = Duration.zero;
  Duration? _seekTarget;
  double _bright = 0.5;
  double _vol = 0.5;
  double _startBright = 0.5;
  double _startVol = 0.5;
  Offset _tapAt = Offset.zero;
  double _speedBeforeLongPress = 1;

  // engine
  bool _forceStandard = false; // the quality engine failed once for this video: use the standard player
  Duration? _resumeOverride;
  Timer? _firstFrameTimer;
  bool _pipRequested = false;
  Timer? _pipFallback;
  String _pipSig = '';
  StreamSubscription<String>? _pipControlSub;

  // v3 tools
  bool _muted = false;
  bool _night = false;
  bool _mirror = false;
  bool _vflip = false;
  AbLoop _ab = const AbLoop();
  DateTime _abLastJump = DateTime.fromMillisecondsSinceEpoch(0);
  final Stopwatch _watched = Stopwatch(); // real playing time (for the exit ad rule)
  AdService? _ads; // read in initState: ref must not be used in dispose()

  // v3.1
  late String _decMode = _s.decoder; // 'hw' | 'sw' (quality engine decoders)
  StreamSubscription<int?>? _audioFxSub; // sound effects in audio-only mode
  FxInfo? _audioFxInfo;
  int _dtTotal = 0; // double tap: running skip total
  DateTime? _dtAt;
  (int, bool)? _battery;

  // window changes we made (only these are undone on exit)
  bool _immersiveOn = false;
  bool _orientationTouched = false;

  // diagnostics + safety nets
  DecoderCheck? _decoder;
  String? _notice; // yellow banner: "no decoder", "software decoding", "no sound"...
  bool _stalled = false;
  Duration _lastPos = Duration.zero;
  DateTime _lastProgress = DateTime.now();
  Timer? _watchdog;
  Timer? _sleepTimer;
  DateTime? _sleepAt;
  bool _sleepAtEnd = false;

  // subtitles
  List<SubCue> _cues = [];
  String? _subPath;
  int _subDelayMs = 0;
  String _subEncoding = 'auto';
  bool _subOn = true;
  List<String> _sidecars = [];

  // audio-only mode (sound continues in the audio engine: notification + background)
  bool _audioMode = false;
  bool _autoAudio = false;
  bool _audioPlaying = false;
  StreamSubscription<Duration>? _audioPosSub;
  StreamSubscription<PlayerState>? _audioStateSub;

  AudioPlayer get _ap => AudioEngine.instance.player;

  bool get _isPlaying => _audioMode ? _audioPlaying : (_c?.value.isPlaying ?? false);

  Duration get _duration => _c?.value.duration ?? Duration.zero;

  // ------------------------------------------------------------------ lifecycle

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // no thumbnail / media work next to the player: it would fight the video decoder
    VideoThumbCache.paused = true;
    NativeBridge.instance.pipActive.addListener(_onPip);
    _pipControlSub = NativeBridge.instance.onPipControl.listen(_onPipControl);
    _ads = ref.read(adServiceProvider);
    if (_s.immersive) {
      _immersiveOn = true;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    if (_s.keepScreenOn) NativeBridge.instance.keepScreenOn(true);
    NativeBridge.instance.getBrightness().then((v) => _bright = v);
    NativeBridge.instance.getVolume().then((v) => _vol = v ?? _vol);
    _refreshBattery();
    _open(widget.item);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadQueue());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    _bannerTimer?.cancel();
    _watchdog?.cancel();
    _firstFrameTimer?.cancel();
    _sleepTimer?.cancel();
    _pipFallback?.cancel();
    _pipControlSub?.cancel();
    NativeBridge.instance.pipActive.removeListener(_onPip);
    // the small window must not open by itself any more once the player is closed
    NativeBridge.instance.setPip(auto: false, playing: false, width: 16, height: 9);
    VideoThumbCache.paused = false;
    // MX-Player style: maybe one interstitial AFTER leaving the player (never in the background / picture-in-picture)
    _watched.stop();
    final visible = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed && !NativeBridge.instance.pipActive.value;
    if (visible) _ads?.onVideoClosed(_watched.elapsed);
    _audioPosSub?.cancel();
    _audioStateSub?.cancel();
    _audioFxSub?.cancel();
    if (_audioMode) releaseSessionFx();
    _saveProgress();
    final c = _c;
    c?.removeListener(_onTick);
    c?.dispose();
    if (_audioMode) AudioEngine.instance.stop();
    if (_orientationTouched) SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    if (_immersiveOn) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    NativeBridge.instance.keepScreenOn(false);
    NativeBridge.instance.setBrightness(-1);
    _pos.dispose();
    _scrub.dispose();
    _hud.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (c == null) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_pipRequested || NativeBridge.instance.pipActive.value) return; // picture-in-picture keeps playing by itself
      if (_pipArmed) {
        // Home was pressed: Android opens the small window by itself (MX style). Only when it did NOT open
        // (PiP switched off for Fyleon in Android settings...) do the normal background handling.
        if (state == AppLifecycleState.inactive) return; // also the notification shade: do nothing
        _pipFallback?.cancel();
        _pipFallback = Timer(const Duration(milliseconds: 1500), () {
          if (!mounted || NativeBridge.instance.pipActive.value) return;
          final now = WidgetsBinding.instance.lifecycleState;
          if (now == AppLifecycleState.resumed || now == AppLifecycleState.inactive) return;
          _leaveToBackground();
        });
        return;
      }
      _leaveToBackground(); // as in v1 (also on "inactive")
    } else if (state == AppLifecycleState.resumed) {
      _pipFallback?.cancel();
      if (_audioMode && _autoAudio) _toVideo();
    }
  }

  void _leaveToBackground() {
    final c = _c;
    if (c == null || _audioMode || !c.value.isPlaying) return;
    if (ref.read(backgroundPlayProvider)) {
      _toAudio(auto: true);
    } else {
      c.pause();
    }
  }

  /// Android may open the picture-in-picture window by itself when Home is pressed.
  bool get _pipArmed => isAndroid && _s.autoPip && !_audioMode && !_ended && _error == null && (_c?.value.isPlaying ?? false);

  /// Tells Android the current video shape, play state and buttons (only when something changed).
  void _pipSync() {
    final c = _c;
    final size = c?.value.size ?? Size.zero;
    final w = size.width > 0 ? size.width.round() : 16;
    final h = size.height > 0 ? size.height.round() : 9;
    final auto = _s.autoPip && c != null && !_audioMode && !_ended && _error == null;
    final playing = c?.value.isPlaying ?? false;
    final prev = _prevIndex != null;
    final next = _nextIndex != null;
    final sig = '$auto|$playing|$w|$h|$prev|$next';
    if (sig == _pipSig) return;
    _pipSig = sig;
    NativeBridge.instance.setPip(auto: auto, playing: playing, width: w, height: h, hasPrev: prev, hasNext: next);
  }

  void _onPipControl(String cmd) {
    if (!mounted) return;
    switch (cmd) {
      case 'play':
      case 'pause':
        _togglePlay();
      case 'prev':
        final prev = _prevIndex;
        if (prev != null) _playIndex(prev);
      case 'next':
        final next = _nextIndex;
        if (next != null) _playIndex(next);
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------ queue

  Future<void> _loadQueue() async {
    final list = await loadSiblings(ref, widget.item);
    if (!mounted) return;
    final idx = list.indexWhere((f) => f.path == _item.path);
    setState(() {
      _queue = list;
      _qIndex = idx < 0 ? 0 : idx;
      _order = buildOrder(list.length, shuffle: _shuffle, first: _qIndex, seed: DateTime.now().millisecondsSinceEpoch);
    });
    _pipSync();
  }

  int? get _nextIndex => nextInOrder(_order, _qIndex, wrap: _repeat == VideoRepeat.all);

  int? get _prevIndex => previousInOrder(_order, _qIndex, wrap: _repeat == VideoRepeat.all);

  Future<void> _playIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _qIndex = index;
    await _open(_queue[index]);
  }

  // ------------------------------------------------------------------ opening

  Future<void> _open(FileItem item) async {
    await _saveProgress();
    final old = _c;
    old?.removeListener(_onTick);
    _c = null;
    if (_audioMode) await _toVideoCleanup();
    setState(() {
      _item = item;
      _loading = true;
      _error = null;
      _ended = false;
      _completing = false;
      _info = null;
      _cues = [];
      _subPath = null;
      _subDelayMs = 0;
      _sidecars = [];
      _zoom = 1;
      _panX = 0;
      _panY = 0;
      _resumedAt = null;
      _pos.value = Duration.zero;
      _notice = null;
      _stalled = false;
      _decoder = null;
      _ab = const AbLoop();
    });
    _lastPos = Duration.zero;
    _lastProgress = DateTime.now();
    old?.dispose(); // (void: the engine is released in the background)

    if (item.size == 0) {
      setState(() {
        _loading = false;
        _error = 'This file is empty (0 bytes), so there is nothing to play.';
      });
      return;
    }

    final c = await _tryOpen(item);
    if (c == null) return;
    if (!mounted) {
      c.dispose();
      return;
    }
    _c = c;
    c.addListener(_onTick);
    c.fxInfo.addListener(() => _applyAudioFx(c));
    await c.setLooping(_repeat == VideoRepeat.one);
    await c.setPlaybackSpeed(_speed);
    if (_muted) unawaited(c.setVolume(0));
    unawaited(_applyFx(c));
    _applyOrientation(c);
    _lastPlaying = false;
    _lastSaveSec = 0;
    setState(() => _loading = false);

    unawaited(_afterOpen(item, c));

    // resume point
    final override = _resumeOverride;
    _resumeOverride = null;
    final record = _history.of(item.path);
    final resume = override ?? (record == null ? null : resumePoint(Duration(milliseconds: record.positionMs), c.value.duration));
    if (resume != null && (override != null || _s.resumeMode != ResumeMode.never)) {
      var doResume = true;
      if (override == null && _s.resumeMode == ResumeMode.ask) {
        doResume = await _askResume(resume) ?? true;
      }
      if (doResume && mounted) {
        await c.seekTo(resume);
        if (override == null) _showResumeBanner(resume);
      }
    }
    if (!mounted) return;
    await c.play();
    _startWatchdog();
    _startFirstFrameGuard(c);
    _scheduleHide();
    _pipSync();
  }

  Future<bool?> _askResume(Duration at) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Continue watching?'),
        content: Text('You stopped at ${formatClock(at)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Start over')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Resume ${formatClock(at)}')),
        ],
      ),
    );
  }

  void _showResumeBanner(Duration at) {
    setState(() => _resumedAt = at);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _resumedAt = null);
    });
  }

  Future<void> _afterOpen(FileItem item, FyController c) async {
    // let the picture start first: no extra media work in the first moments
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted || _item.path != item.path) return;
    final info = await NativeBridge.instance.videoInfo(item.path);
    if (mounted && _item.path == item.path) setState(() => _info = info);
    unawaited(_checkDecoders(item, info));

    // subtitles next to the video
    final names = await compute(_listFileNames, p.dirname(item.path));
    if (!mounted || _item.path != item.path) return;
    final found = findSidecarNames(item.name, names).map((n) => p.join(p.dirname(item.path), n)).toList();
    setState(() => _sidecars = found);
    final record = _history.of(item.path);
    if (record?.subtitle != null && File(record!.subtitle!).existsSync()) {
      _subDelayMs = record.subDelayMs;
      await _loadSubtitleFile(record.subtitle!, quiet: true);
    } else if (_s.subAuto && found.isNotEmpty) {
      await _loadSubtitleFile(found.first, quiet: true);
    }
  }

  void _applyOrientation(FyController c) {
    if (_s.orientation != OrientationMode.system) _orientationTouched = true;
    switch (_s.orientation) {
      case OrientationMode.system:
        break;
      case OrientationMode.auto:
        final wide = c.value.aspectRatio >= 1;
        SystemChrome.setPreferredOrientations(wide
            ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
            : [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
      case OrientationMode.sensor:
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      case OrientationMode.landscape:
        SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      case OrientationMode.portrait:
        SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  void _rotate() {
    _orientationTouched = true;
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    SystemChrome.setPreferredOrientations(
      landscape ? [DeviceOrientation.portraitUp] : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    );
    _scheduleHide();
  }

  // ------------------------------------------------------------------ ticking

  void _onTick() {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    if (!_audioMode) _pos.value = v.position;
    if (v.position != _lastPos) {
      _lastPos = v.position;
      _lastProgress = DateTime.now();
      if (_stalled && mounted) setState(() => _stalled = false);
    }
    if (v.hasError && _error == null && mounted) {
      if (c.isNative && !_forceStandard) {
        _fallbackToStandard();
        return;
      }
      setState(() => _error = 'Playback stopped: ${v.errorDescription ?? 'unknown error'}');
      return;
    }
    if (v.isPlaying != _lastPlaying) {
      _lastPlaying = v.isPlaying;
      v.isPlaying ? _watched.start() : _watched.stop();
      if (mounted) setState(() {});
      if (v.isPlaying) _scheduleHide();
      _pipSync();
    }
    final abJump = _ab.jumpFor(v.position);
    if (abJump != null && !_audioMode && DateTime.now().difference(_abLastJump) > const Duration(milliseconds: 600)) {
      _abLastJump = DateTime.now();
      c.seekTo(abJump);
      return;
    }
    if (!_completing &&
        !_audioMode &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 300) &&
        !v.isPlaying &&
        !v.isLooping) {
      _completing = true;
      _onCompleted();
    }
    if (v.isPlaying && (v.position.inSeconds - _lastSaveSec).abs() >= 8) {
      _lastSaveSec = v.position.inSeconds;
      _saveProgress();
    }
  }

  Future<void> _onCompleted() async {
    final c = _c;
    if (c != null) {
      // finished: next time it starts from the beginning
      await _history.record(_item.path, position: Duration.zero, duration: c.value.duration, subtitle: _subPath, subDelayMs: _subDelayMs);
    }
    final next = _nextIndex;
    if (_sleepAtEnd) {
      _sleepAtEnd = false;
      _sleepAt = null;
      if (mounted) {
        setState(() {
          _ended = true;
          _controls = true;
        });
      }
      _pipSync();
      _toast('Sleep timer: stopped after this video');
    } else if (next != null && (_s.autoNext || _repeat == VideoRepeat.all)) {
      await _playIndex(next);
    } else if (mounted) {
      setState(() {
        _ended = true;
        _controls = true;
      });
      _pipSync();
    }
  }

  Future<void> _saveProgress() async {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final dur = c.value.duration;
    if (dur <= Duration.zero) return;
    final pos = _audioMode ? _pos.value : c.value.position;
    await _history.record(
      _item.path,
      position: pos > dur - const Duration(seconds: 10) ? Duration.zero : pos,
      duration: dur,
      subtitle: _subPath,
      subDelayMs: _subDelayMs,
    );
  }

  // ------------------------------------------------------------------ playback helpers

  Future<void> _togglePlay() async {
    final c = _c;
    if (c == null) return;
    if (_ended) {
      setState(() {
        _ended = false;
        _completing = false;
      });
      await _seekTo(Duration.zero);
    }
    if (_audioMode) {
      _audioPlaying ? await _ap.pause() : await _ap.play();
    } else {
      c.value.isPlaying ? await c.pause() : await c.play();
    }
    _scheduleHide();
    if (mounted) setState(() {});
  }

  Future<void> _seekTo(Duration target) async {
    final c = _c;
    if (c == null) return;
    var t = target;
    if (t < Duration.zero) t = Duration.zero;
    if (t > c.value.duration) t = c.value.duration;
    _completing = false;
    // BUG FIX (session 16): after the end, dragging / skipping back used to keep the "Play again" button on screen
    // (next to the pause button) until it was tapped. Going back from the end now leaves the "ended" state.
    if (_ended && !replayStillShown(t, c.value.duration) && mounted) {
      setState(() => _ended = false);
      _pipSync();
    }
    if (_audioMode) {
      await _ap.seek(t);
    } else {
      await c.seekTo(t);
    }
    _pos.value = t;
  }

  Future<void> _seekBy(int seconds, {Alignment hudAt = Alignment.center, int? shownSeconds}) async {
    final cur = _pos.value;
    await _seekTo(cur + Duration(seconds: seconds));
    final shown = shownSeconds ?? seconds;
    _showHud(_Hud(seconds < 0 ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded, '${shown > 0 ? '+' : ''}$shown s', alignment: hudAt));
    _scheduleHide();
  }

  Future<void> _setSpeed(double s) async {
    _speed = s;
    final c = _c;
    if (c == null) return;
    if (_audioMode) {
      await _ap.setSpeed(s);
    } else {
      await c.setPlaybackSpeed(s);
    }
    if (mounted) setState(() {});
  }

  void _cycleRepeat() {
    final next = VideoRepeat.values[(_repeat.index + 1) % VideoRepeat.values.length];
    setState(() => _repeat = next);
    _c?.setLooping(next == VideoRepeat.one);
    _toast(next == VideoRepeat.off ? 'Repeat off' : (next == VideoRepeat.one ? 'Repeat this video' : 'Repeat all'));
  }

  void _toggleShuffle() {
    setState(() {
      _shuffle = !_shuffle;
      _order = buildOrder(_queue.length, shuffle: _shuffle, first: _qIndex, seed: DateTime.now().millisecondsSinceEpoch);
    });
    _toast(_shuffle ? 'Shuffle on' : 'Shuffle off');
  }

  // ------------------------------------------------------------------ audio only / background

  Future<void> _toAudio({required bool auto}) async {
    final c = _c;
    if (c == null || _audioMode) return;
    final pos = c.value.position;
    _audioMode = true;
    _autoAudio = auto;
    await c.pause();
    if (mounted) setState(() {});
    try {
      await AudioEngine.instance.load(_item.path, _item.name, start: pos);
      await _ap.setSpeed(_speed);
      // equalizer / bass / surround / boost also in audio-only and background mode (session 17)
      final bands = c.fxInfo.value?.bands ?? const <FxBand>[];
      await _audioFxSub?.cancel();
      _audioFxSub = _ap.androidAudioSessionIdStream.listen((sid) async {
        if (sid == null || sid <= 0) return;
        _audioFxInfo = await applySessionFx(sid, buildAudioFx(_s.fx, bands));
      });
      _audioPosSub = _ap.positionStream.listen((d) => _pos.value = d);
      _audioStateSub = _ap.playerStateStream.listen((st) {
        final playing = st.playing && st.processingState != ProcessingState.completed;
        if (playing != _audioPlaying && mounted) setState(() => _audioPlaying = playing);
      });
      unawaited(_ap.play());
    } catch (_) {
      _audioMode = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _toVideoCleanup() async {
    await _audioPosSub?.cancel();
    await _audioStateSub?.cancel();
    await _audioFxSub?.cancel();
    _audioFxSub = null;
    _audioFxInfo = null;
    await releaseSessionFx();
    _audioPosSub = null;
    _audioStateSub = null;
    await AudioEngine.instance.stop();
    _audioMode = false;
    _autoAudio = false;
    _audioPlaying = false;
  }

  Future<void> _toVideo() async {
    final c = _c;
    if (c == null || !_audioMode) return;
    final pos = _ap.position;
    await _toVideoCleanup();
    await c.seekTo(pos);
    await c.play();
    if (mounted) setState(() {});
    _scheduleHide();
  }

  // ------------------------------------------------------------------ subtitles

  Future<void> _loadSubtitleFile(String path, {bool quiet = false}) async {
    try {
      final bytes = await File(path).readAsBytes();
      final text = decodeSubtitleBytes(bytes, encoding: _subEncoding);
      final cues = parseSubtitles(text, ext: p.extension(path).replaceFirst('.', ''));
      if (cues.isEmpty) {
        if (!quiet) _toast('No subtitles found in this file.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _cues = cues;
        _subPath = path;
        _subOn = true;
      });
      unawaited(_c?.disableTrack('text'));
      unawaited(_saveProgress());
    } catch (_) {
      if (!quiet) _toast('Could not read this subtitle file.');
    }
  }

  Future<void> _browseSubtitle() async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      _toast('Could not open the file picker.');
      return;
    }
    final path = picked?.path;
    if (path == null) return;
    final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
    if (!subtitleExtensions.contains(ext)) {
      _toast('Choose a subtitle file: .srt, .vtt, .ass or .ssa');
      return;
    }
    await _loadSubtitleFile(path);
  }

  void _openSubtitleSheet() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void both(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          Future<void> style(VideoSettings Function(VideoSettings) f) async {
            await ref.read(videoSettingsProvider.notifier).update(f);
            both(() => _s = ref.read(videoSettingsProvider));
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    title: const Text('Show subtitles'),
                    value: _subOn,
                    onChanged: (_cues.isEmpty && !(_c?.isNative ?? false)) ? null : (v) => both(() => _subOn = v),
                  ),
                  if (_c != null && _c!.isNative)
                    ListenableBuilder(
                      listenable: _c!,
                      builder: (context, _) {
                        final texts = _c!.tracks.where((t) => t.type == 'text').toList();
                        if (texts.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(padding: EdgeInsets.fromLTRB(20, 4, 20, 0), child: Text('Inside the video', style: TextStyle(fontWeight: FontWeight.w700))),
                            for (final t in texts)
                              ListTile(
                                dense: true,
                                leading: Icon(t.selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                                title: Text(t.describe()),
                                onTap: () async {
                                  await _c!.selectTrack(t);
                                  setState(() {
                                    _cues = [];
                                    _subPath = null;
                                    _subOn = true;
                                  });
                                  setSheet(() {});
                                },
                              ),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.subtitles_off_rounded),
                              title: const Text('No subtitles inside the video'),
                              onTap: () async {
                                await _c!.disableTrack('text');
                                setSheet(() {});
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  if (_sidecars.isNotEmpty) ...[
                    const Padding(padding: EdgeInsets.fromLTRB(20, 4, 20, 0), child: Text('Found next to the video', style: TextStyle(fontWeight: FontWeight.w700))),
                    for (final path in _sidecars)
                      ListTile(
                        dense: true,
                        leading: Icon(_subPath == path ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                        title: Text(sidecarLabel(p.basename(path), _item.name)),
                        subtitle: Text(p.basename(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () async {
                          await _loadSubtitleFile(path);
                          setSheet(() {});
                        },
                      ),
                  ],
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded),
                    title: const Text('Choose a subtitle file...'),
                    subtitle: Text(_subPath == null ? 'SRT, VTT, ASS, SSA' : 'Now: ${p.basename(_subPath!)}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () async {
                      await _browseSubtitle();
                      setSheet(() {});
                    },
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text('Delay: ${_subDelayMs >= 0 ? '+' : ''}${(_subDelayMs / 1000).toStringAsFixed(1)} s', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final ms in const [-1000, -100, 100, 1000])
                          OutlinedButton(
                            onPressed: () {
                              both(() => _subDelayMs += ms);
                              _saveProgress();
                            },
                            child: Text('${ms > 0 ? '+' : ''}${ms.abs() >= 1000 ? '${ms ~/ 1000} s' : '$ms ms'}'),
                          ),
                        TextButton(
                          onPressed: () {
                            both(() => _subDelayMs = 0);
                            _saveProgress();
                          },
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Size: ${_s.subSize}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Slider(
                    value: _s.subSize.toDouble(),
                    min: 12,
                    max: 48,
                    divisions: 18,
                    onChanged: (v) => style((s) => s.copyWith(subSize: v.round())),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        const Text('Colour', style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(width: 12),
                        for (var i = 0; i < subtitleColors.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: GestureDetector(
                              onTap: () => style((s) => s.copyWith(subColor: i)),
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Color(subtitleColors[i]),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: _s.subColor == i ? Theme.of(context).colorScheme.primary : Colors.black26, width: _s.subColor == i ? 3 : 1),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Outline'),
                    value: _s.subOutline,
                    onChanged: (v) => style((s) => s.copyWith(subOutline: v)),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Dark background'),
                    value: _s.subBackground,
                    onChanged: (v) => style((s) => s.copyWith(subBackground: v)),
                  ),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Height from the bottom: ${_s.subBottom}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Slider(
                    value: _s.subBottom.toDouble(),
                    min: 0,
                    max: 200,
                    onChanged: (v) => style((s) => s.copyWith(subBottom: v.round())),
                  ),
                  ListTile(
                    dense: true,
                    title: const Text('Old subtitle file shows strange letters?'),
                    subtitle: Text(_subEncoding == 'auto' ? 'Tap to read it as Latin-1 (Windows-1252)' : 'Reading as Latin-1. Tap to go back to automatic'),
                    onTap: () async {
                      both(() => _subEncoding = _subEncoding == 'auto' ? 'latin1' : 'auto');
                      if (_subPath != null) await _loadSubtitleFile(_subPath!);
                      setSheet(() {});
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(_scheduleHide);
  }

  // ------------------------------------------------------------------ controls visibility + HUD

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(Duration(seconds: _s.controlsHideSeconds), () {
      if (mounted && _isPlaying && _scrub.value == null) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) {
      _scheduleHide();
      _refreshBattery();
    }
  }

  void _showHud(_Hud h, {int ms = 900}) {
    _hud.value = h;
    _hudTimer?.cancel();
    _hudTimer = Timer(Duration(milliseconds: ms), () => _hud.value = null);
  }

  // ------------------------------------------------------------------ gestures

  void _onScaleStart(ScaleStartDetails d) {
    if (_locked) return;
    _startFocal = d.localFocalPoint;
    _startZoom = _zoom;
    _startPanX = _panX;
    _startPanY = _panY;
    _dragMode = 0;
    NativeBridge.instance.getVolume().then((v) {
      if (v != null) _vol = v;
    });
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_locked || !_s.gestures || _audioMode) return;
    final c = _c;
    if (c == null) return;

    if (d.pointerCount >= 2) {
      if (!_s.pinchZoom) return;
      _dragMode = 5;
      final z = (_startZoom * d.scale).clamp(1.0, 6.0);
      final delta = d.localFocalPoint - _startFocal;
      final size = _contentSize(c);
      final pan = clampPan(_startPanX + delta.dx, _startPanY + delta.dy, contentW: size.$1, contentH: size.$2, boxW: _box.width, boxH: _box.height, scale: z);
      setState(() {
        _zoom = z;
        _panX = pan.$1;
        _panY = pan.$2;
      });
      _showHud(_Hud(Icons.zoom_in_rounded, '${(z * 100).round()}%'), ms: 700);
      return;
    }

    final delta = d.localFocalPoint - _startFocal;
    if (_dragMode == 0) {
      if (delta.distance < 14) return;
      if (_zoom > 1.01) {
        _dragMode = 4;
      } else if (delta.dx.abs() > delta.dy.abs()) {
        if (!_s.seekGesture) return;
        _dragMode = 1;
        _seekStart = _pos.value;
      } else {
        final leftHalf = _startFocal.dx < _box.width / 2;
        final brightnessSide = _s.leftHanded ? !leftHalf : leftHalf;
        if (brightnessSide) {
          if (!_s.brightnessGesture) return;
          _dragMode = 2;
          _startBright = _bright;
        } else {
          if (!_s.volumeGesture) return;
          _dragMode = 3;
          _startVol = _vol;
        }
      }
    }

    switch (_dragMode) {
      case 1:
        final deltaMs = seekDeltaMs(delta.dx, _box.width, _duration.inMilliseconds, _s.sensitivity);
        var target = _seekStart + Duration(milliseconds: deltaMs);
        if (target < Duration.zero) target = Duration.zero;
        if (target > _duration) target = _duration;
        _seekTarget = target;
        final diff = target - _seekStart;
        _showHud(
          _Hud(diff.isNegative ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded,
              '${diff.isNegative ? '-' : '+'}${formatClock(diff.abs())}\n${formatClock(target)} / ${formatClock(_duration)}'),
          ms: 1200,
        );
      case 2:
        final bright = adjustFraction(_startBright, delta.dy, _box.height, _s.sensitivity);
        _bright = bright;
        NativeBridge.instance.setBrightness(bright);
        _showHud(_Hud(Icons.brightness_6_rounded, '${(bright * 100).round()}%', value: bright, alignment: _s.leftHanded ? Alignment.centerRight : Alignment.centerLeft), ms: 900);
      case 3:
        final vol = adjustFraction(_startVol, delta.dy, _box.height, _s.sensitivity);
        _vol = vol;
        NativeBridge.instance.setVolume(vol);
        _showHud(_Hud(vol == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, '${(vol * 100).round()}%', value: vol, alignment: _s.leftHanded ? Alignment.centerLeft : Alignment.centerRight), ms: 900);
      case 4:
        final contentSize = _contentSize(c);
        final panned = clampPan(_startPanX + delta.dx, _startPanY + delta.dy, contentW: contentSize.$1, contentH: contentSize.$2, boxW: _box.width, boxH: _box.height, scale: _zoom);
        setState(() {
          _panX = panned.$1;
          _panY = panned.$2;
        });
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_dragMode == 1 && _seekTarget != null) {
      _seekTo(_seekTarget!);
    }
    if (_dragMode == 5 && _zoom < 1.02) {
      setState(() {
        _zoom = 1;
        _panX = 0;
        _panY = 0;
      });
    }
    _seekTarget = null;
    _dragMode = 0;
  }

  (double, double) _contentSize(FyController c) {
    final vs = c.value.size;
    return displaySizeFor(_aspect,
        videoW: vs.width, videoH: vs.height, boxW: _box.width, boxH: _box.height, devicePixelRatio: MediaQuery.devicePixelRatioOf(context));
  }

  void _onDoubleTap() {
    if (_locked || !_s.gestures) return;
    final w = _box.width;
    final x = _tapAt.dx;
    if (_s.doubleTapSkip && (x < w * 0.35 || x > w * 0.65)) {
      // taps in the same direction add up: +10, +20, +30 s (YouTube / MX style)
      final step = x < w * 0.35 ? -_s.skipSeconds : _s.skipSeconds;
      final now = DateTime.now();
      _dtTotal = accumulateSkip(previousTotal: _dtTotal, previousAt: _dtAt, now: now, step: step);
      _dtAt = now;
      _seekBy(step, hudAt: step < 0 ? Alignment.centerLeft : Alignment.centerRight, shownSeconds: _dtTotal);
    } else {
      _togglePlay();
      _showHud(_Hud(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, _isPlaying ? 'Pause' : 'Play'), ms: 600);
    }
  }

  void _onLongPressStart(LongPressStartDetails d) {
    if (_locked || !_s.gestures || !_s.longPressSpeed || _audioMode) return;
    _speedBeforeLongPress = _speed;
    _setSpeed(_s.longPressRate);
    _showHud(_Hud(Icons.speed_rounded, '${_s.longPressRate}x'), ms: 60000);
  }

  void _onLongPressEnd(LongPressEndDetails d) {
    if (_locked || !_s.gestures || !_s.longPressSpeed || _audioMode) return;
    _setSpeed(_speedBeforeLongPress);
    _hud.value = null;
  }

  // ------------------------------------------------------------------ sheets

  void _showInfo() {
    final i = _info;
    final scheme = Theme.of(context).colorScheme;
    String line(String a, String b) => '$a: $b';
    final rows = <String>[
      line('Engine', _c == null ? '-' : (_c!.isNative ? 'Quality engine (Media3), ${_decMode == 'sw' ? 'software decoders first (SW)' : 'hardware decoders first (HW)'}' : 'Standard player')),
      if (_c != null && _c!.isNative && _c!.decoderUse.value.video != null) line('Decoder in use (video)', _c!.decoderUse.value.video!),
      if (_c != null && _c!.isNative && _c!.decoderUse.value.audio != null) line('Decoder in use (audio)', _c!.decoderUse.value.audio!),
      if (_c != null && _c!.isNative)
        line('Sound effects', (_c!.fxInfo.value?.anyEffect ?? false)
            ? 'working on audio session ${_c!.fxInfo.value!.session}${_c!.fxInfo.value!.control ? '' : ' (another app controls the equalizer)'}'
            : 'not available on this phone'),
      if (_c != null && !_c!.isNative) line('Sound effects', 'only with the quality engine'),
      if (_audioMode) line('Sound effects (audio only)', (_audioFxInfo?.anyEffect ?? false) ? 'working' : 'not available in audio-only mode on this phone'),
      line('Name', _item.name),
      line('Size', formatSize(_item.size)),
      line('Folder', p.dirname(_item.path)),
      if (i != null) ...[
        if (i.mime != null) line('Container', i.mime!),
        line('Duration', formatClock(i.duration)),
        if (i.width > 0) line('Resolution', '${i.width} x ${i.height}${i.rotation != 0 ? '  (rotated ${i.rotation} deg)' : ''}'),
        if (i.fps != null) line('Frame rate', '${i.fps!.toStringAsFixed(1)} fps'),
        if (i.bitrate > 0) line('Bit rate', '${(i.bitrate / 1000000).toStringAsFixed(2)} Mbit/s'),
        for (final t in i.video) line('Video', '${codecLabel(t.mime)}${t.width != null ? '  ${t.width}x${t.height}' : ''}${t.fps != null ? '  ${t.fps!.toStringAsFixed(1)} fps' : ''}'),
        for (final t in i.audio) line('Audio', '${codecLabel(t.mime)}${cleanLang(t.lang) != null ? '  ${cleanLang(t.lang)}' : ''}${t.channels != null ? '  ${t.channels} ch' : ''}${t.sampleRate != null ? '  ${t.sampleRate} Hz' : ''}'),
        for (final t in i.text) line('Subtitle track', '${codecLabel(t.mime)}${cleanLang(t.lang) != null ? '  ${cleanLang(t.lang)}' : ''}'),
      ] else
        'Stream details are not available for this file.',
      if (_decoder == null)
        line('Video decoder', 'not checked yet')
      else if (!_decoder!.supported)
        line('Video decoder', 'NONE on this phone for this codec')
      else
        line('Video decoder', '${_decoder!.name} (${_decoder!.software ? 'software' : 'hardware'})'),
      if (_decoder != null && _decoder!.decoders.isNotEmpty) line('All decoders', _decoder!.decoders.join(', ')),
      if (_decoder != null && _decoder!.anyMaxWidth > 0) line('Biggest picture this phone can decode', '${_decoder!.anyMaxWidth} x ${_decoder!.anyMaxHeight} (this codec)'),
      if (_c != null) for (final tr in _c!.tracks.where((x) => x.hdr != null)) line('HDR', '${tr.hdr}'),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            shrinkWrap: true,
            children: [
              const Text('Video details', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              for (final r in rows) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: SelectableText(r, style: TextStyle(color: scheme.onSurface, fontSize: 13.5))),
              if (i != null && i.text.isNotEmpty && !(_c?.isNative ?? false))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('The standard player cannot show subtitle tracks inside the video. Use the quality engine (HW / SW chip) or a .srt/.vtt/.ass file.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                ),
              if (i != null && i.audio.length > 1 && !(_c?.isNative ?? false))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('This video has several audio tracks. Choose one with the quality engine (Sound & picture).', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showQueue() {
    if (_queue.isEmpty) {
      _toast('No other videos in this folder.');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _queue.length,
            itemBuilder: (context, i) {
              final f = _queue[i];
              final current = i == _qIndex;
              return ListTile(
                dense: true,
                selected: current,
                leading: Icon(current ? Icons.play_circle_rounded : Icons.movie_rounded),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(formatSize(f.size)),
                onTap: () {
                  Navigator.pop(ctx);
                  if (!current) _playIndex(i);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    _hideTimer?.cancel();
    await Navigator.of(context).push(fadeSlideRoute(const VideoSettingsScreen()));
    if (!mounted) return;
    setState(() => _s = ref.read(videoSettingsProvider));
    final c = _c;
    if (c != null) _applyOrientation(c);
    NativeBridge.instance.keepScreenOn(_s.keepScreenOn);
    if (_s.immersive && !_immersiveOn) {
      _immersiveOn = true;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else if (!_s.immersive && _immersiveOn) {
      _immersiveOn = false;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _scheduleHide();
  }

  // ------------------------------------------------------------------ decoder notices + safety nets

  /// Is there a decoder for the picture and for the sound? Tells the owner in plain words instead of a black screen.
  Future<void> _checkDecoders(FileItem item, VideoInfo? info) async {
    if (info == null) return;
    final notes = <String>[];
    final v = info.video.isEmpty ? null : info.video.first;
    if (v != null) {
      final w = v.width ?? info.width;
      final h = v.height ?? info.height;
      final dc = await NativeBridge.instance.decoderCheck(v.mime, width: w, height: h);
      if (!mounted || _item.path != item.path) return;
      setState(() => _decoder = dc);
      if (dc != null && !dc.supported) {
        notes.add('This phone has no decoder for ${codecLabel(v.mime)}, so the picture may stay black. Try "Open with another app".');
      } else if (dc != null && !dc.sizeSupported && dc.maxWidth > 0) {
        notes.add('This video is ${w}x$h, but this phone\'s ${codecLabel(v.mime)} decoder handles up to ${dc.maxWidth}x${dc.maxHeight}. It may not play or may stutter.');
      } else if (dc != null && dc.software && math.max(w, h) >= 1280) {
        notes.add('This ${codecLabel(v.mime)} video is decoded by software (no hardware decoder). It can lag and heat the phone.');
      }
    }
    final seen = <String>{};
    for (final a in info.audio) {
      if (!seen.add(a.mime)) continue;
      final dc = await NativeBridge.instance.decoderCheck(a.mime, video: false);
      if (!mounted || _item.path != item.path) return;
      if (dc != null && !dc.supported) {
        notes.add('No sound: this phone cannot decode ${codecLabel(a.mime)} audio.');
      }
    }
    if (notes.isNotEmpty && mounted) setState(() => _notice = notes.join('\n'));
  }

  /// Playing but the position does not move for 6 seconds = something is wrong (busy / missing decoder).
  void _startWatchdog() {
    _watchdog?.cancel();
    _lastProgress = DateTime.now();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      final c = _c;
      if (c == null || !mounted || _audioMode || _stalled) return;
      final v = c.value;
      if (v.isPlaying && !v.isBuffering && DateTime.now().difference(_lastProgress) > const Duration(seconds: 6)) {
        setState(() => _stalled = true);
      }
    });
  }

  Future<void> _retry() async {
    await _open(_item);
  }

  Widget _noticeLayer() {
    if (_stalled) {
      return Positioned.fill(
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(20)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.hourglass_empty_rounded, color: Colors.white, size: 34),
                const SizedBox(height: 10),
                const Text('The video is not moving', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 6),
                Text(_notice ?? 'The phone\'s decoder may be busy or may not support this video.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.35)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton(onPressed: _retry, child: const Text('Try again')),
                    OutlinedButton(onPressed: () => NativeBridge.instance.openWith(_item.path), child: const Text('Open with another app')),
                    TextButton(onPressed: _showInfo, child: const Text('Details')),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    final n = _notice;
    if (n == null) return const SizedBox.shrink();
    return Positioned(
      left: 12,
      right: 12,
      top: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 64),
          child: Material(
            color: const Color(0xFFFFE08A),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _notice = null),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 20, color: Colors.black87),
                    const SizedBox(width: 10),
                    Expanded(child: Text(n, style: const TextStyle(color: Colors.black87, fontSize: 12.5, height: 1.3))),
                    const Icon(Icons.close_rounded, size: 18, color: Colors.black54),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _stepFrame(int dir) async {
    final c = _c;
    if (c == null || _audioMode) return;
    await c.pause();
    final fps = (_info?.fps ?? 30).clamp(5.0, 120.0);
    await _seekTo(_pos.value + Duration(microseconds: (1000000 / fps * dir).round()));
    _showHud(_Hud(dir > 0 ? Icons.skip_next_rounded : Icons.skip_previous_rounded, dir > 0 ? 'Next frame' : 'Previous frame'), ms: 700);
  }

  void _setSleep(Duration? after, {bool atEnd = false}) {
    _sleepTimer?.cancel();
    setState(() {
      _sleepAtEnd = atEnd;
      _sleepAt = after == null ? null : DateTime.now().add(after);
    });
    if (after != null) {
      _sleepTimer = Timer(after, () async {
        if (!mounted) return;
        final c = _c;
        if (_audioMode) {
          await _ap.pause();
        } else {
          await c?.pause();
        }
        setState(() => _sleepAt = null);
        _toast('Sleep timer: paused');
      });
    }
    _toast(after == null && !atEnd ? 'Sleep timer off' : (atEnd ? 'Will stop after this video' : 'Will pause in ${after!.inMinutes} min'));
  }

  Future<void> _sleepDialog() async {
    _hideTimer?.cancel();
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Sleep timer'),
        children: [
          for (final m in const [15, 30, 45, 60, 90]) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, m), child: Text('Pause in $m minutes')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, -2), child: const Text('Custom time...')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, -1), child: const Text('Stop after this video')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 0), child: const Text('Off')),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == -2) {
      await _customSleep();
    } else if (choice == 0) {
      _setSleep(null);
    } else if (choice == -1) {
      _setSleep(null, atEnd: true);
    } else {
      _setSleep(Duration(minutes: choice));
    }
    _scheduleHide();
  }

  // ------------------------------------------------------------------ engine, quality, PiP

  /// Opens the video with the quality engine (when wanted) or the standard one. null = it failed (the error screen is shown).
  Future<FyController?> _tryOpen(FileItem item) async {
    try {
      return await openController(item.path, preferQuality: _s.qualityEngine && !_forceStandard, decoder: _decMode);
    } catch (e) {
      final info = await NativeBridge.instance.videoInfo(item.path);
      if (!mounted) return null;
      setState(() {
        _loading = false;
        _info = info;
        _error = explainPlaybackError(info);
      });
      return null;
    }
  }

  /// A black picture cannot be seen from Dart, but the quality engine says when the first picture was drawn.
  void _startFirstFrameGuard(FyController c) {
    _firstFrameTimer?.cancel();
    if (!c.isNative) return;
    _firstFrameTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || _c != c || _audioMode) return;
      if (c.value.size.width > 0 && !c.value.renderedFirstFrame && c.value.isPlaying) _fallbackToStandard();
    });
  }

  /// The quality engine did not start or stopped: continue with the standard player at the same place.
  Future<void> _fallbackToStandard() async {
    if (_forceStandard) return;
    _forceStandard = true;
    _resumeOverride = _pos.value;
    _toast('Switching to the standard player');
    await _open(_item);
  }

  Future<void> _applyFx(FyController c) async {
    final fx = _s.fx;
    final e = fx.enhance;
    await c.setEnhance(e.contrast, e.brightness, e.saturation);
    await c.setSkipSilence(fx.skipSilence);
    final lim = pictureLimits[fx.maxHeight] ?? (0, 0);
    await c.setMaxVideoSize(lim.$1, lim.$2);
    _applyAudioFx(c);
  }

  void _applyAudioFx(FyController c) {
    if (!c.isNative || _c != c) return;
    c.setAudioFx(buildAudioFx(_s.fx, c.fxInfo.value?.bands ?? const []));
  }

  void _openQuality() {
    final c = _c;
    if (c == null) return;
    _hideTimer?.cancel();
    showQualitySheet(
      context,
      controller: c,
      fx: _s.fx,
      onChanged: (fx) async {
        await ref.read(videoSettingsProvider.notifier).update((s) => s.copyWith(fx: fx));
        if (!mounted) return;
        setState(() => _s = ref.read(videoSettingsProvider));
        _applyFx(c);
      },
      onUseQualityEngine: () async {
        await ref.read(videoSettingsProvider.notifier).update((s) => s.copyWith(qualityEngine: true));
        _forceStandard = false;
        NativeFyController.unavailable = false;
        if (!mounted) return;
        setState(() => _s = ref.read(videoSettingsProvider));
        Navigator.of(context).pop();
        _resumeOverride = _pos.value;
        _open(_item);
      },
    ).whenComplete(_scheduleHide);
  }

  Future<void> _enterPip() async {
    final c = _c;
    if (c == null || _audioMode) return;
    final s = c.value.size;
    _pipRequested = true;
    final ok = await NativeBridge.instance.enterPip(s.width.round().clamp(1, 100000), s.height.round().clamp(1, 100000));
    if (!ok) {
      _pipRequested = false;
      _toast('Picture in picture is not available on this phone.');
    }
  }

  void _onPip() {
    if (!mounted) return;
    final on = NativeBridge.instance.pipActive.value;
    _pipFallback?.cancel();
    setState(() {
      if (on) {
        _controls = false;
      } else {
        _pipRequested = false;
        _controls = true;
      }
    });
    if (!on) {
      _scheduleHide();
      // small window closed with X (the app does not come back to the front) = stop, like MX Player.
      // Tapped "full screen" = the app comes back (resumed) and keeps playing.
      Timer(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        final st = WidgetsBinding.instance.lifecycleState;
        if (st != AppLifecycleState.resumed && !_audioMode) {
          _c?.pause();
          _saveProgress();
        }
      });
    }
  }

  // ------------------------------------------------------------------ v3.1: decoder chip, battery, clock

  Future<void> _refreshBattery() async {
    final b = await NativeBridge.instance.battery();
    if (mounted && b != _battery) setState(() => _battery = b);
  }

  String _statusText() {
    final t = TimeOfDay.now();
    final clock = MaterialLocalizations.of(context).formatTimeOfDay(t, alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    final b = _battery;
    return b == null ? clock : '$clock  ${b.$1}%${b.$2 ? '+' : ''}';
  }

  /// MX-style HW / SW: reopen the same video at the same place with other decoders (or the standard player).
  Future<void> _switchDecoder(String mode) async {
    _resumeOverride = _pos.value;
    if (mode == 'std') {
      _forceStandard = true;
      _toast('Standard player');
    } else {
      _forceStandard = false;
      NativeFyController.unavailable = false;
      _decMode = mode;
      await ref.read(videoSettingsProvider.notifier).update((s) => s.copyWith(decoder: mode, qualityEngine: true));
      if (!mounted) return;
      _s = ref.read(videoSettingsProvider);
      _toast(mode == 'sw' ? 'SW decoder: software first' : 'HW decoder: hardware first');
    }
    await _open(_item);
  }

  Widget _decoderChip(FyController c) {
    return ValueListenableBuilder<DecoderUse>(
      valueListenable: c.decoderUse,
      builder: (context, d, _) => PopupMenuButton<String>(
        tooltip: 'Decoder (HW / SW)',
        onOpened: () => _hideTimer?.cancel(),
        onSelected: (v) {
          _switchDecoder(v);
          _scheduleHide();
        },
        itemBuilder: (context) => [
          CheckedPopupMenuItem(value: 'hw', checked: c.isNative && _decMode == 'hw', child: const Text('HW: hardware decoder (best battery)')),
          CheckedPopupMenuItem(value: 'sw', checked: c.isNative && _decMode == 'sw', child: const Text('SW: software decoder (if the picture is broken)')),
          CheckedPopupMenuItem(value: 'std', checked: !c.isNative, child: const Text('Standard player')),
        ],
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(border: Border.all(color: Colors.white70), borderRadius: BorderRadius.circular(6)),
          child: Text(d.chip, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }

  Future<void> _customSleep() async {
    var minutes = 20.0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Pause in ${minutes.round()} minutes'),
          content: Slider(value: minutes, min: 1, max: 240, divisions: 239, label: '${minutes.round()} min', onChanged: (v) => set(() => minutes = v)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Start')),
          ],
        ),
      ),
    );
    if (ok == true) _setSleep(Duration(minutes: minutes.round()));
  }

  // ------------------------------------------------------------------ v3 quick tools

  Future<void> _runTool(VideoTool t) async {
    _scheduleHide();
    switch (t) {
      case VideoTool.soundPicture:
        _openQuality();
      case VideoTool.speed:
        await _speedSheet();
      case VideoTool.screenshot:
        await _screenshot();
      case VideoTool.audioOnly:
        _audioMode ? await _toVideo() : await _toAudio(auto: false);
      case VideoTool.rotate:
        _rotate();
      case VideoTool.mute:
        setState(() => _muted = !_muted);
        await _c?.setVolume(_muted ? 0 : 1);
        _showHud(_Hud(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, _muted ? 'Muted' : 'Sound on'), ms: 700);
      case VideoTool.abRepeat:
        final next = _ab.tap(_pos.value);
        setState(() => _ab = next);
        _toast(next.active
            ? 'A-B repeat: ${formatClock(next.a!)} - ${formatClock(next.b!)}'
            : (next.a != null ? 'Point A set at ${formatClock(next.a!)}. Tap again for point B.' : 'A-B repeat off'));
      case VideoTool.night:
        setState(() => _night = !_night);
        _showHud(_Hud(Icons.nightlight_round, _night ? 'Night mode on' : 'Night mode off'), ms: 700);
      case VideoTool.mirror:
        setState(() => _mirror = !_mirror);
      case VideoTool.flipVertical:
        setState(() => _vflip = !_vflip);
      case VideoTool.sleep:
        await _sleepDialog();
      case VideoTool.pip:
        await _enterPip();
      case VideoTool.shuffle:
        _toggleShuffle();
      case VideoTool.repeat:
        _cycleRepeat();
      case VideoTool.playlist:
        _showQueue();
    }
  }

  bool _toolOn(VideoTool t) => switch (t) {
        VideoTool.audioOnly => _audioMode,
        VideoTool.mute => _muted,
        VideoTool.abRepeat => _ab.a != null,
        VideoTool.night => _night,
        VideoTool.mirror => _mirror,
        VideoTool.flipVertical => _vflip,
        VideoTool.sleep => _sleepAt != null || _sleepAtEnd,
        VideoTool.shuffle => _shuffle,
        VideoTool.repeat => _repeat != VideoRepeat.off,
        VideoTool.soundPicture => !_s.fx.enhance.isNeutral || _s.fx.smartSound,
        VideoTool.speed => _speed != 1,
        _ => false,
      };

  String _toolLabel(VideoTool t) => switch (t) {
        VideoTool.speed => '${_speed}x',
        VideoTool.abRepeat => _ab.label(),
        _ => t.label,
      };

  Future<void> _speedSheet() async {
    _hideTimer?.cancel();
    final v = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, set) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Speed ${_speed.toStringAsFixed(2)}x', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                // fine speed (MX style): 0.25x .. 4x in 0.05 steps, applied while sliding
                Slider(
                  value: _speed.clamp(0.25, 4.0).toDouble(),
                  min: 0.25,
                  max: 4.0,
                  divisions: 75,
                  label: '${_speed.toStringAsFixed(2)}x',
                  onChanged: (v) {
                    final r = (v * 20).round() / 20;
                    _setSpeed(r);
                    set(() {});
                  },
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final s in const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 4.0])
                      ChoiceChip(label: Text('${s}x'), selected: s == _speed, onSelected: (_) => Navigator.pop(ctx, s)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (v != null) await _setSpeed(v);
    _scheduleHide();
  }

  Future<void> _screenshot() async {
    if (_audioMode) return;
    final at = _c?.value.position ?? _pos.value;
    _showHud(const _Hud(Icons.photo_camera_rounded, 'Saving...'), ms: 600);
    final where = await NativeBridge.instance.videoFrame(_item.path, at);
    _toast(where == null ? 'Could not save a screenshot of this video.' : 'Screenshot saved in Pictures/Fyleon');
  }

  Future<void> _customiseTools() async {
    _hideTimer?.cancel();
    final ids = await showVideoToolsSheet(context, _s.tools);
    if (ids != null) {
      await ref.read(videoSettingsProvider.notifier).update((s) => s.copyWith(tools: ids));
      if (mounted) setState(() => _s = ref.read(videoSettingsProvider));
    }
    _scheduleHide();
  }

  Widget _toolRow() {
    final tools = toolsFromIds(_s.tools);
    final accent = Theme.of(context).colorScheme.primaryContainer;
    return SizedBox(
      height: 58,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final t in tools)
            _toolButton(t.icon, _toolLabel(t), () => _runTool(t), on: _toolOn(t), accent: accent),
          _toolButton(Icons.tune_rounded, 'Customise', _customiseTools, accent: accent),
        ],
      ),
    );
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap, {bool on = false, required Color accent}) {
    final color = on ? accent : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 66,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 3),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_locked,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _toast('The screen is locked. Hold the lock button to unlock.');
      },
      child: Scaffold(backgroundColor: Colors.black, body: _body()),
    );
  }

  Widget _body() {
    if (_error != null) return _errorView();
    final c = _c;
    if (_loading || c == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
    final inPip = NativeBridge.instance.pipActive.value;
    return LayoutBuilder(
      builder: (context, cons) {
        _box = Size(cons.maxWidth, cons.maxHeight);
        // FullScreenStack: a plain Stack collapses to 0 x 0 here (see its comment) and the screen stayed black
        return FullScreenStack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTapDown: (d) => _tapAt = d.localPosition,
                onDoubleTap: _onDoubleTap,
                onLongPressStart: _onLongPressStart,
                onLongPressEnd: _onLongPressEnd,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                child: ColoredBox(color: Colors.black, child: _audioMode ? _audioArt() : _picture(c)),
              ),
            ),
            if (_night) Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: 0.4)))),
            if (!_audioMode) _subtitleLayer(),
            if (!inPip) ...[
              _hudLayer(),
              _resumeBanner(),
              _noticeLayer(),
              // only while the controls are hidden: with the controls the centre button itself becomes "Play again"
              // (before: both were shown on top of each other, see the owner's video of session 16)
              if (_ended && !_controls)
                Center(
                  child: IconButton.filled(
                    iconSize: 56,
                    icon: const Icon(Icons.replay_rounded),
                    tooltip: 'Play again',
                    onPressed: _togglePlay,
                  ),
                ),
              _controlsLayer(),
            ],
          ],
        );
      },
    );
  }

  Widget _picture(FyController c) {
    final vs = c.value.size;
    final (dw, dh) = displaySizeFor(_aspect,
        videoW: vs.width, videoH: vs.height, boxW: _box.width, boxH: _box.height, devicePixelRatio: MediaQuery.devicePixelRatioOf(context));
    Widget picture = c.buildView();
    final fxv = _s.fx.enhance;
    if (!c.isNative && !fxv.isNeutral) {
      picture = ColorFiltered(colorFilter: ColorFilter.matrix(enhanceColorMatrix(fxv)), child: picture);
    }
    Widget video = SizedBox(width: dw, height: dh, child: picture);
    if (_mirror || _vflip) {
      video = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(_mirror ? -1 : 1, _vflip ? -1 : 1, 1),
        child: video,
      );
    }
    // normal case: nothing around the picture (no clip, no transform) = the lightest and safest path
    if (_zoom <= 1.001 && _panX == 0 && _panY == 0) return Center(child: video);
    return ClipRect(
      child: Center(
        child: Transform.translate(
          offset: Offset(_panX, _panY),
          child: Transform.scale(scale: _zoom, child: video),
        ),
      ),
    );
  }

  Widget _audioArt() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(36),
              gradient: LinearGradient(colors: [scheme.primary, scheme.tertiary], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            child: const Icon(Icons.headphones_rounded, size: 76, color: Colors.white),
          ),
          const SizedBox(height: 18),
          const Text('Audio only', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Keeps playing in the background', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _subtitleLayer() {
    final engineC = _c;
    final embedded = engineC != null && engineC.isNative;
    if (!_subOn || (_cues.isEmpty && !embedded)) return const SizedBox.shrink();
    final color = Color(subtitleColors[_s.subColor.clamp(0, subtitleColors.length - 1)]);
    return Positioned(
      left: 24,
      right: 24,
      bottom: 0,
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: Listenable.merge([_pos, if (embedded) engineC.cueText]),
          builder: (context, _) {
            final String text;
            if (_cues.isNotEmpty) {
              final active = cuesAt(_cues, _pos.value, delay: Duration(milliseconds: _subDelayMs));
              text = active.map((c) => c.text).join('\n');
            } else {
              text = engineC?.cueText.value ?? '';
            }
            if (text.isEmpty) return const SizedBox.shrink();
            final size = _s.subSize.toDouble();
            final fill = TextStyle(fontSize: size, height: 1.25, fontWeight: FontWeight.w600, color: color);
            final stroke = TextStyle(
              fontSize: size,
              height: 1.25,
              fontWeight: FontWeight.w600,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3.2
                ..strokeJoin = StrokeJoin.round
                ..color = Colors.black,
            );
            return AnimatedPadding(
              duration: const Duration(milliseconds: 200),
              padding: EdgeInsets.only(bottom: _s.subBottom.toDouble() + (_controls ? 96 : 0)),
              child: Container(
                padding: _s.subBackground ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4) : EdgeInsets.zero,
                decoration: _s.subBackground ? BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(8)) : null,
                child: Stack(
                  children: [
                    if (_s.subOutline) Text(text, textAlign: TextAlign.center, style: stroke),
                    Text(text, textAlign: TextAlign.center, style: fill),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _hudLayer() {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<_Hud?>(
          valueListenable: _hud,
          builder: (context, h, _) {
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: h == null
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : Align(
                      key: ValueKey('${h.icon.codePoint}${h.alignment}'),
                      alignment: h.alignment,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72), borderRadius: BorderRadius.circular(18)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(h.icon, color: Colors.white, size: 30),
                              const SizedBox(height: 6),
                              Text(h.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                              if (h.value != null) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: 90,
                                  child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: h.value, minHeight: 5)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _resumeBanner() {
    final at = _resumedAt;
    if (at == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 120,
      child: Center(
        child: Material(
          color: Colors.black.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, top: 2, bottom: 2, right: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Resumed at ${formatClock(at)}', style: const TextStyle(color: Colors.white)),
                TextButton(
                  onPressed: () {
                    _seekTo(Duration.zero);
                    setState(() => _resumedAt = null);
                  },
                  child: const Text('Start over'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorView() {
    return SafeArea(
      child: Column(
        children: [
          Align(alignment: Alignment.centerLeft, child: IconButton(color: Colors.white, icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop())),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.white70, size: 56),
                    const SizedBox(height: 14),
                    Text(_item.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.35)),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => NativeBridge.instance.openWith(_item.path),
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: const Text('Open with another app'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _showInfo,
                          icon: const Icon(Icons.info_outline_rounded),
                          label: const Text('Details'),
                        ),
                        if (_nextIndex != null)
                          OutlinedButton.icon(
                            onPressed: () => _playIndex(_nextIndex!),
                            icon: const Icon(Icons.skip_next_rounded),
                            label: const Text('Next video'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ controls overlay

  Widget _controlsLayer() {
    if (_locked) {
      return Positioned.fill(
        child: IgnorePointer(
          ignoring: !_controls,
          child: AnimatedOpacity(
            opacity: _controls ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: SafeArea(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: GestureDetector(
                    onLongPress: () {
                      setState(() => _locked = false);
                      _toast('Unlocked');
                      _scheduleHide();
                    },
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(18)),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_rounded, color: Colors.white, size: 28),
                          SizedBox(height: 4),
                          Text('Hold to\nunlock', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final c = _c!;
    final sleepText = _sleepAtEnd ? 'sleep: after this video' : (_sleepAt != null ? 'sleep timer on' : null);
    final queueText = [_statusText(), if (_queue.length > 1) '${_qIndex + 1} / ${_queue.length}', if (sleepText != null) sleepText].join('  -  ');
    return Positioned.fill(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: !_controls
            ? const SizedBox.shrink(key: ValueKey('hidden'))
            : RepaintBoundary(
          key: const ValueKey('shown'),
          child: Column(
            children: [
              // ---- top bar
              Container(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC000000), Colors.transparent])),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(color: Colors.white, icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop()),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                            if (queueText.isNotEmpty) Text(queueText, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                          ],
                        ),
                      ),
                      if (isAndroid) _decoderChip(c),
                      IconButton(
                        tooltip: 'Subtitles',
                        color: _cues.isNotEmpty && _subOn ? Theme.of(context).colorScheme.primaryContainer : Colors.white,
                        icon: const Icon(Icons.closed_caption_rounded),
                        onPressed: _openSubtitleSheet,
                      ),
                      ViewerActions(item: _item, color: Colors.white, hide: const {ViewerAction.neighbors}),
                    ],
                  ),
                ),
              ),
              if (_s.quickBar) _toolRow(),
              const Spacer(),
              // ---- centre buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 36,
                    color: Colors.white,
                    tooltip: 'Previous video',
                    icon: const Icon(Icons.skip_previous_rounded),
                    onPressed: _prevIndex == null ? null : () => _playIndex(_prevIndex!),
                  ),
                  const SizedBox(width: 10),
                  IconButton(iconSize: 40, color: Colors.white, tooltip: 'Back ${_s.skipSeconds} s', icon: _SkipIcon(back: true, seconds: _s.skipSeconds), onPressed: () => _seekBy(-_s.skipSeconds)),
                  const SizedBox(width: 10),
                  IconButton.filled(
                    iconSize: 46,
                    tooltip: _ended ? 'Play again' : (_isPlaying ? 'Pause' : 'Play'),
                    icon: Icon(_ended ? Icons.replay_rounded : (_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded)),
                    onPressed: _togglePlay,
                  ),
                  const SizedBox(width: 10),
                  IconButton(iconSize: 40, color: Colors.white, tooltip: 'Forward ${_s.skipSeconds} s', icon: _SkipIcon(back: false, seconds: _s.skipSeconds), onPressed: () => _seekBy(_s.skipSeconds)),
                  const SizedBox(width: 10),
                  IconButton(
                    iconSize: 36,
                    color: Colors.white,
                    tooltip: 'Next video',
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: _nextIndex == null ? null : () => _playIndex(_nextIndex!),
                  ),
                ],
              ),
              const Spacer(),
              // ---- bottom bar
              Container(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xCC000000)])),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _seekBar(c),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            _btn(Icons.lock_open_rounded, 'Lock screen', () {
                              setState(() {
                                _locked = true;
                                _controls = true;
                              });
                              _scheduleHide();
                              _toast('Locked. Hold the lock button to unlock.');
                            }),
                            _chip(Icons.aspect_ratio_rounded, _aspect.label, () {
                              setState(() {
                                _aspect = AspectMode.values[(_aspect.index + 1) % AspectMode.values.length];
                                _zoom = 1;
                                _panX = 0;
                                _panY = 0;
                              });
                              _showHud(_Hud(Icons.aspect_ratio_rounded, _aspect.label), ms: 700);
                              _scheduleHide();
                            }),
                            PopupMenuButton<double>(
                              tooltip: 'Speed',
                              initialValue: _speed,
                              onOpened: () => _hideTimer?.cancel(),
                              onSelected: (v) {
                                _setSpeed(v);
                                _scheduleHide();
                              },
                              itemBuilder: (context) => [for (final s in const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
                              child: _chipBody(Icons.speed_rounded, '${_speed}x'),
                            ),
                            _btn(Icons.screen_rotation_rounded, 'Rotate', _rotate),
                            _btn(_repeat == VideoRepeat.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, 'Repeat', _cycleRepeat, on: _repeat != VideoRepeat.off),
                            _btn(Icons.shuffle_rounded, 'Shuffle', _toggleShuffle, on: _shuffle),
                            _btn(Icons.graphic_eq_rounded, 'Sound & picture', _openQuality, on: !_s.fx.enhance.isNeutral || _s.fx.smartSound),
                            _btn(_audioMode ? Icons.videocam_rounded : Icons.headphones_rounded, _audioMode ? 'Show video' : 'Audio only (plays in the background)', () => _audioMode ? _toVideo() : _toAudio(auto: false), on: _audioMode),
                            PopupMenuButton<String>(
                              tooltip: 'More',
                              iconColor: Colors.white,
                              onOpened: () => _hideTimer?.cancel(),
                              onSelected: (v) {
                                switch (v) {
                                  case 'info':
                                    _showInfo();
                                  case 'queue':
                                    _showQueue();
                                  case 'settings':
                                    _openSettings();
                                  case 'pip':
                                    _enterPip();
                                  case 'sleep':
                                    _sleepDialog();
                                  case 'frame_next':
                                    _stepFrame(1);
                                  case 'frame_prev':
                                    _stepFrame(-1);
                                  case 'tools':
                                    _customiseTools();
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 'info', child: Text('Video details')),
                                PopupMenuItem(value: 'queue', child: Text('Playlist (this folder)')),
                                PopupMenuItem(value: 'pip', child: Text('Picture in picture')),
                                PopupMenuItem(value: 'sleep', child: Text('Sleep timer')),
                                PopupMenuItem(value: 'frame_prev', child: Text('Previous frame')),
                                PopupMenuItem(value: 'frame_next', child: Text('Next frame')),
                                PopupMenuItem(value: 'tools', child: Text('Customise tools')),
                                PopupMenuItem(value: 'settings', child: Text('Player settings')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seekBar(FyController c) {
    return ListenableBuilder(
      listenable: Listenable.merge([_pos, _scrub]),
      builder: (context, _) {
        final dur = c.value.duration;
        final maxMs = math.max(1, dur.inMilliseconds);
        final shownMs = (_scrub.value ?? _pos.value.inMilliseconds).clamp(0, maxMs);
        final left = Duration(milliseconds: shownMs);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(formatClock(left), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              Expanded(
                child: Slider(
                  min: 0,
                  max: maxMs.toDouble(),
                  value: shownMs.toDouble(),
                  onChangeStart: (v) => _hideTimer?.cancel(),
                  onChanged: (v) => _scrub.value = v.round(),
                  onChangeEnd: (v) async {
                    await _seekTo(Duration(milliseconds: v.round()));
                    _scrub.value = null;
                    _scheduleHide();
                  },
                ),
              ),
              GestureDetector(
                onTap: () => setState(() => _showRemaining = !_showRemaining),
                child: Text(_showRemaining ? formatClock(left - dur) : formatClock(dur), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _btn(IconData icon, String tip, VoidCallback onTap, {bool on = false}) {
    return IconButton(
      tooltip: tip,
      color: on ? Theme.of(context).colorScheme.primaryContainer : Colors.white,
      icon: Icon(icon),
      onPressed: onTap,
    );
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) {
    return InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: _chipBody(icon, label));
  }

  Widget _chipBody(IconData icon, String label) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _SkipIcon extends StatelessWidget {
  const _SkipIcon({required this.back, required this.seconds});

  final bool back;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Icon(back ? Icons.replay_rounded : Icons.refresh_rounded, size: 40),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text('$seconds', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }
}

/// Plain-language reason why a video did not start (also used by tests).
String explainPlaybackError(VideoInfo? info) {
  if (info == null || (info.tracks.isEmpty && info.durationMs == 0)) {
    return 'This file could not be read. It may be damaged, cut short or not a video at all.';
  }
  final v = info.video.isEmpty ? null : info.video.first;
  final a = info.audio.isEmpty ? null : info.audio.first;
  final parts = <String>[
    if (v != null) 'video ${codecLabel(v.mime)}',
    if (a != null) 'audio ${codecLabel(a.mime)}',
  ];
  final what = parts.isEmpty ? 'its streams' : parts.join(', ');
  return 'This phone could not play this video ($what). '
      'The phone\'s decoder may not support this format, or the file is damaged. '
      'You can open it with another player.';
}
