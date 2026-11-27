import 'dart:math' as math;

import 'package:path/path.dart' as p;

// Pure data + logic of the video player (no Flutter widgets): easy to unit test.

enum ResumeMode { ask, auto, never }

/// Quick tool row (video v3): default row, every known tool id (see video_tools.dart for icons and names).
const defaultVideoTools = <String>['fx', 'speed', 'shot', 'bg', 'rotate', 'mute', 'ab', 'night', 'mirror', 'sleep'];
const allVideoToolIds = <String>['fx', 'speed', 'shot', 'bg', 'rotate', 'mute', 'ab', 'night', 'mirror', 'vflip', 'sleep', 'pip', 'shuffle', 'repeat', 'queue'];

/// After a video ended, does the "Play again" button stay? Only while the position is still at the very end.
/// Seeking / dragging back (more than half a second) leaves the ended state (session 16 bug fix).
bool replayStillShown(Duration target, Duration duration) =>
    duration > Duration.zero && target >= duration - const Duration(milliseconds: 500);

/// Double tap to skip, YouTube / MX style: taps in the same direction within [window] add up (10 s, 20 s, 30 s...).
/// Returns the new running total in seconds (negative = back). Pure, tested.
int accumulateSkip({required int previousTotal, required DateTime? previousAt, required DateTime now, required int step, Duration window = const Duration(milliseconds: 1200)}) {
  final sameDirection = previousTotal == 0 || (previousTotal > 0) == (step > 0);
  final recent = previousAt != null && now.difference(previousAt) <= window;
  return (recent && sameDirection) ? previousTotal + step : step;
}

/// Unknown ids dropped, duplicates removed, order kept.
List<String> cleanToolIds(List<String> ids) {
  final out = <String>[];
  for (final id in ids) {
    if (allVideoToolIds.contains(id) && !out.contains(id)) out.add(id);
  }
  return out;
}

/// system = do not touch the phone's rotation at all (default); auto = follow the video's shape.
enum OrientationMode { system, auto, sensor, landscape, portrait }

enum AspectMode { fit, fill, stretch, original, r16x9, r4x3 }

extension AspectModeX on AspectMode {
  String get label {
    switch (this) {
      case AspectMode.fit:
        return 'Fit';
      case AspectMode.fill:
        return 'Fill';
      case AspectMode.stretch:
        return 'Stretch';
      case AspectMode.original:
        return 'Original';
      case AspectMode.r16x9:
        return '16:9';
      case AspectMode.r4x3:
        return '4:3';
    }
  }
}

enum VideoRepeat { off, one, all }

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Subtitle colours (ARGB).
const subtitleColors = <int>[0xFFFFFFFF, 0xFFFFEB3B, 0xFF80DEEA, 0xFFA5D6A7];

class VideoSettings {
  const VideoSettings({
    this.skipSeconds = 10,
    this.resumeMode = ResumeMode.auto,
    this.doubleTapSkip = true,
    this.gestures = true,
    this.seekGesture = true,
    this.brightnessGesture = true,
    this.volumeGesture = true,
    this.pinchZoom = true,
    this.longPressSpeed = true,
    this.longPressRate = 2.0,
    this.leftHanded = false,
    this.sensitivity = 1.0,
    this.defaultAspect = AspectMode.fit,
    this.orientation = OrientationMode.system,
    this.autoNext = true,
    this.keepScreenOn = true,
    this.controlsHideSeconds = 4,
    this.subSize = 20,
    this.subColor = 0,
    this.subOutline = true,
    this.subBackground = false,
    this.subBottom = 40,
    this.subAuto = true,
    this.thumbnails = true,
    this.immersive = false,
    this.qualityEngine = true,
    this.fx = const VideoFx(),
    this.autoPip = true,
    this.quickBar = true,
    this.tools = defaultVideoTools,
    this.decoder = 'hw',
  });

