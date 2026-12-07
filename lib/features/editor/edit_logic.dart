import 'dart:math' as math;

import 'package:path/path.dart' as p;

/// Session 28 (Music phase M4): pure logic of the audio editor (unit tested).
/// The native engine (tool/templates/AudioEditor.kt) does the same fade maths on the audio itself.

class EditPlan {
  const EditPlan({required this.startMs, required this.endMs, this.fadeInMs = 0, this.fadeOutMs = 0, this.gainDb = 0});

  /// Whole song.
  factory EditPlan.whole(int durationMs) => EditPlan(startMs: 0, endMs: durationMs);

  final int startMs;
  final int endMs;
  final int fadeInMs;
  final int fadeOutMs;
  final double gainDb;

  int get lengthMs => endMs - startMs;

  EditPlan copyWith({int? startMs, int? endMs, int? fadeInMs, int? fadeOutMs, double? gainDb}) => EditPlan(
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        fadeInMs: fadeInMs ?? this.fadeInMs,
        fadeOutMs: fadeOutMs ?? this.fadeOutMs,
        gainDb: gainDb ?? this.gainDb,
      );

  /// A message for the owner when the plan cannot be saved, null when it is fine.
  String? validate(int durationMs) {
    if (durationMs <= 0) return 'The length of this song is unknown, so it cannot be edited.';
    if (startMs < 0 || endMs > durationMs + 50) return 'The selection is outside the song.';
    if (endMs <= startMs) return 'The end must be after the start.';
    if (lengthMs < 500) return 'Select at least half a second.';
    if (fadeInMs < 0 || fadeOutMs < 0 || fadeInMs + fadeOutMs > lengthMs) return 'The fades are longer than the selection.';
    if (gainDb < -24 || gainDb > 24) return 'The volume change must stay between -24 and +24 dB.';
    return null;
  }

  /// true = saving would only re-encode the same audio (the owner probably forgot to change something).
  bool isUnchanged(int durationMs) => startMs <= 0 && endMs >= durationMs - 50 && fadeInMs == 0 && fadeOutMs == 0 && gainDb == 0;

  /// A short plain description for the result card.
  String describe() {
    final parts = <String>[
      'Part ${_t(startMs)} - ${_t(endMs)}',
      if (fadeInMs > 0) 'fade in ${(fadeInMs / 1000).toStringAsFixed(1)} s',
      if (fadeOutMs > 0) 'fade out ${(fadeOutMs / 1000).toStringAsFixed(1)} s',
      if (gainDb != 0) '${gainDb > 0 ? '+' : ''}${gainDb.toStringAsFixed(1)} dB',
    ];
    return parts.join(' · ');
  }
}

String _t(int ms) {
  final d = Duration(milliseconds: ms);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final tenth = (d.inMilliseconds.remainder(1000) ~/ 100);
  final base = d.inHours > 0 ? '${d.inHours}:${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:$s' : '${d.inMinutes}:$s';
  return '$base.$tenth';
}

/// "1:05.3" - minutes, seconds and tenths (selection times).
String editTime(int ms) => _t(ms);

/// Gain (0..1) at output frame [frame] of [total] frames: linear fade in at the start, linear fade out at the end.
/// Same formula as AudioEditor.kt.
double fadeGain(int frame, int total, int fadeIn, int fadeOut) {
  var g = 1.0;
  if (fadeIn > 0 && frame < fadeIn) g *= frame / fadeIn;
  if (fadeOut > 0) {
    final left = total - frame;
    if (left < fadeOut) g *= math.max(0, left) / fadeOut;
  }
  return g;
}

/// The dB change that brings the loudest sample [peak] (0..1) to [targetDb] (default -1 dBFS), limited to +-24 dB.
/// null when the file is silent (nothing to normalise).
double? peakToGainDb(double peak, {double targetDb = -1}) {
  if (peak <= 0.0001) return null;
  final g = targetDb - 20 * math.log(peak) / math.ln10;
  return g.clamp(-24, 24).toDouble();
}

/// "Song (edited).m4a", then "Song (edited 2).m4a" ... never overwrites an existing file.
String editedFileName(String originalName, bool Function(String candidate) exists) {
  final base = p.basenameWithoutExtension(originalName);
  var name = '$base (edited).m4a';
  var n = 2;
  while (exists(name)) {
    name = '$base (edited $n).m4a';
    n++;
  }
  return name;
}

/// AAC bit rates offered when saving.
const exportBitrates = <int>[96000, 128000, 192000, 256000];

String bitrateChoiceLabel(int bps) => '${bps ~/ 1000} kbps';

/// Rough size of the saved file in bytes.
int estimateBytes(int lengthMs, int bitrate) => (lengthMs / 1000 * bitrate / 8).round();

