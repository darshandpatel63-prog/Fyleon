import 'dart:ui' show Size;

import '../video_models.dart';

/// The state of a player, the same shape for both engines (so the screen does not care which one plays).
class FyValue {
  const FyValue({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.size = Size.zero,
    this.isInitialized = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isLooping = false,
    this.hasError = false,
    this.errorDescription,
    this.speed = 1.0,
    this.renderedFirstFrame = false,
  });

  final Duration position;
  final Duration duration;
  final Size size;
  final bool isInitialized;
  final bool isPlaying;
  final bool isBuffering;
  final bool isLooping;
  final bool hasError;
  final String? errorDescription;
  final double speed;

  /// true once the first picture was really drawn (the quality engine reports it; used to detect a black picture)
  final bool renderedFirstFrame;

  double get aspectRatio => size.height <= 0 || size.width <= 0 ? 1 : size.width / size.height;

  FyValue copyWith({
    Duration? position,
    Duration? duration,
    Size? size,
    bool? isInitialized,
    bool? isPlaying,
    bool? isBuffering,
    bool? isLooping,
    bool? hasError,
    String? errorDescription,
    double? speed,
    bool? renderedFirstFrame,
  }) =>
      FyValue(
        position: position ?? this.position,
        duration: duration ?? this.duration,
        size: size ?? this.size,
        isInitialized: isInitialized ?? this.isInitialized,
        isPlaying: isPlaying ?? this.isPlaying,
        isBuffering: isBuffering ?? this.isBuffering,
        isLooping: isLooping ?? this.isLooping,
        hasError: hasError ?? this.hasError,
        errorDescription: errorDescription ?? this.errorDescription,
        speed: speed ?? this.speed,
        renderedFirstFrame: renderedFirstFrame ?? this.renderedFirstFrame,
      );
}

/// One picture / sound / subtitle stream inside the file (quality engine).
class FyTrack {
  const FyTrack({
    required this.type,
    required this.group,
    required this.index,
    required this.selected,
    required this.supported,
    this.mime,
    this.lang,
    this.label,
    this.width,
    this.height,
    this.fps,
    this.bitrate,
    this.channels,
    this.sampleRate,
    this.hdr,
  });

  final String type; // video | audio | text
  final int group;
  final int index;
  final bool selected;
  final bool supported;
  final String? mime;
  final String? lang;
  final String? label;
  final int? width;
  final int? height;
  final double? fps;
  final int? bitrate;
  final int? channels;
  final int? sampleRate;
  final String? hdr;

  static FyTrack? fromMap(Map<Object?, Object?> m) {
    final type = m['type'];
    if (type is! String) return null;
    int? i(Object? v) => v is num ? v.toInt() : null;
    return FyTrack(
      type: type,
      group: i(m['group']) ?? 0,
      index: i(m['track']) ?? 0,
      selected: m['selected'] == true,
      supported: m['supported'] != false,
      mime: m['mime'] as String?,
      lang: m['lang'] as String?,
      label: m['label'] as String?,
      width: i(m['w']),
      height: i(m['h']),
      fps: m['fps'] is num ? (m['fps'] as num).toDouble() : null,
      bitrate: i(m['bitrate']),
      channels: i(m['channels']),
      sampleRate: i(m['sampleRate']),
      hdr: m['hdr'] as String?,
    );
  }

  /// "1920x1080  30 fps  H.264 (AVC)  4.2 Mbit/s  HDR10" / "Gujarati  AAC  Stereo  48 kHz" / "English"
  String describe() {
    final parts = <String>[];
    switch (type) {
      case 'video':
        if (width != null && height != null) parts.add('${width}x$height');
        if (fps != null) parts.add('${fps!.round()} fps');
        if (mime != null) parts.add(codecLabel(mime!));
        if (bitrate != null) parts.add('${(bitrate! / 1000000).toStringAsFixed(1)} Mbit/s');
        if (hdr != null) parts.add(hdr!);
      case 'audio':
        final l = languageName(lang);
        if (l != null) parts.add(l);
        if (label != null && label!.isNotEmpty && label != l) parts.add(label!);
        if (mime != null) parts.add(codecLabel(mime!));
        if (channels != null) parts.add(channelLabel(channels!));
        if (sampleRate != null) parts.add('${(sampleRate! / 1000).toStringAsFixed(sampleRate! % 1000 == 0 ? 0 : 1)} kHz');
      default:
        final l = languageName(lang);
        if (l != null) parts.add(l);
        if (label != null && label!.isNotEmpty && label != l) parts.add(label!);
        if (parts.isEmpty && mime != null) parts.add(codecLabel(mime!));
    }
    final text = parts.join('  ');
    return text.isEmpty ? '${type == 'video' ? 'Video' : (type == 'audio' ? 'Audio' : 'Subtitle')} ${index + 1}' : (supported ? text : '$text  (not supported)');
  }
}

