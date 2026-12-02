import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/ads_service.dart';
import 'package:tuviboo/core/contracts/ads_contracts.dart';
import 'package:tuviboo/data/in_memory/in_memory_ad_usage_store.dart';
import 'package:tuviboo/engines/ad_cap/ad_cap_engine.dart';
import 'package:tuviboo/engines/ad_cap/ads_config.dart';

import '../support/fake_ads.dart';

const int minute = 60 * 1000;
const int day = 24 * 60 * minute;

const AdMember adult = AdMember(id: 'dad', plan: AdPlan.free, isMinor: false);
const AdMember kid = AdMember(id: 'kid', plan: AdPlan.free, isMinor: true);

void main() {
  late int now;
  late FakeAdsGateway gateway;
  late FakeConsentGate consent;
  late InMemoryAdUsageStore usage;
  late FakeAudience audience;
  late RecordingAdLogger logger;

  AdsService build({
    AdsConfig? config,
    AdCapEngine capEngine = const AdCapEngine(),
  }) =>
      AdsService(
        config: config ?? AdsConfig.resolve(
          flag: 'test',
          isReleaseBuild: false,
          platform: AdsPlatform.android,
        ),
        gateway: gateway,
        consent: consent,
        usage: usage,
        audience: audience,
        nowMs: () => now,
        capEngine: capEngine,
        logger: logger,
        sessionStartMs: 0,
      );

  setUp(() async {
    now = 2 * day + 10 * minute; // past session + install grace
    gateway = FakeAdsGateway();
    consent = FakeConsentGate();
    usage = InMemoryAdUsageStore();
    await usage.installedAtMs(0); // installed 2 days ago
    audience = FakeAudience(<AdMember>[adult, kid]);
    logger = RecordingAdLogger();
  });

  group('minors', () {
    test('cause zero SDK, consent and request calls, ever', () async {
      final ads = build();
      expect(
        await ads.check(
          slot: AdSlot.banner,
          adContext: AdContext.normal,
          memberId: 'kid',
        ),
        AdDenyReason.childAccount,
      );
      expect(
        (await ads.showInterstitial(adContext: AdContext.naturalPause, memberId: 'kid'))
            .deny,
        AdDenyReason.childAccount,
      );
      expect(
        (await ads.showRewarded(adContext: AdContext.normal, memberId: 'kid'))
            .deny,
        AdDenyReason.childAccount,
      );
      expect(
        await ads.prepareBanner(adContext: AdContext.normal, memberId: 'kid'),
        AdDenyReason.childAccount,
      );
      await ads.warmUp(memberId: 'kid');
      await ads.prepareConsent(memberId: 'kid');
      expect(gateway.totalCalls, 0);
      expect(consent.canRequestCalls, 0);
      expect(consent.formCalls, 0);
    });
  });

  group('eligible adult', () {
    test('interstitial is shown, counted, and the next one is preloaded',
        () async {
      final ads = build();
      final result = await ads.showInterstitial(adContext: AdContext.naturalPause,
        memberId: 'dad',
      );
      await ads.settle();
      expect(result.shown, isTrue);
      expect(gateway.initCalls, 1);
      expect(gateway.showInterstitialCalls, 1);
      expect(await usage.shownTimes(AdFormat.interstitial, memberId: 'dad'), <int>[now]);
      expect(gateway.preloadInterstitialCalls, 1);
      expect(gateway.preloadRewardedCalls, 0);
    });

    test('the SDK starts only once for many requests', () async {
      final ads = build();
      for (var i = 0; i < 3; i++) {
        await ads.showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      }
      expect(gateway.initCalls, 1);
    });

    test('request profile is passed to the SDK (rating PG by default)',
        () async {
      await build().prepareBanner(
        adContext: AdContext.normal,
        memberId: 'dad',
      );
      expect(gateway.lastProfile!.maxContentRating, AdContentRating.pg);
    });

    test('banner prepare returns none and exposes the test banner id',
        () async {
      final ads = build();
      expect(
        await ads.prepareBanner(adContext: AdContext.normal, memberId: 'dad'),
        AdDenyReason.none,
      );
      expect(ads.bannerUnitId, AdTestIds.android.banner);
    });

    test('warmUp starts the SDK and preloads every full-screen format',
        () async {
      final ads = build();
      await ads.warmUp(memberId: 'dad');
      expect(gateway.initCalls, 1);
      expect(gateway.preloadInterstitialCalls, 1);
      expect(gateway.preloadRewardedCalls, 1);
      expect(gateway.preloadRewardedInterstitialCalls, 1);
      expect(gateway.preloadAppOpenCalls, 1);
      expect(gateway.preloadedUnitIds, <String>[
        AdTestIds.android.interstitial,
        AdTestIds.android.rewarded,
        AdTestIds.android.rewardedInterstitial,
        AdTestIds.android.appOpen,
      ]);
    });

    test('consent form is offered to an adult only', () async {
      final ads = build();
      await ads.prepareConsent(memberId: 'dad');
      expect(consent.formCalls, 1);
    });
  });

  group('denials make no SDK call', () {
    test('mode off', () async {
      final ads = build(
        config: AdsConfig.resolve(
          flag: 'off',
          isReleaseBuild: false,
          platform: AdsPlatform.android,
        ),
      );
      final result = await ads.showInterstitial(adContext: AdContext.naturalPause,
        memberId: 'dad',
      );
      await ads.warmUp(memberId: 'dad');
      await ads.prepareConsent(memberId: 'dad');
      expect(result.deny, AdDenyReason.adsDisabled);
      expect(gateway.totalCalls, 0);
      expect(consent.canRequestCalls, 0);
      expect(consent.formCalls, 0);
      expect(ads.bannerUnitId, isNull);
    });

    test('first 3 minutes of a session', () async {
      now = 2 * minute;
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      expect(result.deny, AdDenyReason.sessionTooYoung);
      expect(gateway.totalCalls, 0);
    });

    test('sensitive screens (call, composing, SOS, map...)', () async {
      final ads = build();
      for (final context in <AdContext>[
        AdContext.call,
        AdContext.composing,
        AdContext.sos,
        AdContext.map,
        AdContext.parentalControls,
        AdContext.securitySettings,
      ]) {
        final result =
            await ads.showInterstitial(adContext: context, memberId: 'dad');
        expect(result.deny, AdDenyReason.sensitiveContext, reason: '$context');
      }
      expect(gateway.totalCalls, 0);
    });

    test('unknown member', () async {
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'ghost');
      expect(result.deny, AdDenyReason.unknownMember);
      expect(gateway.totalCalls, 0);
    });

    test('ProMax plan has no ads', () async {
      audience.list = <AdMember>[
        const AdMember(id: 'dad', plan: AdPlan.promax, isMinor: false),
      ];
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      expect(result.deny, AdDenyReason.planNoAds);
      expect(gateway.totalCalls, 0);
    });

    test('native feed ads need spacing between them', () async {
      final ads = build();
      expect(
        await ads.check(
          slot: AdSlot.nativeFeed,
          adContext: AdContext.normal,
          memberId: 'dad',
          itemsSinceLastNativeAd: 1,
        ),
        AdDenyReason.feedSpacing,
      );
      expect(
        await ads.check(
          slot: AdSlot.nativeFeed,
          adContext: AdContext.normal,
          memberId: 'dad',
          itemsSinceLastNativeAd: 20,
        ),
        AdDenyReason.none,
      );
      // The feed helper places one native ad after every 10 items: allowed.
      expect(
        await ads.check(
          slot: AdSlot.nativeFeed,
          adContext: AdContext.normal,
          memberId: 'dad',
          itemsSinceLastNativeAd: 10,
        ),
        AdDenyReason.none,
      );
      expect(ads.nativeUnitId, AdTestIds.android.native);
    });

    test('unsupported platform (desktop) is refused before asking consent',
        () async {
      gateway.supported = false;
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      expect(result.deny, AdDenyReason.platformUnsupported);
      expect(consent.canRequestCalls, 0);
      expect(gateway.totalCalls, 0);
    });
  });

  group('consent (fail closed)', () {
    test('no consent = no init, no request', () async {
      consent.allowed = false;
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      expect(result.deny, AdDenyReason.consentRequired);
      expect(gateway.totalCalls, 0);
    });

    test('consent check that throws = no ads', () async {
      consent.throws = true;
      final result = await build()
          .showInterstitial(adContext: AdContext.naturalPause, memberId: 'dad');
      expect(result.deny, AdDenyReason.consentRequired);
      expect(gateway.totalCalls, 0);
    });
  });
}