  final int skipSeconds;
  final ResumeMode resumeMode;
  final bool doubleTapSkip;
  final bool gestures;
  final bool seekGesture;
  final bool brightnessGesture;
  final bool volumeGesture;
  final bool pinchZoom;
  final bool longPressSpeed;
  final double longPressRate;
  final bool leftHanded;
  final double sensitivity;
  final AspectMode defaultAspect;
  final OrientationMode orientation;
  final bool autoNext;
  final bool keepScreenOn;
  final int controlsHideSeconds;
  final int subSize;
  final int subColor;
  final bool subOutline;
  final bool subBackground;
  final int subBottom;
  final bool subAuto;

  /// Video pictures in the library (the phone makes them one at a time; turn off if an old phone struggles).
  final bool thumbnails;

  /// Hide the Android status + navigation bars while playing. OFF by default: changing the window can blank the picture on some phones.
  final bool immersive;

  /// Use the quality engine (Media3: audio / subtitle tracks, sound effects, PiP). It falls back to the standard player by itself.
  final bool qualityEngine;

  /// Picture enhancement and sound effects.
  final VideoFx fx;

  /// Home pressed while a video plays -> keep playing in a small window in the video's own shape (MX Player style).
  final bool autoPip;

  /// Show the quick tool row under the top bar.
  final bool quickBar;

  /// Tool ids of the quick row, in order (see video_tools.dart).
  final List<String> tools;

  /// Quality engine decoders: 'hw' = hardware first (best battery), 'sw' = software first (MX "SW": for videos that
  /// show green / broken pictures or no picture with the hardware decoder).
  final String decoder;

  VideoSettings copyWith({
    int? skipSeconds,
    ResumeMode? resumeMode,
    bool? doubleTapSkip,
    bool? gestures,
    bool? seekGesture,
    bool? brightnessGesture,
    bool? volumeGesture,
    bool? pinchZoom,
    bool? longPressSpeed,
    double? longPressRate,
    bool? leftHanded,
    double? sensitivity,
    AspectMode? defaultAspect,
    OrientationMode? orientation,
    bool? autoNext,
    bool? keepScreenOn,
    int? controlsHideSeconds,
    int? subSize,
    int? subColor,
    bool? subOutline,
    bool? subBackground,
    int? subBottom,
    bool? subAuto,
    bool? thumbnails,
    bool? immersive,
    bool? qualityEngine,
    VideoFx? fx,
    bool? autoPip,
    bool? quickBar,
    List<String>? tools,
    String? decoder,
  }) =>
      VideoSettings(
        skipSeconds: skipSeconds ?? this.skipSeconds,
        resumeMode: resumeMode ?? this.resumeMode,
        doubleTapSkip: doubleTapSkip ?? this.doubleTapSkip,
        gestures: gestures ?? this.gestures,
        seekGesture: seekGesture ?? this.seekGesture,
        brightnessGesture: brightnessGesture ?? this.brightnessGesture,
        volumeGesture: volumeGesture ?? this.volumeGesture,
        pinchZoom: pinchZoom ?? this.pinchZoom,
        longPressSpeed: longPressSpeed ?? this.longPressSpeed,
        longPressRate: longPressRate ?? this.longPressRate,
        leftHanded: leftHanded ?? this.leftHanded,
        sensitivity: sensitivity ?? this.sensitivity,
        defaultAspect: defaultAspect ?? this.defaultAspect,
        orientation: orientation ?? this.orientation,
        autoNext: autoNext ?? this.autoNext,
        keepScreenOn: keepScreenOn ?? this.keepScreenOn,
        controlsHideSeconds: controlsHideSeconds ?? this.controlsHideSeconds,
        subSize: subSize ?? this.subSize,
        subColor: subColor ?? this.subColor,
        subOutline: subOutline ?? this.subOutline,
        subBackground: subBackground ?? this.subBackground,
        subBottom: subBottom ?? this.subBottom,
        subAuto: subAuto ?? this.subAuto,
        thumbnails: thumbnails ?? this.thumbnails,
        immersive: immersive ?? this.immersive,
        qualityEngine: qualityEngine ?? this.qualityEngine,
        fx: fx ?? this.fx,
        autoPip: autoPip ?? this.autoPip,
        quickBar: quickBar ?? this.quickBar,
        tools: tools ?? this.tools,
        decoder: decoder ?? this.decoder,
      );

