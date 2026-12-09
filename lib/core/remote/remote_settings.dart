import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/prefs.dart';

/// Values that can be changed remotely (GitHub-hosted JSON now,
/// Firebase Remote Config later) without a store update.
class RemoteSettings {
  const RemoteSettings({
    this.bannerEnabled = true,
    this.interstitialEnabled = true,
    this.rewardedEnabled = true,
    this.nativeEnabled = true,
    this.nativeEveryNItems = 6,
    this.nativeMaxPerList = 6,
    this.dashNativeEveryNItems = 3,
    this.interstitialEveryNFileCloses = 4,
    this.interstitialMinGapSeconds = 180,
    this.premiumThemeUnlockHours = 24,
    this.videoInterstitialEnabled = true,
    this.videoInterstitialEveryNCloses = 2,
    this.videoInterstitialMinWatchSeconds = 30,
    this.videoInterstitialMinGapSeconds = 180,
    this.viewerBannerEnabled = true,
    this.gpsBannerEnabled = true,
    this.gpsInterstitialEnabled = true,
    this.gpsInterstitialEvery = 3,
    this.gpsInterstitialCooldownSeconds = 600,
    this.gpsMapEnabled = true,
    this.gpsWeatherEnabled = false,
    this.gpsTileUrl = '',
    this.musicBannerEnabled = true,
    this.musicNativeSlots = 1,
    this.musicListNativeEnabled = true,
    this.editorInterstitialEnabled = true,
    this.editorInterstitialEvery = 2,
    this.editorInterstitialCooldownSeconds = 600,
    this.musicCenterNativeEnabled = false,
  });

  final bool bannerEnabled;
  final bool interstitialEnabled;
  final bool rewardedEnabled;
  final bool nativeEnabled;
  final int nativeEveryNItems;
  final int nativeMaxPerList;

  /// Dash (file sharing) screens: a native ad after every N files.
  final int dashNativeEveryNItems;
  final int interstitialEveryNFileCloses;
  final int interstitialMinGapSeconds;
  final int premiumThemeUnlockHours;

  /// MX-Player style: an interstitial when the user LEAVES the video player (never before or during a video).
  final bool videoInterstitialEnabled;

  /// Show it on every Nth video exit (default 2 = every second exit).
  final int videoInterstitialEveryNCloses;

  /// Only when the video was watched at least this long (a quick peek never gets an ad).
  final int videoInterstitialMinWatchSeconds;

  /// At least this many seconds between two full-screen ads (shared with the file-close interstitial).
  final int videoInterstitialMinGapSeconds;

  /// Session 18: small banner at the bottom of the NEW format viewers that are lists / tables / info screens
  /// (Inspector, CSV, JSON/XML tree, contacts, calendar, mail, fonts, subtitles, certificates, notebooks, ODF/RTF text).
  /// Never on full-screen readers (comics, pictures, 3D, PDF, EPUB, video).
  final bool viewerBannerEnabled;

  /// Session 20 (GPS Camera): the banner at the bottom of the camera screens.
  final bool gpsBannerEnabled;

  /// GPS Camera full-screen ad: one after this many openings OR saved photos (whichever comes first), at a safe moment only.
  final bool gpsInterstitialEnabled;
  final int gpsInterstitialEvery;

  /// Minimum time between two GPS Camera full-screen ads.
  final int gpsInterstitialCooldownSeconds;

  /// Map picture in the stamp (OpenStreetMap tiles) and weather (off by default: see GpsConfig.weatherUrl).
  final bool gpsMapEnabled;
  final bool gpsWeatherEnabled;

  /// Empty = the default tile server of GpsConfig.
  final String gpsTileUrl;

  /// Session 25 (Music): banner at the bottom of the music screens (library, player).
  final bool musicBannerEnabled;

  /// Large native ad areas on the player screen: 0 = none, 1 = one (default), 2 = two. More is never allowed
  /// (blueprint 4.8: the screen must not become more advertisement than player). A short screen shows fewer.
  final int musicNativeSlots;

  /// Small native ads between songs in the music library list.
  final bool musicListNativeEnabled;

  /// Session 33: full-screen ad after a SAVED audio edit / merge, only when the owner leaves the result screen
  /// (never while saving, never before the file exists). Every Nth saved result, with a cooldown.
  final bool editorInterstitialEnabled;
  final int editorInterstitialEvery;
  final int editorInterstitialCooldownSeconds;

  /// Session 36: a large native ad in the centre tile of the music player (OFF by default; it replaces the cover while loaded).
  final bool musicCenterNativeEnabled;

