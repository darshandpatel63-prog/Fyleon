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
