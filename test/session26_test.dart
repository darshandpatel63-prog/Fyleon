import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/capability/capability.dart';
import 'package:fyleon/features/music/eq_logic.dart';

void main() {
  group('capability contract', () {
    test('device tier', () {
      expect(const DeviceFacts().tier, DeviceTier.mid); // unknown stays mid, never guessed
      expect(const DeviceFacts(lowRam: true, ramMb: 8000, cores: 8, sdk: 34).tier, DeviceTier.low);
      expect(const DeviceFacts(ramMb: 2000, cores: 8, sdk: 34).tier, DeviceTier.low);
      expect(const DeviceFacts(ramMb: 8000, cores: 2, sdk: 34).tier, DeviceTier.low);
      expect(const DeviceFacts(ramMb: 8000, cores: 8, sdk: 26).tier, DeviceTier.low);
      expect(const DeviceFacts(ramMb: 4000, cores: 8, sdk: 33).tier, DeviceTier.mid);
      expect(const DeviceFacts(ramMb: 8000, cores: 8, sdk: 34).tier, DeviceTier.high);
    });

    test('facts from the native map', () {
      final f = DeviceFacts.fromMap({'ramMb': 5800, 'lowRam': false, 'sdk': 34, 'cores': 8});
      expect(f.ramMb, 5800);
      expect(f.sdk, 34);
      expect(f.cores, 8);
      expect(f.lowRam, isFalse);
      expect(DeviceFacts.fromMap({'ramMb': -5}).ramMb, 0);
    });

    test('feature states and messages', () {
      expect(featureStateFor(AudioFeature.equalizer, DeviceTier.low), FeatureState.full);
      expect(featureStateFor(AudioFeature.recorderStudio, DeviceTier.low), FeatureState.limited);
      expect(featureStateFor(AudioFeature.recorderStudio, DeviceTier.high), FeatureState.full);
      expect(featureStateFor(AudioFeature.enhancement, DeviceTier.mid), FeatureState.full);
      expect(featureStateFor(AudioFeature.spatial, DeviceTier.high), FeatureState.limited);
      expect(lowPerformanceMessage(AudioFeature.equalizer, DeviceTier.mid), isNull);
      expect(lowPerformanceMessage(AudioFeature.equalizer, DeviceTier.high), isNull);
      expect(lowPerformanceMessage(AudioFeature.equalizer, DeviceTier.low), isNotNull);
      expect(lowPerformanceMessage(AudioFeature.spatial, DeviceTier.low), isNull);
    });
  });

  group('equalizer logic', () {
    const five = <double>[60, 230, 910, 3600, 14000];

    test('presets are unique and flat is zero', () {
      expect(eqPresets.map((p) => p.id).toSet().length, eqPresets.length);
      for (final p in eqPresets) {
        expect(p.points.length, eqReferenceHz.length, reason: p.id);
      }
      expect(gainsForBands(eqPresetById('flat'), five, minDb: -15, maxDb: 15), [0, 0, 0, 0, 0]);
      expect(eqPresetById('nope').id, 'flat');
    });

    test('same band count = same numbers', () {
      expect(gainsForBands(eqPresetById('bass'), five, minDb: -15, maxDb: 15), [5, 3, 0, 0, 0]);
    });

    test('other band counts are interpolated on a log scale and stay inside the limits', () {
      final g = gainsForBands(eqPresetById('bass'), [100], minDb: -15, maxDb: 15);
      expect(g.single, closeTo(4.24, 0.01));
      // outside the reference range = the nearest point
      expect(gainsForBands(eqPresetById('bass'), [30], minDb: -15, maxDb: 15).single, 5);
      expect(gainsForBands(eqPresetById('treble'), [20000], minDb: -15, maxDb: 15).single, 5);
      // the phone only allows -1..4 dB
      expect(gainsForBands(eqPresetById('bass'), five, minDb: -1, maxDb: 4).first, 4);
      // ten bands
      final ten = <double>[31.0, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
      expect(gainsForBands(eqPresetById('rock'), ten, minDb: -12, maxDb: 12).length, 10);
    });

    test('settings: off by default, round trip, garbage, limits', () {
      const d = EqSettings();
      expect(d.enabled, isFalse);
      expect(d.boostDb, 0);
      final s = d.copyWith(enabled: true, presetId: 'custom', custom: [1, 2, 3], boostDb: 9);
      expect(s.boostDb, 6);
      final back = EqSettings.decode(s.encode());
      expect(back.enabled, isTrue);
      expect(back.presetId, 'custom');
      expect(back.custom, [1, 2, 3]);
      expect(back.boostDb, 6);
      expect(EqSettings.decode('garbage').enabled, isFalse);
      expect(EqSettings.decode(null).presetId, 'flat');
    });

    test('custom gains are used only when they fit the phone\'s bands', () {
      const s = EqSettings(enabled: true, presetId: 'custom', custom: [1, 2, 3, 4, 5]);
      expect(s.gains(five, minDb: -15, maxDb: 15), [1, 2, 3, 4, 5]);
      expect(s.gains([60, 230, 910], minDb: -15, maxDb: 15), [0, 0, 0]); // band count changed: flat, never a wrong guess
      expect(const EqSettings(enabled: true, presetId: 'custom', custom: [20, 0, 0, 0, 0]).gains(five, minDb: -10, maxDb: 10).first, 10);
    });

    test('frequency labels', () {
      expect(hzLabel(60), '60 Hz');
      expect(hzLabel(910), '910 Hz');
      expect(hzLabel(1000), '1 kHz');
      expect(hzLabel(3600), '3.6 kHz');
      expect(hzLabel(14000), '14 kHz');
    });
  });

  group('native side', () {
    test('device facts method exists and the player has the effects pipeline', () {
      expect(File('tool/templates/MainActivity.kt').readAsStringSync(), contains('"deviceInfo"'));
      final engine = File('lib/features/viewer/audio_engine.dart').readAsStringSync();
      expect(engine, contains('AndroidEqualizer'));
      expect(engine, contains('AndroidLoudnessEnhancer'));
    });
  });
}
