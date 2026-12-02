/// Themes and their rewarded-ad unlock (D-071).
///
/// Rules:
/// - Locked themes open for [unlockDurationMs] (30 days = "1 month", the
///   owner's decision D-074: not 7 days, not permanent) after an ADULT
///   watches one rewarded ad, and the unlock is for the whole family device:
///   children can use an unlocked theme but never see an ad button.
/// - Watching again while a theme is still open renews it to a full 30 days
///   from now. It never stacks, so the unlock can never become permanent.
/// - The ad is shown only from the user's own tap (unlockWithAd).
/// - No ads possible (ads switched off, e.g. Founders Beta, or a desktop where
///   AdMob does not run) = every theme is open. Nobody is locked out of a
///   reward they cannot earn.
/// - An expired theme falls back to the default, never to a broken screen.
library;

import '../core/contracts/ads_contracts.dart';
import '../domain/themes/theme_catalog.dart';
import '../engines/ad_cap/ad_cap_engine.dart';
import '../engines/ad_cap/ads_config.dart';
import 'ads_service.dart';
import 'service_error.dart';

enum ThemeUnlockOutcome {
  /// Ad watched and reward earned: the theme is open and selected.
  unlocked,

  /// The theme was already open (free, unlocked, or ads are off).
  alreadyOpen,

  /// A child asked: no ad is ever shown to a child.
  askGrownUp,

  /// No ad could be shown now (not ready, not allowed...). Try again later.
  adNotAvailable,

  /// The ad was shown but closed before the reward was earned.
  notEarned,

  unknownTheme,
}

final class ThemeUnlockResult {
  const ThemeUnlockResult(this.outcome, {this.expiresAtMs, this.deny});

  final ThemeUnlockOutcome outcome;
  final int? expiresAtMs;
  final AdDenyReason? deny;
}

final class ThemeStatus {
  const ThemeStatus({
    required this.spec,
    required this.unlocked,
    required this.expiresAtMs,
    required this.canWatchAd,
    required this.askGrownUp,
  });

  final ThemeSpec spec;
  final bool unlocked;

  /// When a temporary unlock ends; null for free / always-open themes.
  final int? expiresAtMs;

  /// Locked, the member is an adult, and a rewarded ad is loaded right now.
  final bool canWatchAd;

  /// Locked and the member is a child: show "ask a grown-up", no ad button.
  final bool askGrownUp;

  /// Whole days left on a temporary unlock (at least 1 while unlocked).
  int daysLeft(int nowMs) {
    final end = expiresAtMs;
    if (end == null || end <= nowMs) {
      return 0;
    }
    return ((end - nowMs) / Duration.millisecondsPerDay).ceil();
  }
}

final class ThemeUnlockService {
  ThemeUnlockService({
    required this.store,
    required this.ads,
    required this.audience,
    required this.nowMs,
    this.unlockDurationMs = defaultUnlockDurationMs,
  });

  /// "1 month" is a fixed 30 days (calendar months differ in length).
  static const int unlockDays = 30;
  static const int defaultUnlockDurationMs =
      unlockDays * Duration.millisecondsPerDay;

  final ThemeStore store;
  final AdsService ads;
  final AdAudience audience;
  final NowMs nowMs;
  final int unlockDurationMs;

  /// Locks only exist while a rewarded ad could really be shown.
  bool get locksActive =>
      ads.config.mode != AdsMode.off && ads.gateway.isPlatformSupported;

  Future<List<ThemeStatus>> statuses({required String memberId}) async {
    final now = nowMs();
    final expiries = await store.unlockExpiries();
    final minor = await _isMinor(memberId);
    final adReady = ads.isReady(AdFormat.rewarded);
    return <ThemeStatus>[
      for (final spec in ThemeCatalog.all)
        _status(spec, now, expiries[spec.id], minor, adReady),
    ];
  }

  ThemeStatus _status(
    ThemeSpec spec,
    int now,
    int? expiry,
    bool minor,
    bool adReady,
  ) {
    final open = spec.free || !locksActive;
    final unlocked = open || (expiry != null && expiry > now);
    return ThemeStatus(
      spec: spec,
      unlocked: unlocked,
      expiresAtMs: open ? null : expiry,
      canWatchAd: !unlocked && !minor && adReady,
      askGrownUp: !unlocked && minor,
    );
  }

  /// The theme to paint with now (expired or unknown = the default).
  Future<ThemeSpec> activeTheme() async {
    final saved = await store.selectedId();
    if (saved == null) {
      return ThemeCatalog.byId(ThemeCatalog.defaultId);
    }
    final spec = ThemeCatalog.byId(saved);
    final status = (await statuses(memberId: '')).firstWhere(
      (s) => s.spec.id == spec.id,
    );
    return status.unlocked ? spec : ThemeCatalog.byId(ThemeCatalog.defaultId);
  }

  /// Selects an open theme. A locked one is refused (`false`).
  Future<bool> select(String themeId) async {
    if (!ThemeCatalog.isKnown(themeId)) {
      return false;
    }
    final status = (await statuses(memberId: '')).firstWhere(
      (s) => s.spec.id == themeId,
    );
    if (!status.unlocked) {
      return false;
    }
    await store.saveSelectedId(themeId);
    return true;
  }

  /// The ONE place a rewarded ad is shown for a theme. Call it only from the
  /// user's own "watch an ad" tap.
  Future<ThemeUnlockResult> unlockWithAd({
    required String themeId,
    required String memberId,
  }) async {
    if (!ThemeCatalog.isKnown(themeId)) {
      return const ThemeUnlockResult(ThemeUnlockOutcome.unknownTheme);
    }
    final spec = ThemeCatalog.byId(themeId);
    final now = nowMs();
    if (spec.free || !locksActive) {
      return const ThemeUnlockResult(ThemeUnlockOutcome.alreadyOpen);
    }
    if (await _isMinor(memberId)) {
      return const ThemeUnlockResult(ThemeUnlockOutcome.askGrownUp);
    }
    final shown = await ads.showRewarded(
      adContext: AdContext.normal,
      memberId: memberId,
    );
    if (!shown.shown) {
      return ThemeUnlockResult(
        ThemeUnlockOutcome.adNotAvailable,
        deny: shown.deny,
      );
    }
    if (!shown.rewardEarned) {
      return const ThemeUnlockResult(ThemeUnlockOutcome.notEarned);
    }
    // Renew from now, never stack on the old end date (not permanent).
    final expiresAt = now + unlockDurationMs;
    await store.saveUnlockExpiry(themeId, expiresAt);
    await store.saveSelectedId(themeId);
    return ThemeUnlockResult(
      ThemeUnlockOutcome.unlocked,
      expiresAtMs: expiresAt,
    );
  }

  Future<bool> _isMinor(String memberId) async {
    for (final member in await audience.members()) {
      if (member.id == memberId) {
        return member.isMinor;
      }
    }
    // Unknown member (or "" for system checks): treat as NOT able to watch.
    return memberId.isNotEmpty;
  }
}
