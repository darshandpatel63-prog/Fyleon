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

enum ExportFormat { m4a, opus, flac, wav }

extension ExportFormatInfo on ExportFormat {
  String get ext => switch (this) { ExportFormat.m4a => 'm4a', ExportFormat.opus => 'opus', ExportFormat.flac => 'flac', ExportFormat.wav => 'wav' };

  String get label => switch (this) {
        ExportFormat.m4a => 'M4A (AAC, small, plays everywhere)',
        ExportFormat.opus => 'Opus (very small, modern phones)',
        ExportFormat.flac => 'FLAC (lossless, medium size)',
        ExportFormat.wav => 'WAV (large, no quality loss)',
      };

  String get shortLabel => switch (this) { ExportFormat.m4a => 'M4A', ExportFormat.opus => 'Opus', ExportFormat.flac => 'FLAC', ExportFormat.wav => 'WAV' };

  /// m4a and opus are compressed with a bit rate the owner chooses; wav and flac are lossless.
  bool get usesBitrate => this == ExportFormat.m4a || this == ExportFormat.opus;
}

/// The format named by the native side ("m4a", "opus", "flac", "wav"), or null.
ExportFormat? exportFormatFromName(String? n) {
  for (final f in ExportFormat.values) {
    if (f.ext == n) return f;
  }
  return null;
}

/// Formats offered when the phone cannot tell (always possible): M4A and WAV.
const baseExportFormats = <ExportFormat>[ExportFormat.m4a, ExportFormat.wav];

/// The list the owner sees: the formats the phone reported, in the usual order; M4A and WAV are always there.
List<ExportFormat> offeredFormats(Iterable<String> reported) {
  final have = {for (final n in reported) if (exportFormatFromName(n) != null) exportFormatFromName(n)!};
  return [for (final f in ExportFormat.values) if (f == ExportFormat.m4a || f == ExportFormat.wav || have.contains(f)) f];
}

/// Bit rates offered for a compressed format (empty for lossless formats).
List<int> bitratesFor(ExportFormat f) => switch (f) {
      ExportFormat.m4a => exportBitrates,
      ExportFormat.opus => const [32000, 64000, 96000, 128000, 192000],
      _ => const <int>[],
    };

int defaultBitrateFor(ExportFormat f) => f == ExportFormat.opus ? 96000 : 128000;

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
int estimateFormatBytes(ExportFormat f, int lengthMs, int bitrate, {int sampleRate = 44100, int channels = 2}) => switch (f) {
      ExportFormat.wav => estimateWavBytes(lengthMs, sampleRate: sampleRate, channels: channels),
      ExportFormat.flac => (estimateWavBytes(lengthMs, sampleRate: sampleRate, channels: channels) * 0.6).round(), // lossless: about 60 % of WAV
      _ => estimateBytes(lengthMs, bitrate),
    };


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

/// Spectral noise reduction strengths ([db] = the most the noise is turned down, [alpha] = how hard the estimated noise is subtracted).
class DenoiseLevel {
  const DenoiseLevel(this.id, this.label, this.db, this.alpha);

  final String id;
  final String label;
  final double db;
  final double alpha;
}

const denoiseLevels = <DenoiseLevel>[
  DenoiseLevel('off', 'Off', 0, 0),
  DenoiseLevel('light', 'Light', 8, 1.0),
  DenoiseLevel('medium', 'Medium', 12, 1.6),
  DenoiseLevel('strong', 'Strong', 18, 2.4),
];

DenoiseLevel denoiseLevelById(String? id) => denoiseLevels.firstWhere((d) => d.id == id, orElse: () => denoiseLevels.first);

class EnhanceSettings {
  const EnhanceSettings({this.presetId = 'off', this.humHz = 0, this.denoise = 'off', this.declick = false});

  final String presetId;
  final int humHz;

  /// 'off', 'light', 'medium' or 'strong' (spectral noise reduction)
  final String denoise;

  /// Remove single-sample clicks and pops.
  final bool declick;

  bool get isOff => presetId == 'off' && humHz == 0 && denoise == 'off' && !declick;