/// What the phone's sound effects can do (equalizer bands, presets, bass / surround / loudness).
class FxInfo {
  const FxInfo({this.bands = const [], this.presets = const [], this.bass = false, this.virtualizer = false, this.loudness = false, this.control = true, this.session = 0});

  final List<FxBand> bands;
  final List<String> presets;
  final bool bass;
  final bool virtualizer;
  final bool loudness;

  /// false = another app (Dolby, a system equalizer...) holds the equalizer: our changes may not be heard.
  final bool control;

  /// Android audio session the effects are attached to (0 = none).
  final int session;

  /// true when at least one effect really exists on the phone.
  bool get anyEffect => bands.isNotEmpty || bass || virtualizer || loudness;

  static FxInfo fromMap(Map<Object?, Object?> m) {
    int i(Object? v) => v is num ? v.toInt() : 0;
    final bands = <FxBand>[];
    final raw = m['bands'];
    if (raw is List) {
      for (final b in raw) {
        if (b is Map) {
          bands.add(FxBand(freq: i(b['freq']), min: i(b['min']), max: i(b['max']), level: i(b['level'])));
        }
      }
    }
    return FxInfo(
      bands: bands,
      presets: [for (final p in (m['presets'] as List? ?? const [])) p.toString()],
      bass: m['bass'] == true,
      virtualizer: m['virtualizer'] == true,
      loudness: m['loudness'] == true,
      control: m['control'] != false,
      session: i(m['session']),
    );
  }
}

/// Which decoders the quality engine really uses (MX-style HW / SW chip).
class DecoderUse {
  const DecoderUse({this.mode = 'hw', this.video, this.audio});

  /// 'hw' = hardware first, 'sw' = software first, 'std' = standard engine (the phone's default player).
  final String mode;
  final String? video;
  final String? audio;

  /// Software decoders on Android are named c2.android.* / OMX.google.* / *ffmpeg*.
  static bool isSoftwareName(String? name) {
    if (name == null) return false;
    final n = name.toLowerCase();
    return n.startsWith('c2.android.') || n.startsWith('omx.google.') || n.contains('ffmpeg') || n.contains('.sw.');
  }

  /// Chip text: HW, SW (asked) or "HW*" when software was asked but the phone only had a hardware decoder (or the reverse).
  String get chip {
    if (mode == 'std') return 'STD';
    final asked = mode == 'sw' ? 'SW' : 'HW';
    if (video == null) return asked;
    final real = isSoftwareName(video) ? 'SW' : 'HW';
    return real == asked ? asked : '$asked*';
  }

  static DecoderUse fromMap(Map<Object?, Object?> m) => DecoderUse(
        mode: m['mode'] == 'sw' ? 'sw' : 'hw',
        video: m['video'] as String?,
        audio: m['audio'] as String?,
      );
}

/// Plain words for the error codes of the quality engine.
String describeNativeError(String code) {
  switch (code) {
    case 'ERROR_CODE_DECODER_INIT_FAILED':
      return 'The phone could not start a decoder for this video.';
    case 'ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES':
      return 'This video is bigger or faster than this phone\'s decoder can handle (for example 6K or 8K).';
    case 'ERROR_CODE_DECODING_FORMAT_UNSUPPORTED':
    case 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED':
    case 'ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED':
      return 'This video format is not supported by the phone.';
    case 'ERROR_CODE_PARSING_CONTAINER_MALFORMED':
      return 'The file is damaged or cut short.';
    case 'ERROR_CODE_IO_FILE_NOT_FOUND':
      return 'The file was not found any more.';
    case 'ERROR_CODE_IO_NO_PERMISSION':
      return 'Fyleon has no permission to read this file.';
  }
  return 'Playback stopped ($code).';
}
