import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/prefs.dart';
import 'gps_models.dart';
import 'gps_policy.dart';

/// The stamp design you use now. Saved on the phone, never sent anywhere.
class StampSettingsNotifier extends Notifier<StampSettings> {
  static const _key = 'gps_stamp_v1';

  @override
  StampSettings build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw != null) {
      try {
        return StampSettings.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
      } catch (_) {}
    }
    return const StampSettings();
  }

  /// [save] = false while a finger is still dragging (no disk write on every frame); call [commit] at the end.
  void update(StampSettings s, {bool save = true}) {
    state = s;
    if (save) commit();
  }

  Future<void> commit() => ref.read(sharedPrefsProvider).setString(_key, jsonEncode(state.toJson()));

  /// "Reset to default layout": bottom, reference design. Your own texts stay.
  void reset() => update(state.resetLayout());
}

final stampSettingsProvider = NotifierProvider<StampSettingsNotifier, StampSettings>(StampSettingsNotifier.new);

/// Named stamp designs ("templates"). They hold the design only: never a place or a time of an older photo.
class StampTemplatesNotifier extends Notifier<List<StampTemplate>> {
  static const _key = 'gps_templates_v1';

  @override
  List<StampTemplate> build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        return list.map(StampTemplate.fromJson).whereType<StampTemplate>().toList();
      } catch (_) {}
    }
    return const [];
  }

  Future<void> _write() => ref.read(sharedPrefsProvider).setString(_key, jsonEncode([for (final t in state) t.toJson()]));

  Future<void> save(String name, StampSettings s) async {
    final n = name.trim();
    if (n.isEmpty) return;
    state = [
      for (final t in state)
        if (t.name != n) t,
      StampTemplate(n, s),
    ];
    await _write();
  }

  Future<void> remove(String name) async {
    state = [
      for (final t in state)
        if (t.name != name) t,
    ];
    await _write();
  }
}

final stampTemplatesProvider = NotifierProvider<StampTemplatesNotifier, List<StampTemplate>>(StampTemplatesNotifier.new);

/// Camera preferences (quality, aspect, grid, saving options...).
class GpsPrefsNotifier extends Notifier<GpsCamPrefs> {
  static const _key = 'gps_cam_prefs_v1';

  @override
  GpsCamPrefs build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw != null) {
      try {
        return GpsCamPrefs.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
      } catch (_) {}
    }
    return const GpsCamPrefs();
  }

  Future<void> update(GpsCamPrefs p) async {
    state = p;
    await ref.read(sharedPrefsProvider).setString(_key, jsonEncode(p.toJson()));
  }
}

final gpsPrefsProvider = NotifierProvider<GpsPrefsNotifier, GpsCamPrefs>(GpsPrefsNotifier.new);

/// Expiry time (epoch ms) of the one-hour logo-free period. It is saved, so closing and opening Fyleon does not restart the hour.
class LogoUnlockNotifier extends Notifier<int?> {
  static const _key = 'gps_logo_until_v1';

  @override
  int? build() => ref.read(sharedPrefsProvider).getInt(_key);

  bool isActive([DateTime? now]) => LogoUnlock.isActive(state, now ?? DateTime.now());

  Duration remaining([DateTime? now]) => LogoUnlock.remaining(state, now ?? DateTime.now());

  /// Call ONLY when the ad SDK confirmed the reward.
  Future<void> grant([DateTime? now]) async {
    final next = LogoUnlock.afterAd(earned: true, current: state, now: now ?? DateTime.now());
    state = next;
    if (next != null) await ref.read(sharedPrefsProvider).setInt(_key, next);
  }
}

final logoUnlockProvider = NotifierProvider<LogoUnlockNotifier, int?>(LogoUnlockNotifier.new);
