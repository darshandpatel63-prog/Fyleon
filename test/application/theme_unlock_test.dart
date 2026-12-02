import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/ads_service.dart';
import 'package:tuviboo/application/theme_unlock_service.dart';
import 'package:tuviboo/core/contracts/ads_contracts.dart';
import 'package:tuviboo/data/in_memory/in_memory_ad_usage_store.dart';
import 'package:tuviboo/data/in_memory/in_memory_theme_store.dart';
import 'package:tuviboo/domain/themes/theme_catalog.dart';
import 'package:tuviboo/engines/ad_cap/ad_cap_engine.dart';
import 'package:tuviboo/engines/ad_cap/ads_config.dart';

import '../support/fake_ads.dart';

const int day = 24 * 60 * 60 * 1000;

const AdMember adult = AdMember(id: 'dad', plan: AdPlan.free, isMinor: false);
const AdMember kid = AdMember(id: 'kid', plan: AdPlan.free, isMinor: true);

void main() {
  late int now;
  late FakeAdsGateway gateway;
  late FakeAudience audience;
  late InMemoryThemeStore store;

  ThemeUnlockService build({String flag = 'test'}) {
    final ads = AdsService(
      config: AdsConfig.resolve(
        flag: flag,
        isReleaseBuild: false,
        platform: AdsPlatform.android,
      ),
      gateway: gateway,
      consent: FakeConsentGate(),
      usage: InMemoryAdUsageStore(),
      audience: audience,
      nowMs: () => now,
      sessionStartMs: 0,
    );
    return ThemeUnlockService(
      store: store,
      ads: ads,
      audience: audience,
      nowMs: () => now,
    );
  }

  ThemeStatus status(List<ThemeStatus> all, String id) =>
      all.firstWhere((s) => s.spec.id == id);

  setUp(() {
    now = 2 * day;
    gateway = FakeAdsGateway();
    audience = FakeAudience(<AdMember>[adult, kid]);
    store = InMemoryThemeStore();
  });

  group('what is locked', () {
    test('free themes are open, the four others need an ad', () async {
      final all = await build().statuses(memberId: 'dad');
      expect(status(all, 'tuvi').unlocked, isTrue);
      expect(status(all, 'leaf').unlocked, isTrue);
      for (final id in <String>['mango', 'ocean', 'lavender', 'rose']) {
        final s = status(all, id);
        expect(s.unlocked, isFalse, reason: id);
        expect(s.canWatchAd, isTrue, reason: id);
        expect(s.askGrownUp, isFalse, reason: id);
      }
    });

    test('a child sees "ask a grown-up", never an ad button', () async {
      final all = await build().statuses(memberId: 'kid');
      final mango = status(all, 'mango');
      expect(mango.canWatchAd, isFalse);
      expect(mango.askGrownUp, isTrue);
    });

    test('no ad ready = no ad button (but still locked)', () async {
      gateway.loaded.remove(AdFormat.rewarded);
      final mango = status(await build().statuses(memberId: 'dad'), 'mango');
      expect(mango.unlocked, isFalse);
      expect(mango.canWatchAd, isFalse);
    });

    test('ads off (Founders Beta) = every theme is open', () async {
      final all = await build(flag: 'off').statuses(memberId: 'dad');
      expect(all.every((s) => s.unlocked), isTrue);
      expect(all.any((s) => s.canWatchAd), isFalse);
    });

    test('desktop (no AdMob) = every theme is open', () async {
      gateway.supported = false;
      final all = await build().statuses(memberId: 'dad');
      expect(all.every((s) => s.unlocked), isTrue);
    });
  });

  group('unlock with a rewarded ad', () {
    test('earned reward opens the theme for 30 days and selects it', () async {
      final themes = build();
      final result =
          await themes.unlockWithAd(themeId: 'mango', memberId: 'dad');
      expect(result.outcome, ThemeUnlockOutcome.unlocked);
      expect(result.expiresAtMs, now + 30 * day);
      expect(gateway.showRewardedCalls, 1);
      final mango = status(await themes.statuses(memberId: 'kid'), 'mango');
      expect(mango.unlocked, isTrue); // family-wide: a child can use it
      expect(mango.daysLeft(now), 30);
      expect((await themes.activeTheme()).id, 'mango');
    });

    test('closing the ad early gives nothing', () async {
      gateway.rewardedOutcome = const RewardedOutcome(
        outcome: AdShowOutcome.shown,
      );
      final themes = build();
      final result =
          await themes.unlockWithAd(themeId: 'ocean', memberId: 'dad');
      expect(result.outcome, ThemeUnlockOutcome.notEarned);
      expect(
        status(await themes.statuses(memberId: 'dad'), 'ocean').unlocked,
        isFalse,
      );
    });

    test('ad not loaded: nothing happens, reason is returned', () async {
      gateway.loaded.remove(AdFormat.rewarded);
      final result = await build()
          .unlockWithAd(themeId: 'rose', memberId: 'dad');
      expect(result.outcome, ThemeUnlockOutcome.adNotAvailable);
      expect(result.deny, AdDenyReason.notLoaded);
      expect(gateway.showRewardedCalls, 0);
    });

    test('a child never reaches the SDK', () async {
      final result = await build()
          .unlockWithAd(themeId: 'mango', memberId: 'kid');
      expect(result.outcome, ThemeUnlockOutcome.askGrownUp);
      expect(gateway.totalCalls, 0);
    });

    test('free, unknown and ads-off cases show no ad', () async {
      final themes = build();
      expect(
        (await themes.unlockWithAd(themeId: 'leaf', memberId: 'dad')).outcome,
        ThemeUnlockOutcome.alreadyOpen,
      );
      expect(
        (await themes.unlockWithAd(themeId: 'zzz', memberId: 'dad')).outcome,
        ThemeUnlockOutcome.unknownTheme,
      );
      final off = build(flag: 'off');
      expect(
        (await off.unlockWithAd(themeId: 'rose', memberId: 'dad')).outcome,
        ThemeUnlockOutcome.alreadyOpen,
      );
      expect(gateway.totalCalls, 0);
    });

    test('watching again renews to a full 30 days and never stacks', () async {
      final themes = build();
      await themes.unlockWithAd(themeId: 'mango', memberId: 'dad');
      now += 3 * day;
      final again = await themes.unlockWithAd(themeId: 'mango', memberId: 'dad');
      expect(again.expiresAtMs, now + 30 * day);
      // Many ads in a row must never make the unlock longer than 30 days.
      for (var i = 0; i < 5; i++) {
        final r = await themes.unlockWithAd(themeId: 'mango', memberId: 'dad');
        expect(r.expiresAtMs, now + 30 * day);
      }
      final mango = status(await themes.statuses(memberId: 'dad'), 'mango');
      expect(mango.daysLeft(now), 30);
    });

    test('default duration is exactly 30 days, not 7 and not permanent', () {
      expect(ThemeUnlockService.unlockDays, 30);
      expect(ThemeUnlockService.defaultUnlockDurationMs, 30 * day);
    });
  });

  group('expiry and selection', () {
    test('after 30 days the theme locks and the app falls back to the default',
        () async {
      final themes = build();
      await themes.unlockWithAd(themeId: 'lavender', memberId: 'dad');
      expect((await themes.activeTheme()).id, 'lavender');
      now += 29 * day;
      expect((await themes.activeTheme()).id, 'lavender'); // still open
      now += 2 * day; // day 31
      expect((await themes.activeTheme()).id, ThemeCatalog.defaultId);
      expect(
        status(await themes.statuses(memberId: 'dad'), 'lavender').unlocked,
        isFalse,
      );
    });

    test('days left counts up to the last day', () async {
      final themes = build();
      await themes.unlockWithAd(themeId: 'rose', memberId: 'dad');
      now += 29 * day + day ~/ 2;
      final rose = status(await themes.statuses(memberId: 'dad'), 'rose');
      expect(rose.unlocked, isTrue);
      expect(rose.daysLeft(now), 1);
    });

    test('a locked theme cannot be selected, an open one can', () async {
      final themes = build();
      expect(await themes.select('mango'), isFalse);
      expect(await themes.select('leaf'), isTrue);
      expect((await themes.activeTheme()).id, 'leaf');
      expect(await themes.select('nope'), isFalse);
    });

    test('a saved but now-locked theme never breaks the screen', () async {
      await store.saveSelectedId('rose'); // e.g. data from before expiry
      expect((await build().activeTheme()).id, ThemeCatalog.defaultId);
      await store.saveSelectedId('garbage');
      expect((await build().activeTheme()).id, ThemeCatalog.defaultId);
    });
  });
}