  EnhanceSettings copyWith({String? presetId, int? humHz, String? denoise, bool? declick}) => EnhanceSettings(
        presetId: presetId ?? this.presetId,
        humHz: humHz ?? this.humHz,
        denoise: denoise ?? this.denoise,
        declick: declick ?? this.declick,
      );

  /// What the native engine gets; null = nothing to do.
  Map<String, Object>? toMap() {
    if (isOff) return null;
    final dn = denoiseLevelById(denoise);
    return {
      ...voiceFxPresetById(presetId).params,
      if (humHz > 0) 'humHz': humHz,
      if (dn.db > 0) 'denoiseDb': dn.db,
      if (dn.db > 0) 'denoiseAlpha': dn.alpha,
      if (declick) 'declick': true,
    };
  }

  String describe() {
    final parts = <String>[
      if (presetId != 'off') voiceFxPresetById(presetId).label,
      if (humHz > 0) '$humHz Hz hum removed',
      if (denoise != 'off') 'noise reduction (${denoiseLevelById(denoise).label.toLowerCase()})',
      if (declick) 'clicks removed',
    ];
    return parts.join(' + ');
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Session 36: loudness target

/// A loudness target in LUFS (ITU-R BS.1770); [lufs] null = leave the volume as it is.
class LoudnessChoice {
  const LoudnessChoice(this.id, this.label, this.hint, this.lufs);

  final String id;
  final String label;
  final String hint;
  final double? lufs;
}

const loudnessChoices = <LoudnessChoice>[
  LoudnessChoice('off', 'Off', 'Volume stays as it is (only the volume slider above)', null),
  LoudnessChoice('podcast', '-16 LUFS', 'Speech, podcasts, lectures', -16),
  LoudnessChoice('streaming', '-14 LUFS', 'Music for streaming services', -14),
  LoudnessChoice('broadcast', '-23 LUFS', 'Broadcast / TV standard (quiet and safe)', -23),
];

LoudnessChoice loudnessChoiceById(String? id) => loudnessChoices.firstWhere((c) => c.id == id, orElse: () => loudnessChoices.first);

/// Post-export full-screen ad: shown when the owner leaves a result screen, on every [every]-th saved result. Never while saving.
bool exportInterstitialDue({required bool enabled, required int saved, required int every}) => enabled && every > 0 && saved > 0 && saved % every == 0;

// ---------------------------------------------------------------------------------------------------------------------
// Session 35: background music under a recording (mix)

const defaultBedGainDb = -18.0;
const minBedGainDb = -40.0;
const maxBedGainDb = -6.0;

/// How much the music is turned down while the voice speaks (ducking).
const duckAmountDb = -12.0;

/// A song that plays quietly under the edited audio (it repeats until the audio ends). Not changed by clean-up or voice filters.
/// With [duck] the music gets about 12 dB quieter while the voice speaks and comes back in the pauses.
class BedMusic {
  const BedMusic(this.path, {this.gainDb = defaultBedGainDb, this.duck = false});

  final String path;
  final double gainDb;
  final bool duck;

  BedMusic withGain(double db) => BedMusic(path, gainDb: db.clamp(minBedGainDb, maxBedGainDb).toDouble(), duck: duck);

  BedMusic withDuck(bool on) => BedMusic(path, gainDb: gainDb, duck: on);

  /// A message for the owner when this cannot be used, null when it is fine.
  String? validate({String? mainPath}) {
    if (path.isEmpty) return 'Choose a song for the background.';
    if (mainPath != null && mainPath == path) return 'The background music must be a different file than the audio you edit.';
    if (gainDb < minBedGainDb || gainDb > maxBedGainDb) return 'The background volume must stay between ${minBedGainDb.round()} and ${maxBedGainDb.round()} dB.';
    return null;
  }

  Map<String, Object> toMap() => {'path': path, 'gainDb': gainDb, if (duck) 'duckDb': duckAmountDb};

  /// "-18 dB" style label (the quieter, the lower).
  String gainLabel() => '${gainDb.round()} dB';
}
