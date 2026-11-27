import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/remote/remote_settings.dart';
import '../../core/storage/prefs.dart';
import '../ads/ad_service.dart';
import 'gps_policy.dart';

/// Counts GPS Camera openings and saved photos and shows ONE full-screen ad at a safe moment (see GpsAdPolicy).
/// Used only by the GPS Camera screens.
class GpsAdTracker {
  GpsAdTracker(this._ref);

  final Ref _ref;
  static const _key = 'gps_ad_state_v1';

  RemoteSettings get _remote => _ref.read(remoteSettingsProvider);

  GpsAdPolicy get policy => GpsAdPolicy(
        every: _remote.gpsInterstitialEvery,
        cooldown: Duration(seconds: _remote.gpsInterstitialCooldownSeconds),
      );

  GpsAdState _load() {
    final raw = _ref.read(sharedPrefsProvider).getString(_key);
    if (raw != null) {
      try {
        return GpsAdState.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
      } catch (_) {}
    }
    return const GpsAdState();
  }

  Future<void> _save(GpsAdState s) => _ref.read(sharedPrefsProvider).setString(_key, jsonEncode(s.toJson()));

  /// The camera screen opened and the preview works (also when started from the home-screen widget).
  Future<void> onCameraOpened() => _save(policy.afterOpen(_load()));

  /// A photo was written to the gallery.
  Future<void> onPhotoSaved() => _save(policy.afterPhotoSaved(_load()));

  /// Call ONLY at a safe moment (review closed, or the user leaves the camera). Returns true if an ad was shown.
  /// If nothing is loaded the eligibility stays and the next safe moment tries again.
  Future<bool> showIfDue() async {
    try {
      if (!_remote.gpsInterstitialEnabled || !_remote.interstitialEnabled) return false;
      final now = DateTime.now();
      final state = _load();
      final p = policy;
      if (!p.due(state, now, safeMoment: true)) return false;
      final shown = _ref.read(adServiceProvider).tryShowInterstitial(minGapSeconds: p.cooldown.inSeconds);
      if (!shown) return false;
      await _save(p.afterShown(state, now));
      return true;
    } catch (_) {
      return false;
    }
  }
}

final gpsAdTrackerProvider = Provider<GpsAdTracker>((ref) => GpsAdTracker(ref));