  Map<String, Object?> toJson() => {
        'skip': skipSeconds,
        'resume': resumeMode.name,
        'dtSkip': doubleTapSkip,
        'gest': gestures,
        'gSeek': seekGesture,
        'gBright': brightnessGesture,
        'gVol': volumeGesture,
        'pinch': pinchZoom,
        'lpSpeed': longPressSpeed,
        'lpRate': longPressRate,
        'left': leftHanded,
        'sens': sensitivity,
        'aspect': defaultAspect.name,
        'orient': orientation.name,
        'next': autoNext,
        'awake': keepScreenOn,
        'hide': controlsHideSeconds,
        'sSize': subSize,
        'sColor': subColor,
        'sOutline': subOutline,
        'sBg': subBackground,
        'sBottom': subBottom,
        'sAuto': subAuto,
        'thumbs': thumbnails,
        'imm': immersive,
        'qeng': qualityEngine,
        'fx': fx.toJson(),
        'pip': autoPip,
        'qbar': quickBar,
        'tools': tools,
        'dec': decoder,
      };

  static VideoSettings fromJson(Object? raw) {
    if (raw is! Map) return const VideoSettings();
    const d = VideoSettings();
    int i(String k, int def, int lo, int hi) {
      final v = raw[k];
      return v is num ? v.toInt().clamp(lo, hi) : def;
    }

    double dbl(String k, double def, double lo, double hi) {
      final v = raw[k];
      return v is num ? v.toDouble().clamp(lo, hi) : def;
    }

    bool b(String k, bool def) => raw[k] is bool ? raw[k] as bool : def;
    return VideoSettings(
      skipSeconds: i('skip', d.skipSeconds, 3, 120),
      resumeMode: _enumByName(ResumeMode.values, raw['resume'], d.resumeMode),
      doubleTapSkip: b('dtSkip', d.doubleTapSkip),
      gestures: b('gest', d.gestures),
      seekGesture: b('gSeek', d.seekGesture),
      brightnessGesture: b('gBright', d.brightnessGesture),
      volumeGesture: b('gVol', d.volumeGesture),
      pinchZoom: b('pinch', d.pinchZoom),
      longPressSpeed: b('lpSpeed', d.longPressSpeed),
      longPressRate: dbl('lpRate', d.longPressRate, 1.25, 4.0),
      leftHanded: b('left', d.leftHanded),
      sensitivity: dbl('sens', d.sensitivity, 0.4, 2.5),
      defaultAspect: _enumByName(AspectMode.values, raw['aspect'], d.defaultAspect),
      orientation: _enumByName(OrientationMode.values, raw['orient'], d.orientation),
      autoNext: b('next', d.autoNext),
      keepScreenOn: b('awake', d.keepScreenOn),
      controlsHideSeconds: i('hide', d.controlsHideSeconds, 2, 15),
      subSize: i('sSize', d.subSize, 12, 48),
      subColor: i('sColor', d.subColor, 0, subtitleColors.length - 1),
      subOutline: b('sOutline', d.subOutline),
      subBackground: b('sBg', d.subBackground),
      subBottom: i('sBottom', d.subBottom, 0, 200),
      subAuto: b('sAuto', d.subAuto),
      thumbnails: b('thumbs', d.thumbnails),
      immersive: b('imm', d.immersive),
      qualityEngine: b('qeng', d.qualityEngine),
      fx: VideoFx.fromJson(raw['fx']),
      autoPip: b('pip', d.autoPip),
      quickBar: b('qbar', d.quickBar),
      tools: raw['tools'] is List ? cleanToolIds((raw['tools'] as List).whereType<String>().toList()) : d.tools,
      decoder: raw['dec'] == 'sw' ? 'sw' : 'hw',
    );
  }
}

