// Session 16 (video v3): replay-button fix, A-B repeat, quick tools, auto PiP setting, video exit ad rule,
// "Open as preview" rule, battery saver rule, new remote ad keys.
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/perf/power_manager.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/ads/ad_service.dart';
import 'package:fyleon/features/preview/preview_prefs.dart';
import 'package:fyleon/features/video/video_models.dart';
import 'package:fyleon/features/video/video_tools.dart';

void main() {
  group('replay button (owner bug: stayed next to the pause button)', () {
    const dur = Duration(seconds: 29);
    test('stays only at the very end', () {
      expect(replayStillShown(dur, dur), isTrue);
      expect(replayStillShown(dur - const Duration(milliseconds: 300), dur), isTrue);
    });
    test('dragging / skipping back leaves the ended state', () {
      expect(replayStillShown(const Duration(seconds: 18), dur), isFalse);
      expect(replayStillShown(Duration.zero, dur), isFalse);
      expect(replayStillShown(dur - const Duration(seconds: 1), dur), isFalse);
    });
    test('unknown duration never keeps it', () {
      expect(replayStillShown(Duration.zero, Duration.zero), isFalse);
    });
  });

  group('A-B repeat', () {
    test('tap A, tap B, then off', () {
      var ab = const AbLoop();
      ab = ab.tap(const Duration(seconds: 10));
      expect(ab.a, const Duration(seconds: 10));
      expect(ab.active, isFalse);
      ab = ab.tap(const Duration(seconds: 20));
      expect(ab.active, isTrue);
      expect(ab.jumpFor(const Duration(seconds: 15)), isNull);
      expect(ab.jumpFor(const Duration(seconds: 20)), const Duration(seconds: 10));
      ab = ab.tap(const Duration(seconds: 30));
      expect(ab.a, isNull);
      expect(ab.b, isNull);
    });
    test('B before A swaps, too short is ignored', () {
      var ab = const AbLoop().tap(const Duration(seconds: 40));
      expect(ab.tap(const Duration(milliseconds: 40200)).b, isNull); // 0.2 s later = ignored
      ab = ab.tap(const Duration(seconds: 5));
      expect(ab.a, const Duration(seconds: 5));
      expect(ab.b, const Duration(seconds: 40));
    });
  });

  group('quick tools', () {
    test('every id has a tool and the default row is valid', () {
      for (final id in allVideoToolIds) {
        expect(VideoTool.byId(id), isNotNull, reason: id);
      }
      expect(VideoTool.values.length, allVideoToolIds.length);
      expect(cleanToolIds(defaultVideoTools), defaultVideoTools);
    });
    test('unknown ids and duplicates are dropped, order kept', () {
      expect(cleanToolIds(['mute', 'nope', 'fx', 'mute']), ['mute', 'fx']);
      expect(toolsFromIds(['night', 'ab']).map((t) => t.id), ['night', 'ab']);
    });
  });

  group('video settings v3', () {
    test('defaults: auto pop-up on, quick row on', () {
      const s = VideoSettings();
      expect(s.autoPip, isTrue);
      expect(s.quickBar, isTrue);
      expect(s.tools, defaultVideoTools);
    });
    test('JSON round trip and old settings without the new keys', () {
      final s = const VideoSettings().copyWith(autoPip: false, quickBar: false, tools: ['shot', 'mute']);
      final back = VideoSettings.fromJson(s.toJson());
      expect(back.autoPip, isFalse);
      expect(back.quickBar, isFalse);
      expect(back.tools, ['shot', 'mute']);
      final old = VideoSettings.fromJson({'skip': 15});
      expect(old.autoPip, isTrue);
      expect(old.tools, defaultVideoTools);
      expect(VideoSettings.fromJson({'tools': ['x', 'mute', 3]}).tools, ['mute']);
    });
  });

  group('video exit interstitial (MX style)', () {
    final now = DateTime(2026, 11, 27, 10);
    bool due({bool enabled = true, int closes = 2, int every = 2, int watched = 60, DateTime? last}) => AdService.videoAdDue(
          enabled: enabled,
          closes: closes,
          every: every,
          watched: Duration(seconds: watched),
          minWatchSeconds: 30,
          lastAd: last,
          now: now,
          minGapSeconds: 180,
        );
    test('shown on every Nth exit after a real watch', () {
      expect(due(), isTrue);
      expect(due(closes: 3), isFalse);
      expect(due(every: 1, closes: 3), isTrue);
    });
    test('never after a quick peek, when off, or too soon after the last ad', () {
      expect(due(watched: 10), isFalse);
      expect(due(enabled: false), isFalse);
      expect(due(last: now.subtract(const Duration(seconds: 60))), isFalse);
      expect(due(last: now.subtract(const Duration(minutes: 5))), isTrue);
    });
    test('remote keys with safe minimums', () {
      final r = RemoteSettings.fromJson({
        'ads': {'videoInterstitial': false, 'videoInterstitialEvery': 3, 'videoInterstitialMinWatch': 45, 'videoInterstitialMinGap': 10},
      });
      expect(r.videoInterstitialEnabled, isFalse);
      expect(r.videoInterstitialEveryNCloses, 3);
      expect(r.videoInterstitialMinWatchSeconds, 45);
      expect(r.videoInterstitialMinGapSeconds, 60); // never below 60 s
      const d = RemoteSettings();
      expect(d.videoInterstitialEnabled, isTrue);
      expect(d.videoInterstitialEveryNCloses, 2);
      final back = RemoteSettings.fromJson(RemoteSettings.fromJson({'ads': {'videoInterstitialEvery': 4}}).toJson());
      expect(back.videoInterstitialEveryNCloses, 4);
    });
  });

  group('open as preview', () {
    test('types and extensions', () {
      expect(previewTypeOf('HTML')?.id, 'html');
      expect(previewTypeOf('htm')?.id, 'html');
      expect(previewTypeOf('svg')?.id, 'svg');
      expect(previewTypeOf('markdown')?.id, 'md');
      expect(previewTypeOf('dart'), isNull);
    });
    test('default = code first; per type switch', () {
      expect(opensAsPreview('html', const {}), isFalse);
      expect(opensAsPreview('svg', const {'svg'}), isTrue);
      expect(opensAsPreview('html', const {'svg'}), isFalse);
      expect(opensAsPreview('txt', const {'html', 'svg', 'md'}), isFalse);
    });
  });

  group('battery saver', () {
    test('auto follows the phone, on / off are fixed', () {
      expect(PowerManager.liteFor('auto', false), isFalse);
      expect(PowerManager.liteFor('auto', true), isTrue);
      expect(PowerManager.liteFor('on', false), isTrue);
      expect(PowerManager.liteFor('off', true), isFalse);
    });
  });
}
