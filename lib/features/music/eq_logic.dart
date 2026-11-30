import 'dart:convert';
import 'dart:math' as math;

/// Session 26 (Music phase M3): equalizer presets and settings. Pure Dart (unit tested).
/// The phone has its own equalizer with 5-10 bands; presets are written once as 5 reference points (dB) and
/// stretched over however many bands the phone really has (log-frequency interpolation).

class EqPreset {
  const EqPreset(this.id, this.label, this.points);

  final String id;
  final String label;

  /// Gains in dB at 60, 230, 910, 3600, 14000 Hz.
  final List<double> points;
}

const eqReferenceHz = <double>[60, 230, 910, 3600, 14000];

const eqPresets = <EqPreset>[
  EqPreset('flat', 'Flat', [0, 0, 0, 0, 0]),
  EqPreset('bass', 'Bass boost', [5, 3, 0, 0, 0]),
  EqPreset('treble', 'Treble boost', [0, 0, 0, 3, 5]),
  EqPreset('vocal', 'Vocal', [-2, 0, 3, 3, 0]),
  EqPreset('rock', 'Rock', [4, 2, -1, 3, 4]),
  EqPreset('pop', 'Pop', [-1, 2, 4, 2, -1]),
  EqPreset('classical', 'Classical', [3, 2, -1, 2, 3]),
  EqPreset('speech', 'Podcast / speech', [-4, -1, 3, 4, 0]),
];

EqPreset eqPresetById(String? id) => eqPresets.firstWhere((p) => p.id == id, orElse: () => eqPresets.first);

/// Gain for each band of the phone (centre frequencies in Hz), clamped to the phone's own limits.
List<double> gainsForBands(EqPreset preset, List<double> centerHz, {required double minDb, required double maxDb}) {
  double at(double hz) {
    if (hz <= eqReferenceHz.first) return preset.points.first;
    if (hz >= eqReferenceHz.last) return preset.points.last;
    for (var i = 0; i < eqReferenceHz.length - 1; i++) {
      final a = eqReferenceHz[i], b = eqReferenceHz[i + 1];
      if (hz >= a && hz <= b) {
        final t = (math.log(hz) - math.log(a)) / (math.log(b) - math.log(a));
        return preset.points[i] + (preset.points[i + 1] - preset.points[i]) * t;
      }
    }
    return 0;
  }

  return [for (final f in centerHz) at(f).clamp(minDb, maxDb).toDouble()];
}

String hzLabel(double hz) => hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz' : '${hz.round()} Hz';

/// Equalizer + volume boost as the owner left them. OFF by default (blueprint 7.1).
class EqSettings {
  const EqSettings({this.enabled = false, this.presetId = 'flat', this.custom, this.boostDb = 0});

  final bool enabled;

  /// A preset id, or 'custom' when the owner moved a band by hand.
  final String presetId;

  /// Band gains the owner set by hand (used when presetId == 'custom').
  final List<double>? custom;

  /// Volume boost in dB, 0 = off. Max 6 (no limiter exists yet, so it stays small).
  final double boostDb;

  EqSettings copyWith({bool? enabled, String? presetId, List<double>? custom, double? boostDb}) => EqSettings(
        enabled: enabled ?? this.enabled,
        presetId: presetId ?? this.presetId,
        custom: custom ?? this.custom,
        boostDb: (boostDb ?? this.boostDb).clamp(0, 6).toDouble(),
      );

  String encode() => jsonEncode({'e': enabled, 'p': presetId, if (custom != null) 'c': custom, 'b': boostDb});

  static EqSettings decode(String? raw) {
    if (raw == null || raw.isEmpty) return const EqSettings();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const EqSettings();
      final c = j['c'];
      return EqSettings(
        enabled: j['e'] == true,
        presetId: j['p'] is String ? j['p'] as String : 'flat',
        custom: c is List ? [for (final v in c) if (v is num) v.toDouble()] : null,
        boostDb: j['b'] is num ? (j['b'] as num).toDouble().clamp(0, 6).toDouble() : 0,
      );
    } catch (_) {
      return const EqSettings();
    }
  }

  /// The gains to send to the phone for these bands.
  List<double> gains(List<double> centerHz, {required double minDb, required double maxDb}) {
    final c = custom;
    if (presetId == 'custom' && c != null && c.length == centerHz.length) {
      return [for (final g in c) g.clamp(minDb, maxDb).toDouble()];
    }
    return gainsForBands(eqPresetById(presetId == 'custom' ? 'flat' : presetId), centerHz, minDb: minDb, maxDb: maxDb);
  }
}