/// What we remember about one video (resume point, subtitle choice).
class VideoRecord {
  const VideoRecord({this.positionMs = 0, this.durationMs = 0, required this.lastPlayed, this.subtitle, this.subDelayMs = 0});

  final int positionMs;
  final int durationMs;
  final DateTime lastPlayed;
  final String? subtitle;
  final int subDelayMs;

  double get progress => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  Map<String, Object?> toJson() => {
        'p': positionMs,
        'd': durationMs,
        'l': lastPlayed.millisecondsSinceEpoch,
        if (subtitle != null) 's': subtitle,
        if (subDelayMs != 0) 'sd': subDelayMs,
      };

  static VideoRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final l = raw['l'];
    if (l is! num) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return VideoRecord(
      positionMs: n(raw['p']),
      durationMs: n(raw['d']),
      lastPlayed: DateTime.fromMillisecondsSinceEpoch(l.toInt()),
      subtitle: raw['s'] as String?,
      subDelayMs: n(raw['sd']),
    );
  }
}

/// Keeps the [max] most recently played records.
Map<String, VideoRecord> trimHistory(Map<String, VideoRecord> all, {int max = 300}) {
  if (all.length <= max) return all;
  final entries = all.entries.toList()..sort((a, b) => b.value.lastPlayed.compareTo(a.value.lastPlayed));
  return {for (final e in entries.take(max)) e.key: e.value};
}

/// Where to continue: null = start from the beginning (too early, or already (almost) finished).
Duration? resumePoint(Duration position, Duration duration) {
  if (duration <= Duration.zero) return null;
  if (position < const Duration(seconds: 10)) return null;
  if (position > duration - const Duration(seconds: 10)) return null;
  return position;
}

// ------------------------------------------------------------------ gestures + display math

/// Horizontal swipe -> seek distance. A swipe over the whole width covers 30 to 180 seconds
/// (a quarter of the video, at most 3 minutes), scaled by [sensitivity].
int seekDeltaMs(double dx, double width, int durationMs, double sensitivity) {
  if (width <= 0 || durationMs <= 0) return 0;
  final span = (durationMs * 0.25).clamp(30000.0, 180000.0);
  return (dx / width * span * sensitivity).round();
}

/// Vertical swipe -> new brightness/volume (0..1). Swipe up = more.
double adjustFraction(double start, double dy, double height, double sensitivity) {
  if (height <= 0) return start;
  return (start - dy / height * 1.1 * sensitivity).clamp(0.0, 1.0);
}

/// Size of the video picture for an aspect mode, before zoom.
(double, double) displaySizeFor(
  AspectMode mode, {
  required double videoW,
  required double videoH,
  required double boxW,
  required double boxH,
  double devicePixelRatio = 1,
}) {
  if (videoW <= 0 || videoH <= 0 || boxW <= 0 || boxH <= 0) return (boxW, boxH);
  (double, double) fitRatio(double r) => boxW / boxH > r ? (boxH * r, boxH) : (boxW, boxW / r);
  switch (mode) {
    case AspectMode.fit:
      final s = math.min(boxW / videoW, boxH / videoH);
      return (videoW * s, videoH * s);
    case AspectMode.fill:
      final s = math.max(boxW / videoW, boxH / videoH);
      return (videoW * s, videoH * s);
    case AspectMode.stretch:
      return (boxW, boxH);
    case AspectMode.original:
      return (videoW / devicePixelRatio, videoH / devicePixelRatio);
    case AspectMode.r16x9:
      return fitRatio(16 / 9);
    case AspectMode.r4x3:
      return fitRatio(4 / 3);
  }
}

