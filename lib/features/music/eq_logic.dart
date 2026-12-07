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
  const EqSettings({this.enabled = false, this.presetId = 'flat', this.custom, this.boostDb = 0, this.spatial = 0, this.limiter = false});

  final bool enabled;

  /// A preset id, or 'custom' when the owner moved a band by hand.
  final String presetId;

  /// Band gains the owner set by hand (used when presetId == 'custom').
  final List<double>? custom;

  /// Volume boost in dB, 0 = off. Max 6 (no limiter exists yet, so it stays small).
  final double boostDb;

  /// "Fyleon spatial sound": strength 0-100 % (0 = off), uses the phone's Virtualizer effect.
  final int spatial;

  /// Limiter on: protects against distortion. Always on while a volume boost is used.
  final bool limiter;

  bool get useLimiter => limiter || boostDb > 0;

  EqSettings copyWith({bool? enabled, String? presetId, List<double>? custom, double? boostDb, int? spatial, bool? limiter}) => EqSettings(
        enabled: enabled ?? this.enabled,
        presetId: presetId ?? this.presetId,
        custom: custom ?? this.custom,
        boostDb: (boostDb ?? this.boostDb).clamp(0, 6).toDouble(),
        spatial: (spatial ?? this.spatial).clamp(0, 100),
        limiter: limiter ?? this.limiter,
      );

  String encode() => jsonEncode({'e': enabled, 'p': presetId, if (custom != null) 'c': custom, 'b': boostDb, 's': spatial, 'l': limiter});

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
        spatial: j['s'] is num ? (j['s'] as num).toInt().clamp(0, 100) : 0,
        limiter: j['l'] == true,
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

// ---------------------------------------------------------------------------------------------------------------------
// Session 31: the owner's own presets

const maxUserEqPresets = 20;
const maxEqPresetNameLength = 24;

/// A preset the owner saved: a name and one gain (dB) per band of THIS phone's equalizer.
class UserEqPreset {
  const UserEqPreset(this.name, this.gains);

  final String name;
  final List<double> gains;

  /// A preset only fits a phone with the same number of bands (different phones have different band counts).
  bool fits(int bandCount) => gains.length == bandCount;

  Map<String, Object> toJson() => {'n': name, 'g': gains};

  static UserEqPreset? fromJson(Object? j) {
    if (j is! Map) return null;
    final n = j['n'], g = j['g'];
    if (n is! String || n.trim().isEmpty || g is! List) return null;
    final gains = [for (final v in g) if (v is num) v.toDouble()];
    if (gains.isEmpty) return null;
    return UserEqPreset(n, gains);
  }
}

class UserEqStore {
  const UserEqStore([this.presets = const []]);

  final List<UserEqPreset> presets;

  /// A message for the owner when the name cannot be used, null when it is fine. Saving under an existing name replaces it.
  String? validateName(String raw) {
    final name = raw.trim();
    if (name.isEmpty) return 'Write a name for the preset.';
    if (name.length > maxEqPresetNameLength) return 'The name can have at most $maxEqPresetNameLength letters.';
    if (eqPresets.any((b) => b.label.toLowerCase() == name.toLowerCase() || b.id == name.toLowerCase())) {
      return 'This name is used by a built-in preset.';
    }
    final isNew = !presets.any((e) => e.name.toLowerCase() == name.toLowerCase());
    if (isNew && presets.length >= maxUserEqPresets) return 'You can keep at most $maxUserEqPresets presets. Delete one first.';
    return null;
  }

  /// Saves (or replaces) a preset. The name must be valid ([validateName]).
  UserEqStore save(String name, List<double> gains) {
    final n = name.trim();
    final rest = [for (final e in presets) if (e.name.toLowerCase() != n.toLowerCase()) e];
    return UserEqStore([...rest, UserEqPreset(n, List<double>.of(gains))]);
  }

  UserEqStore remove(String name) => UserEqStore([for (final e in presets) if (e.name != name) e]);

  String encode() => jsonEncode([for (final e in presets) e.toJson()]);

  static UserEqStore decode(String? raw) {
    if (raw == null || raw.isEmpty) return const UserEqStore();
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const UserEqStore();
      return UserEqStore([for (final e in j) if (UserEqPreset.fromJson(e) != null) UserEqPreset.fromJson(e)!]);
    } catch (_) {
      return const UserEqStore();
    }
  }
}

/// true when the two gain lists are the same within [eps] dB (to show which preset is selected).
bool sameGains(List<double> a, List<double> b, {double eps = 0.05}) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i] - b[i]).abs() > eps) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------------------------------------------------
// Session 32: separate equalizer settings for speaker / wired headphones / Bluetooth

enum AudioRoute { speaker, wired, bluetooth }

AudioRoute audioRouteFromName(String? n) => switch (n) {
      'bluetooth' => AudioRoute.bluetooth,
      'wired' => AudioRoute.wired,
      _ => AudioRoute.speaker,
    };

String audioRouteLabel(AudioRoute r) => switch (r) {
      AudioRoute.speaker => 'Phone speaker',
      AudioRoute.wired => 'Wired headphones',
      AudioRoute.bluetooth => 'Bluetooth',
    };

/// Equalizer settings kept separately for each output. [enabled] = the owner switched "separate settings" on.
class RouteProfiles {
  const RouteProfiles({this.enabled = false, this.routes = const {}});

  final bool enabled;
  final Map<AudioRoute, EqSettings> routes;

  EqSettings? of(AudioRoute r) => routes[r];

  RouteProfiles withRoute(AudioRoute r, EqSettings s) => RouteProfiles(enabled: enabled, routes: {...routes, r: s});

  RouteProfiles withEnabled(bool on) => RouteProfiles(enabled: on, routes: routes);

  String encode() => jsonEncode({'e': enabled, 'r': {for (final e in routes.entries) e.key.name: e.value.encode()}});

  static RouteProfiles decode(String? raw) {
    if (raw == null || raw.isEmpty) return const RouteProfiles();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const RouteProfiles();
      final r = j['r'];
      final routes = <AudioRoute, EqSettings>{};
      if (r is Map) {
        for (final e in r.entries) {
          final name = e.key;
          if (name is! String || e.value is! String) continue;
          final route = AudioRoute.values.where((x) => x.name == name);
          if (route.isEmpty) continue;
          routes[route.first] = EqSettings.decode(e.value as String);
        }
      }
      return RouteProfiles(enabled: j['e'] == true, routes: routes);
    } catch (_) {
      return const RouteProfiles();
    }
  }
}
