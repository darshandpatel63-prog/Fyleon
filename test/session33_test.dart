import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/capability/capability.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/editor/edit_logic.dart';

void main() {
  group('voice clean-up presets', () {
    test('ids are unique and "off" does nothing', () {
      expect(voiceFxPresets.map((p) => p.id).toSet().length, voiceFxPresets.length);
      expect(voiceFxPresetById('off').params, isEmpty);
      expect(voiceFxPresetById('nope').id, 'off');
      expect(voiceFxPresetById(null).id, 'off');
    });

    test('every real preset sets all the parts with sensible values', () {
      for (final p in voiceFxPresets.where((p) => p.id != 'off')) {
        final m = p.params;
        for (final k in ['hpHz', 'gateDb', 'gateRangeDb', 'speechEq', 'compThreshDb', 'compRatio', 'makeupDb']) {
          expect(m.containsKey(k), isTrue, reason: '${p.id} misses $k');
        }
        expect(m['hpHz'] as num, inInclusiveRange(60, 200), reason: p.id);
        expect(m['gateDb'] as num, inInclusiveRange(-60, -30), reason: p.id);
        expect(m['gateRangeDb'] as num, inInclusiveRange(-30, -6), reason: p.id);
        expect(m['compThreshDb'] as num, inInclusiveRange(-40, -10), reason: p.id);
        expect(m['compRatio'] as num, inInclusiveRange(1, 8), reason: p.id);
        expect(m['makeupDb'] as num, inInclusiveRange(0, 9), reason: p.id);
        expect(m['speechEq'], isA<bool>(), reason: p.id);
        expect(p.hint, isNotEmpty);
      }
    });

    test('the stronger the preset, the harder it works', () {
      num v(String id, String k) => voiceFxPresetById(id).params[k]! as num;
      expect(v('lecture', 'gateDb'), greaterThan(v('clean', 'gateDb'))); // closes the gate on louder noise
      expect(v('strong', 'gateDb'), greaterThan(v('lecture', 'gateDb')));
      expect(v('strong', 'compRatio'), greaterThan(v('clean', 'compRatio')));
      expect(v('strong', 'hpHz'), greaterThan(v('clean', 'hpHz')));
    });
  });

  group('enhance settings', () {
    test('default is off and sends nothing', () {
      const e = EnhanceSettings();
      expect(e.isOff, isTrue);
      expect(e.toMap(), isNull);
      expect(e.describe(), '');
    });

    test('preset only, hum only, both', () {
      expect(const EnhanceSettings(presetId: 'clean').toMap()!['hpHz'], 80);
      expect(const EnhanceSettings(presetId: 'clean').toMap()!.containsKey('humHz'), isFalse);
      expect(const EnhanceSettings(humHz: 50).toMap(), {'humHz': 50});
      final both = const EnhanceSettings(presetId: 'lecture', humHz: 60).toMap()!;
      expect(both['humHz'], 60);
      expect(both['gateDb'], -48);
      expect(const EnhanceSettings(presetId: 'clean', humHz: 50).describe(), 'Clean voice + 50 Hz hum removed');
      expect(const EnhanceSettings(humHz: 60).describe(), '60 Hz hum removed');
      expect(const EnhanceSettings(presetId: 'strong').describe(), 'Strong clean-up');
    });

    test('copyWith and labels', () {
      const e = EnhanceSettings();
      expect(e.copyWith(presetId: 'clean').presetId, 'clean');
      expect(e.copyWith(humHz: 50).humHz, 50);
      expect(e.copyWith(presetId: 'clean').humHz, 0);
      expect(humLabel(0), 'No hum filter');
      expect(humLabel(50), '50 Hz hum');
      expect(humChoices, [0, 50, 60]);
    });
  });

  group('ad after a saved export', () {
    test('every Nth saved result, never when switched off', () {
      bool due(int saved, {int every = 2, bool enabled = true}) => exportInterstitialDue(enabled: enabled, saved: saved, every: every);
      expect([for (var n = 0; n <= 6; n++) due(n)], [false, false, true, false, true, false, true]);
      expect(due(2, enabled: false), isFalse);
      expect(due(3, every: 0), isFalse);
      expect(due(1, every: 1), isTrue);
      expect(due(7, every: 1), isTrue);
    });

    test('remote settings keys', () {
      const d = RemoteSettings();
      expect(d.editorInterstitialEnabled, isTrue);
      expect(d.editorInterstitialEvery, 2);
      expect(d.editorInterstitialCooldownSeconds, 600);
      final r = RemoteSettings.fromJson({'ads': {'editorInterstitial': false, 'editorInterstitialEvery': 0, 'editorInterstitialCooldown': 30}});
      expect(r.editorInterstitialEnabled, isFalse);
      expect(r.editorInterstitialEvery, 1); // never below 1
      expect(r.editorInterstitialCooldownSeconds, 120); // never below 2 minutes
      final back = RemoteSettings.fromJson(const RemoteSettings(editorInterstitialEvery: 5, editorInterstitialCooldownSeconds: 900).toJson());
      expect(back.editorInterstitialEvery, 5);
      expect(back.editorInterstitialCooldownSeconds, 900);
    });
  });

  group('spatial sound (Android system feature)', () {
    test('feature state follows the detection', () {
      expect(featureStateFor(AudioFeature.spatial, DeviceTier.high), FeatureState.limited);
      expect(featureStateFor(AudioFeature.spatial, DeviceTier.high, spatialAvailable: true), FeatureState.full);
      expect(featureStateFor(AudioFeature.spatial, DeviceTier.high, spatialAvailable: false), FeatureState.unsupported);
      // other features do not care
      expect(featureStateFor(AudioFeature.equalizer, DeviceTier.low, spatialAvailable: false), FeatureState.full);
    });

    test('summary texts', () {
      final old = spatialSummary(const SpatialInfo());
      expect(old.state, FeatureState.unsupported);
      expect(old.text, contains('Android 12L'));
      final none = spatialSummary(const SpatialInfo(supported: true));
      expect(none.state, FeatureState.unsupported);
      expect(none.text, contains('compatible'));
      final on = spatialSummary(const SpatialInfo(supported: true, available: true, enabled: true, immersive: true));
      expect(on.state, FeatureState.full);
      expect(on.text, contains('immersive'));
      final off = spatialSummary(const SpatialInfo(supported: true, available: true));
      expect(off.state, FeatureState.full);
      expect(off.text, contains('switched off'));
      expect(off.text, contains('cannot switch Dolby'));
    });
  });

  test('native side: DSP engine, fx argument and spatial query exist', () {
    final kt = File('tool/templates/AudioEditor.kt').readAsStringSync();
    expect(kt, contains('private class VoiceFx'));
    expect(kt, contains('private class Biquad'));
    expect(kt, contains('fx: Map<String, Any?>?'));
    final main = File('tool/templates/MainActivity.kt').readAsStringSync();
    expect(main, contains('"spatialInfo"'));
    expect(main, contains('call.argument<Map<String, Any?>>("fx")'));
    expect(File('android/app/src/main/kotlin/com/fyleon/app/AudioEditor.kt').readAsStringSync(), kt);
    expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), main);
  });
}