/// Keeps a zoomed picture covering the screen: pan can never show an empty edge.
(double, double) clampPan(
  double dx,
  double dy, {
  required double contentW,
  required double contentH,
  required double boxW,
  required double boxH,
  required double scale,
}) {
  final maxX = math.max(0.0, (contentW * scale - boxW) / 2);
  final maxY = math.max(0.0, (contentH * scale - boxH) / 2);
  return (dx.clamp(-maxX, maxX), dy.clamp(-maxY, maxY));
}

// ------------------------------------------------------------------ queue

/// Play order of a folder queue. Not shuffled = 0..n-1.
List<int> buildOrder(int length, {required bool shuffle, required int first, int seed = 0}) {
  final order = List<int>.generate(length, (i) => i);
  if (!shuffle || length < 2) return order;
  final rest = order.where((i) => i != first).toList()..shuffle(math.Random(seed));
  return [first, ...rest];
}

/// Next index in [order] after [current]; wraps when [wrap]; null at the end.
int? nextInOrder(List<int> order, int current, {required bool wrap}) {
  final pos = order.indexOf(current);
  if (pos < 0 || order.isEmpty) return null;
  if (pos + 1 < order.length) return order[pos + 1];
  return wrap ? order.first : null;
}

int? previousInOrder(List<int> order, int current, {required bool wrap}) {
  final pos = order.indexOf(current);
  if (pos < 0 || order.isEmpty) return null;
  if (pos > 0) return order[pos - 1];
  return wrap ? order.last : null;
}

// ------------------------------------------------------------------ sidecar subtitles

const _subExts = {'srt', 'vtt', 'ass', 'ssa'};

/// Subtitle files next to a video: `movie.srt`, `movie.en.srt`, `movie.gu.vtt` ... (exact name first).
List<String> findSidecarNames(String videoFileName, Iterable<String> siblingNames) {
  final base = p.basenameWithoutExtension(videoFileName).toLowerCase();
  final exact = <String>[];
  final tagged = <String>[];
  for (final n in siblingNames) {
    final lower = n.toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot <= 0) continue;
    if (!_subExts.contains(lower.substring(dot + 1))) continue;
    final stem = lower.substring(0, dot);
    if (stem == base) {
      exact.add(n);
    } else if (stem.startsWith('$base.')) {
      tagged.add(n);
    }
  }
  exact.sort();
  tagged.sort();
  return [...exact, ...tagged];
}

const _languageNames = {
  'en': 'English',
  'gu': 'Gujarati',
  'hi': 'Hindi',
  'mr': 'Marathi',
  'ta': 'Tamil',
  'te': 'Telugu',
  'bn': 'Bengali',
  'ur': 'Urdu',
  'es': 'Spanish',
  'fr': 'French',
  'de': 'German',
  'it': 'Italian',
  'pt': 'Portuguese',
  'ru': 'Russian',
  'ar': 'Arabic',
  'ja': 'Japanese',
  'ko': 'Korean',
  'zh': 'Chinese',
};

/// "Gujarati" for `movie.gu.srt`, "Default" for `movie.srt`.
String sidecarLabel(String subtitleFileName, String videoFileName) {
  final base = p.basenameWithoutExtension(videoFileName).toLowerCase();
  final lower = subtitleFileName.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final stem = dot > 0 ? lower.substring(0, dot) : lower;
  if (stem == base) return 'Default';
  final tag = stem.startsWith('$base.') ? stem.substring(base.length + 1) : stem;
  final first = tag.split('.').first;
  final name = _languageNames[first];
  final extra = tag.contains('.') ? ' (${tag.substring(first.length + 1)})' : '';
  return name != null ? '$name$extra' : tag.toUpperCase();
}

// ------------------------------------------------------------------ labels