// ---------------------------------------------------------------------------------------------------------------------
// Session 31: segments (merge, cut-out, split, extract audio) and WAV output

/// One piece of a job: [startMs, endMs) of a file.
class AudioSegment {
  const AudioSegment(this.path, this.startMs, this.endMs);

  final String path;
  final int startMs;
  final int endMs;

  int get lengthMs => endMs - startMs;

  Map<String, Object> toMap() => {'path': path, 'startMs': startMs, 'endMs': endMs};
}

enum ExportFormat { m4a, wav }

extension ExportFormatInfo on ExportFormat {
  String get ext => this == ExportFormat.wav ? 'wav' : 'm4a';

  String get label => this == ExportFormat.wav ? 'WAV (large, no quality loss)' : 'M4A (AAC, small)';

  String get shortLabel => this == ExportFormat.wav ? 'WAV' : 'M4A';
}

/// What is left of a song when the part [cutStartMs, cutEndMs) is taken out: the piece before and the piece after,
/// each only if it is at least half a second long. Empty list = nothing would be left.
List<AudioSegment> cutOutSegments(String path, int durationMs, int cutStartMs, int cutEndMs) {
  final out = <AudioSegment>[];
  if (cutStartMs >= 500) out.add(AudioSegment(path, 0, cutStartMs));
  if (durationMs - cutEndMs >= 500) out.add(AudioSegment(path, cutEndMs, durationMs));
  return out;
}

/// Split a song at [atMs] into two parts. null when one side would be shorter than half a second.
({AudioSegment first, AudioSegment second})? splitSegments(String path, int durationMs, int atMs) {
  if (atMs < 500 || durationMs - atMs < 500) return null;
  return (first: AudioSegment(path, 0, atMs), second: AudioSegment(path, atMs, durationMs));
}

/// "Song (part 1).m4a" style names that never overwrite an existing file.
String partFileName(String originalName, int part, String ext, bool Function(String candidate) exists) {
  final base = p.basenameWithoutExtension(originalName);
  var name = '$base (part $part).$ext';
  var n = 2;
  while (exists(name)) {
    name = '$base (part $part, $n).$ext';
    n++;
  }
  return name;
}

/// Like [editedFileName] but for any extension (m4a or wav).
String editedFileNameFor(String originalName, String ext, bool Function(String candidate) exists) {
  final base = p.basenameWithoutExtension(originalName);
  var name = '$base (edited).$ext';
  var n = 2;
  while (exists(name)) {
    name = '$base (edited $n).$ext';
    n++;
  }
  return name;
}

/// "Merged (3 songs).m4a", then "Merged (3 songs 2).m4a" ...
String mergedFileName(int count, String ext, bool Function(String candidate) exists) {
  var name = 'Merged ($count songs).$ext';
  var n = 2;
  while (exists(name)) {
    name = 'Merged ($count songs $n).$ext';
    n++;
  }
  return name;
}

/// Silence between merged songs (milliseconds).
const mergeGaps = <int>[0, 500, 1000, 2000];

String gapLabel(int ms) => ms == 0 ? 'No gap' : '${ms / 1000} s gap';

/// Merge several songs into one file.
class MergePlan {
  const MergePlan({required this.segments, this.gapMs = 0, this.fadeInMs = 0, this.fadeOutMs = 0, this.gainDb = 0});

  final List<AudioSegment> segments;
  final int gapMs;
  final int fadeInMs;
  final int fadeOutMs;
  final double gainDb;

  int get totalMs => segments.fold<int>(0, (a, s) => a + s.lengthMs) + gapMs * (segments.length > 1 ? segments.length - 1 : 0);

  String? validate() {
    if (segments.length < 2) return 'Choose at least two songs to merge.';
    for (final s in segments) {
      if (s.lengthMs < 500) return 'A song is too short or its length is unknown: ${p.basename(s.path)}';
    }
    if (gapMs < 0 || gapMs > 5000) return 'The gap must be between 0 and 5 seconds.';
    if (totalMs > 6 * 3600 * 1000) return 'The result would be longer than 6 hours.';
    if (fadeInMs < 0 || fadeOutMs < 0 || fadeInMs + fadeOutMs > totalMs) return 'The fades are longer than the result.';
    if (gainDb < -24 || gainDb > 24) return 'The volume change must stay between -24 and +24 dB.';
    return null;
  }
}

/// Rough WAV size (16-bit PCM) when the real format is not known yet: CD quality stereo unless told otherwise.
int estimateWavBytes(int lengthMs, {int sampleRate = 44100, int channels = 2}) => (lengthMs / 1000 * sampleRate * channels * 2).round();