  factory RemoteSettings.fromJson(Map<String, dynamic> j) {
    final ads = (j['ads'] as Map?)?.cast<String, dynamic>() ?? {};
    final themes = (j['themes'] as Map?)?.cast<String, dynamic>() ?? {};
    final gps = (j['gps'] as Map?)?.cast<String, dynamic>() ?? {};
    bool b(Object? v, bool d) => v is bool ? v : d;
    int i(Object? v, int d, int min) =>
        v is num ? v.toInt().clamp(min, 100000) : d;
    return RemoteSettings(
      bannerEnabled: b(ads['banner'], true),
      interstitialEnabled: b(ads['interstitial'], true),
      rewardedEnabled: b(ads['rewarded'], true),
      nativeEnabled: b(ads['native'], true),
      nativeEveryNItems: i(ads['nativeEvery'], 6, 3),
      nativeMaxPerList: i(ads['nativeMax'], 6, 1),
      dashNativeEveryNItems: i(ads['dashNativeEvery'], 3, 2),
      interstitialEveryNFileCloses:
          i(ads['interstitialEveryNFileCloses'], 4, 2),
      interstitialMinGapSeconds: i(ads['interstitialMinGapSeconds'], 180, 60),
      premiumThemeUnlockHours: i(themes['premiumUnlockHours'], 24, 1),
      videoInterstitialEnabled: b(ads['videoInterstitial'], true),
      videoInterstitialEveryNCloses: i(ads['videoInterstitialEvery'], 2, 1),
      videoInterstitialMinWatchSeconds: i(ads['videoInterstitialMinWatch'], 30, 0),
      videoInterstitialMinGapSeconds: i(ads['videoInterstitialMinGap'], 180, 60),
      viewerBannerEnabled: b(ads['viewerBanner'], true),
      gpsBannerEnabled: b(ads['gpsBanner'], true),
      gpsInterstitialEnabled: b(ads['gpsInterstitial'], true),
      gpsInterstitialEvery: i(ads['gpsInterstitialEvery'], 3, 2),
      gpsInterstitialCooldownSeconds: i(ads['gpsInterstitialCooldown'], 600, 120),
      gpsMapEnabled: b(gps['map'], true),
      gpsWeatherEnabled: b(gps['weather'], false),
      musicBannerEnabled: b(ads['musicBanner'], true),
      musicNativeSlots: (ads['musicNativeSlots'] is num ? (ads['musicNativeSlots'] as num).toInt() : 1).clamp(0, 2),
      musicListNativeEnabled: b(ads['musicListNative'], true),
      editorInterstitialEnabled: b(ads['editorInterstitial'], true),
      editorInterstitialEvery: i(ads['editorInterstitialEvery'], 2, 1),
      editorInterstitialCooldownSeconds: i(ads['editorInterstitialCooldown'], 600, 120),
      musicCenterNativeEnabled: b(ads['musicCenterNative'], false),
      gpsTileUrl: gps['tileUrl'] is String && (gps['tileUrl'] as String).startsWith('https://') ? gps['tileUrl'] as String : '',
    );
  }

  Map<String, dynamic> toJson() => {
        'ads': {
          'banner': bannerEnabled,
          'interstitial': interstitialEnabled,
          'rewarded': rewardedEnabled,
          'native': nativeEnabled,
          'nativeEvery': nativeEveryNItems,
          'nativeMax': nativeMaxPerList,
          'dashNativeEvery': dashNativeEveryNItems,
          'interstitialEveryNFileCloses': interstitialEveryNFileCloses,
          'interstitialMinGapSeconds': interstitialMinGapSeconds,
          'videoInterstitial': videoInterstitialEnabled,
          'videoInterstitialEvery': videoInterstitialEveryNCloses,
          'videoInterstitialMinWatch': videoInterstitialMinWatchSeconds,
          'videoInterstitialMinGap': videoInterstitialMinGapSeconds,
          'viewerBanner': viewerBannerEnabled,
          'gpsBanner': gpsBannerEnabled,
          'gpsInterstitial': gpsInterstitialEnabled,
          'gpsInterstitialEvery': gpsInterstitialEvery,
          'gpsInterstitialCooldown': gpsInterstitialCooldownSeconds,
          'musicBanner': musicBannerEnabled,
          'musicNativeSlots': musicNativeSlots,
          'musicListNative': musicListNativeEnabled,
          'editorInterstitial': editorInterstitialEnabled,
          'editorInterstitialEvery': editorInterstitialEvery,
          'editorInterstitialCooldown': editorInterstitialCooldownSeconds,
          'musicCenterNative': musicCenterNativeEnabled,
        },
        'gps': {'map': gpsMapEnabled, 'weather': gpsWeatherEnabled, 'tileUrl': gpsTileUrl},
        'themes': {'premiumUnlockHours': premiumThemeUnlockHours},
      };
}

class RemoteSettingsNotifier extends Notifier<RemoteSettings> {
  static const _key = 'remote_settings_v1';

  @override
  RemoteSettings build() {
    final raw = ref.read(sharedPrefsProvider).getString(_key);
    if (raw != null) {
      try {
        return RemoteSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    return const RemoteSettings();
  }

  /// Never throws. Uses cached/default values when offline.
  Future<void> refresh() async {
    final url = ref.read(appConfigProvider).remoteConfigUrl;
    if (url.isEmpty) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return;
      final body = await res.transform(utf8.decoder).join();
      final map = jsonDecode(body) as Map<String, dynamic>;
      final next = RemoteSettings.fromJson(map);
      state = next;
      await ref
          .read(sharedPrefsProvider)
          .setString(_key, jsonEncode(next.toJson()));
    } catch (_) {
      // keep cached values
    } finally {
      client.close();
    }
  }
}

final remoteSettingsProvider =
    NotifierProvider<RemoteSettingsNotifier, RemoteSettings>(
  RemoteSettingsNotifier.new,
);