/// "video/hevc" -> "HEVC (H.265)". Unknown types are shown as they are.
String codecLabel(String mime) {
  switch (mime.toLowerCase()) {
    case 'video/avc':
      return 'H.264 (AVC)';
    case 'video/hevc':
      return 'H.265 (HEVC)';
    case 'video/x-vnd.on2.vp9':
      return 'VP9';
    case 'video/x-vnd.on2.vp8':
      return 'VP8';
    case 'video/av01':
      return 'AV1';
    case 'video/mp4v-es':
      return 'MPEG-4';
    case 'video/mpeg2':
      return 'MPEG-2';
    case 'video/3gpp':
      return 'H.263';
    case 'video/dolby-vision':
      return 'Dolby Vision';
    case 'audio/mp4a-latm':
      return 'AAC';
    case 'audio/mpeg':
      return 'MP3';
    case 'audio/opus':
      return 'Opus';
    case 'audio/vorbis':
      return 'Vorbis';
    case 'audio/flac':
      return 'FLAC';
    case 'audio/ac3':
      return 'Dolby Digital (AC-3)';
    case 'audio/eac3':
      return 'Dolby Digital Plus (E-AC-3)';
    case 'audio/raw':
      return 'PCM';
    case 'audio/3gpp':
      return 'AMR-NB';
    case 'audio/amr-wb':
      return 'AMR-WB';
    case 'audio/vnd.dts':
    case 'audio/vnd.dts.hd':
      return 'DTS';
  }
  final i = mime.indexOf('/');
  return i >= 0 ? mime.substring(i + 1) : mime;
}

/// 83 -> "1:23", 3725 -> "1:02:05"
String formatClock(Duration d) {
  final neg = d.isNegative;
  final x = neg ? -d : d;
  final h = x.inHours;
  final m = x.inMinutes.remainder(60);
  final s = x.inSeconds.remainder(60);
  final body = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '${x.inMinutes}:${s.toString().padLeft(2, '0')}';
  return neg ? '-$body' : body;
}

/// Language tag from a file's metadata, only when it looks like one ("gu", "eng", "pt-BR"). Garbage like "```" and "und" -> null.
String? cleanLang(String? l) {
  if (l == null) return null;
  final x = l.trim();
  if (x.toLowerCase() == 'und') return null;
  return RegExp(r'^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})?$').hasMatch(x) ? x : null;
}

// ------------------------------------------------------------------ languages

const _lang3 = {
  'eng': 'English',
  'guj': 'Gujarati',
  'hin': 'Hindi',
  'mar': 'Marathi',
  'tam': 'Tamil',
  'tel': 'Telugu',
  'ben': 'Bengali',
  'urd': 'Urdu',
  'spa': 'Spanish',
  'fra': 'French',
  'fre': 'French',
  'deu': 'German',
  'ger': 'German',
  'ita': 'Italian',
  'por': 'Portuguese',
  'rus': 'Russian',
  'ara': 'Arabic',
  'jpn': 'Japanese',
  'kor': 'Korean',
  'zho': 'Chinese',
  'chi': 'Chinese',
};

/// "gu" / "guj" -> "Gujarati"; unknown tags are shown as they are; null when there is nothing sensible.
String? languageName(String? tag) {
  final c = cleanLang(tag);
  if (c == null) return null;
  final base = c.split('-').first.toLowerCase();
  return _languageNames[base] ?? _lang3[base] ?? c;
}

// ------------------------------------------------------------------ picture + sound enhancement

enum EnhancePreset { original, auto, vivid, cinema, bright, custom }

extension EnhancePresetX on EnhancePreset {
  String get label {
    switch (this) {
      case EnhancePreset.original:
        return 'Original';
      case EnhancePreset.auto:
        return 'Auto enhance';
      case EnhancePreset.vivid:
        return 'Vivid';
      case EnhancePreset.cinema:
        return 'Cinema';
      case EnhancePreset.bright:
        return 'Bright';
      case EnhancePreset.custom:
        return 'Custom';
    }
  }
}

/// contrast / brightness / saturation, each from -1 to 1 (0 = untouched)
class EnhanceValues {
  const EnhanceValues(this.contrast, this.brightness, this.saturation);