/// Size estimate for the chosen format.
int estimateFormatBytes(ExportFormat f, int lengthMs, int bitrate, {int sampleRate = 44100, int channels = 2}) =>
    f == ExportFormat.wav ? estimateWavBytes(lengthMs, sampleRate: sampleRate, channels: channels) : estimateBytes(lengthMs, bitrate);


// ---------------------------------------------------------------------------------------------------------------------
// Session 33: voice clean-up (offline DSP, no AI) and the ad after a saved export

/// A ready-made voice clean-up. [params] go to the native engine (AudioEditor.kt VoiceFx): hpHz = rumble filter, gateDb /
/// gateRangeDb = noise gate, speechEq = presence boost, compThreshDb / compRatio / makeupDb = compressor.
class VoiceFxPreset {
  const VoiceFxPreset(this.id, this.label, this.hint, this.params);

  final String id;
  final String label;
  final String hint;
  final Map<String, Object> params;
}

const voiceFxPresets = <VoiceFxPreset>[
  VoiceFxPreset('off', 'Off', 'No clean-up', {}),
  VoiceFxPreset('clean', 'Clean voice', 'Light: removes rumble and quiet hiss, evens out the loudness', {
    'hpHz': 80, 'gateDb': -52, 'gateRangeDb': -16, 'speechEq': true, 'compThreshDb': -22, 'compRatio': 2.5, 'makeupDb': 3,
  }),
  VoiceFxPreset('lecture', 'Lecture / meeting', 'For a far-away microphone: stronger hiss reduction and more even loudness', {
    'hpHz': 100, 'gateDb': -48, 'gateRangeDb': -20, 'speechEq': true, 'compThreshDb': -24, 'compRatio': 3.5, 'makeupDb': 5,
  }),
  VoiceFxPreset('strong', 'Strong clean-up', 'For noisy recordings: can sound a little "closed"; listen first', {
    'hpHz': 120, 'gateDb': -42, 'gateRangeDb': -24, 'speechEq': true, 'compThreshDb': -26, 'compRatio': 4, 'makeupDb': 6,
  }),
];

VoiceFxPreset voiceFxPresetById(String? id) => voiceFxPresets.firstWhere((p) => p.id == id, orElse: () => voiceFxPresets.first);

/// Mains hum filter: 0 = off, 50 Hz (India, Europe ...) or 60 Hz (USA ...). The 2nd harmonic is removed too.
const humChoices = <int>[0, 50, 60];

String humLabel(int hz) => hz == 0 ? 'No hum filter' : '$hz Hz hum';

class EnhanceSettings {
  const EnhanceSettings({this.presetId = 'off', this.humHz = 0});

  final String presetId;
  final int humHz;

  bool get isOff => presetId == 'off' && humHz == 0;

  EnhanceSettings copyWith({String? presetId, int? humHz}) => EnhanceSettings(presetId: presetId ?? this.presetId, humHz: humHz ?? this.humHz);

  /// What the native engine gets; null = nothing to do.
  Map<String, Object>? toMap() {
    if (isOff) return null;
    return {...voiceFxPresetById(presetId).params, if (humHz > 0) 'humHz': humHz};
  }

  String describe() {
    final parts = <String>[
      if (presetId != 'off') voiceFxPresetById(presetId).label,
      if (humHz > 0) '$humHz Hz hum removed',
    ];
    return parts.join(' + ');
  }
}

/// Post-export full-screen ad: shown when the owner leaves a result screen, on every [every]-th saved result. Never while saving.
bool exportInterstitialDue({required bool enabled, required int saved, required int every}) => enabled && every > 0 && saved > 0 && saved % every == 0;

// ---------------------------------------------------------------------------------------------------------------------
// Session 35: background music under a recording (mix)

const defaultBedGainDb = -18.0;
const minBedGainDb = -40.0;
const maxBedGainDb = -6.0;

/// A song that plays quietly under the edited audio (it repeats until the audio ends). Not changed by clean-up or voice filters.
class BedMusic {
  const BedMusic(this.path, {this.gainDb = defaultBedGainDb});

  final String path;
  final double gainDb;

  BedMusic withGain(double db) => BedMusic(path, gainDb: db.clamp(minBedGainDb, maxBedGainDb).toDouble());

  /// A message for the owner when this cannot be used, null when it is fine.
  String? validate({String? mainPath}) {
    if (path.isEmpty) return 'Choose a song for the background.';
    if (mainPath != null && mainPath == path) return 'The background music must be a different file than the audio you edit.';
    if (gainDb < minBedGainDb || gainDb > maxBedGainDb) return 'The background volume must stay between ${minBedGainDb.round()} and ${maxBedGainDb.round()} dB.';
    return null;
  }

  Map<String, Object> toMap() => {'path': path, 'gainDb': gainDb};

  /// "-18 dB" style label (the quieter, the lower).
  String gainLabel() => '${gainDb.round()} dB';
}
