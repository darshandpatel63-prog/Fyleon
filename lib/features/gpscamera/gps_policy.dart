/// Pure rules for the two money-related parts of the GPS Camera:
///  1. the one-hour "remove Fyleon logo" reward
///  2. when a full-screen (interstitial) ad may be shown
/// Both are unit tested (test/session20_test.dart).

// ---------------------------------------------------------------- logo-free hour

class LogoUnlock {
  LogoUnlock._();

  /// How long one confirmed rewarded ad removes the logo.
  static const length = Duration(hours: 1);

  /// Time left of the logo-free period. [expiryMs] is the saved expiry time (epoch milliseconds), null = none.
  /// Never more than [max]: if the clock of the phone is moved back, the user still gets at most one hour.
  static Duration remaining(int? expiryMs, DateTime now, {Duration max = length}) {
    if (expiryMs == null) return Duration.zero;
    final left = DateTime.fromMillisecondsSinceEpoch(expiryMs).difference(now);
    if (left <= Duration.zero) return Duration.zero;
    return left > max ? max : left;
  }

  static bool isActive(int? expiryMs, DateTime now, {Duration max = length}) => remaining(expiryMs, now, max: max) > Duration.zero;

  /// The new expiry after an ad. Only a CONFIRMED reward ([earned] = true, from the ad SDK's reward callback) gives time.
  /// Closing, skipping or a failed ad returns the old value unchanged.
  static int? afterAd({required bool earned, required int? current, required DateTime now, Duration max = length}) {
    if (!earned) return current;
    return now.add(max).millisecondsSinceEpoch;
  }

  /// `59:59`, `1:00:00`
  static String format(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }
}

// ---------------------------------------------------------------- interstitial policy

class GpsAdState {
  const GpsAdState({this.opens = 0, this.photos = 0, this.pending = false, this.lastShownMs});

  /// Successful GPS Camera openings since the last full-screen ad (a widget launch counts as an opening).
  final int opens;

  /// Photos saved since the last full-screen ad.
  final int photos;

  /// The limit was reached and an ad is waiting for a safe moment.
  final bool pending;

  /// When a GPS Camera full-screen ad was last shown (epoch ms).
  final int? lastShownMs;

  GpsAdState copyWith({int? opens, int? photos, bool? pending, int? lastShownMs}) => GpsAdState(
        opens: opens ?? this.opens,
        photos: photos ?? this.photos,
        pending: pending ?? this.pending,
        lastShownMs: lastShownMs ?? this.lastShownMs,
      );

  Map<String, dynamic> toJson() => {'o': opens, 'p': photos, 'w': pending, 'l': lastShownMs};

  factory GpsAdState.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => v is num ? v.toInt().clamp(0, 1000000) : 0;
    return GpsAdState(
      opens: n(j['o']),
      photos: n(j['p']),
      pending: j['w'] == true,
      lastShownMs: j['l'] is num ? (j['l'] as num).toInt() : null,
    );
  }
}

/// ONE shared rule: an ad becomes due after [every] successful openings OR [every] saved photos (whichever comes first).
/// It is shown only at a safe moment (a photo is finished and the review is closed, or the user leaves the camera),
/// never while opening, framing, pressing the shutter, saving or editing the stamp, and never twice within [cooldown].
class GpsAdPolicy {
  const GpsAdPolicy({this.every = 3, this.cooldown = const Duration(minutes: 10)});

  final int every;
  final Duration cooldown;

  GpsAdState afterOpen(GpsAdState s) {
    final o = s.opens + 1;
    return s.copyWith(opens: o, pending: s.pending || o >= every || s.photos >= every);
  }

  GpsAdState afterPhotoSaved(GpsAdState s) {
    final p = s.photos + 1;
    return s.copyWith(photos: p, pending: s.pending || p >= every || s.opens >= every);
  }

  bool cooldownOver(GpsAdState s, DateTime now) {
    final last = s.lastShownMs;
    if (last == null) return true;
    return now.difference(DateTime.fromMillisecondsSinceEpoch(last)) >= cooldown;
  }

  /// [safeMoment] must be true only at a natural pause. When it returns true the caller tries to show the ad.
  bool due(GpsAdState s, DateTime now, {required bool safeMoment}) => safeMoment && s.pending && cooldownOver(s, now);

  /// After an ad was REALLY shown: both counters start again, so a session count and a photo count can never give two ads in a row.
  GpsAdState afterShown(GpsAdState s, DateTime now) => GpsAdState(lastShownMs: now.millisecondsSinceEpoch);
}