  final double contrast;
  final double brightness;
  final double saturation;

  bool get isNeutral => contrast == 0 && brightness == 0 && saturation == 0;
}

const _presetValues = <EnhancePreset, EnhanceValues>{
  EnhancePreset.original: EnhanceValues(0, 0, 0),
  EnhancePreset.auto: EnhanceValues(0.12, 0.03, 0.18),
  EnhancePreset.vivid: EnhanceValues(0.15, 0, 0.35),
  EnhancePreset.cinema: EnhanceValues(0.20, -0.04, -0.05),
  EnhancePreset.bright: EnhanceValues(0.05, 0.12, 0.10),
};

/// What the owner chose for picture and sound in the player ("Sound & picture" sheet). Saved with the video settings.
class VideoFx {
  const VideoFx({
    this.preset = EnhancePreset.original,
    this.contrast = 0,
    this.brightness = 0,
    this.saturation = 0,
    this.smartSound = false,
    this.boostDb = 0,
    this.eqOn = false,
    this.eqPreset = -1,
    this.eqLevels = const [],
    this.bass = 0,
    this.surround = 0,
    this.skipSilence = false,
    this.maxHeight = 0,
  });

  final EnhancePreset preset;
  final double contrast; // used when preset == custom
  final double brightness;
  final double saturation;
  final bool smartSound;
  final int boostDb; // extra volume 0..12 dB
  final bool eqOn;
  final int eqPreset; // -1 = own band levels
  final List<int> eqLevels; // millibel per band
  final int bass; // 0..1000
  final int surround; // 0..1000
  final bool skipSilence;
  final int maxHeight; // 0 = no limit (only matters for files with several picture sizes)

  EnhanceValues get enhance => preset == EnhancePreset.custom ? EnhanceValues(contrast, brightness, saturation) : _presetValues[preset]!;

  VideoFx copyWith({
    EnhancePreset? preset,
    double? contrast,
    double? brightness,
    double? saturation,
    bool? smartSound,
    int? boostDb,
    bool? eqOn,
    int? eqPreset,
    List<int>? eqLevels,
    int? bass,
    int? surround,
    bool? skipSilence,
    int? maxHeight,
  }) =>
      VideoFx(
        preset: preset ?? this.preset,
        contrast: contrast ?? this.contrast,
        brightness: brightness ?? this.brightness,
        saturation: saturation ?? this.saturation,
        smartSound: smartSound ?? this.smartSound,
        boostDb: boostDb ?? this.boostDb,
        eqOn: eqOn ?? this.eqOn,
        eqPreset: eqPreset ?? this.eqPreset,
        eqLevels: eqLevels ?? this.eqLevels,
        bass: bass ?? this.bass,
        surround: surround ?? this.surround,
        skipSilence: skipSilence ?? this.skipSilence,
        maxHeight: maxHeight ?? this.maxHeight,
      );

  Map<String, Object?> toJson() => {
        'p': preset.name,
        'c': contrast,
        'b': brightness,
        's': saturation,
        'smart': smartSound,
        'boost': boostDb,
        'eq': eqOn,
        'eqp': eqPreset,
        'eql': eqLevels,
        'bass': bass,
        'surr': surround,
        'skip': skipSilence,
        'maxh': maxHeight,
      };

  static VideoFx fromJson(Object? raw) {
    if (raw is! Map) return const VideoFx();
    double d(String k, double lo, double hi) {
      final v = raw[k];
      return v is num ? v.toDouble().clamp(lo, hi) : 0.0;
    }

    int i(String k, int lo, int hi, [int def = 0]) {
      final v = raw[k];
      return v is num ? v.toInt().clamp(lo, hi) : def;
    }

    bool b(String k) => raw[k] == true;
    final levels = raw['eql'];
    return VideoFx(
      preset: _enumByName(EnhancePreset.values, raw['p'], EnhancePreset.original),
      contrast: d('c', -1, 1),
      brightness: d('b', -1, 1),
      saturation: d('s', -1, 1),
      smartSound: b('smart'),
      boostDb: i('boost', 0, 12),
      eqOn: b('eq'),
      eqPreset: i('eqp', -1, 50, -1),
      eqLevels: levels is List ? [for (final x in levels) if (x is num) x.toInt()] : const [],
      bass: i('bass', 0, 1000),
      surround: i('surr', 0, 1000),
      skipSilence: b('skip'),
      maxHeight: i('maxh', 0, 8640),
    );
  }
}

/// One band of the phone's equalizer.
class FxBand {
  const FxBand({required this.freq, required this.min, required this.max, required this.level});

  final int freq; // Hz
  final int min; // millibel
  final int max;
  final int level;

  String get label => freq >= 1000 ? '${(freq / 1000).toStringAsFixed(freq % 1000 == 0 ? 0 : 1)} kHz' : '$freq Hz';
}

int _smartGainMb(FxBand b) {
  final f = b.freq;
  final db = f < 120 ? 3.0 : (f < 500 ? 1.5 : (f < 2000 ? 1.0 : (f < 6000 ? 2.5 : 2.0)));
  final mb = (db * 100).round();
  return math.max(b.min, math.min(b.max, mb));
}

/// The sound settings in the form the native side wants (also used by the tests).
/// "Smart sound" = a little more bass, clearer voices and treble, a little wider stereo and +4 dB of loudness,
/// which makes old, quiet or dull recordings sound fuller.
Map<String, Object?> buildAudioFx(VideoFx fx, List<FxBand> bands) {
  var eqOn = fx.eqOn;
  var preset = fx.eqPreset;
  var levels = fx.eqLevels;
  if (fx.smartSound) {
    eqOn = true;
    preset = -1;
    levels = [for (final b in bands) _smartGainMb(b)];
  }
  final bass = fx.smartSound ? math.max(fx.bass, 250) : fx.bass;
  final virt = fx.smartSound ? math.max(fx.surround, 300) : fx.surround;
  final loud = math.max(0, math.min(1500, fx.boostDb * 100 + (fx.smartSound ? 400 : 0)));
  return {'eq': eqOn, 'preset': preset, 'levels': levels, 'bass': bass, 'virt': virt, 'loud': loud};
}

/// 1 Mono, 2 Stereo, 6 5.1, 8 7.1
String channelLabel(int channels) {
  switch (channels) {
    case 1:
      return 'Mono';
    case 2:
      return 'Stereo';
    case 6:
      return '5.1';
    case 8:
      return '7.1';
  }
  return '$channels ch';
}

/// 4x5 colour matrix (row major, the offset column in 0..255) for contrast / brightness / saturation.
/// Neutral values give the identity matrix. Used on the standard engine; the quality engine does the same natively.
List<double> enhanceColorMatrix(EnhanceValues v) {
  final sat = 1 + v.saturation;
  const lr = 0.2126;
  const lg = 0.7152;
  const lb = 0.0722;
  final k = 1 + v.contrast;
  final shift = 128 * (1 - k) + v.brightness * 255;
  List<double> row(double r, double g, double b) => [r * k, g * k, b * k, 0, shift];
  return [
    ...row((1 - sat) * lr + sat, (1 - sat) * lg, (1 - sat) * lb),
    ...row((1 - sat) * lr, (1 - sat) * lg + sat, (1 - sat) * lb),
    ...row((1 - sat) * lr, (1 - sat) * lg, (1 - sat) * lb + sat),
    0, 0, 0, 1, 0,
  ];
}

/// Picture size limits offered in the quality sheet: label -> (width, height); (0, 0) = no limit.
const pictureLimits = <int, (int, int)>{
  0: (0, 0),
  2160: (3840, 2160),
  1440: (2560, 1440),
  1080: (1920, 1080),
  720: (1280, 720),
  480: (854, 480),
};
