import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/capability/capability.dart';
import 'package:fyleon/features/music/music_logic.dart';

void main() {
  group('device compatibility labels', () {
    test('Android version names', () {
      expect(androidVersionName(34), 'Android 14');
      expect(androidVersionName(28), 'Android 9');
      expect(androidVersionName(32), 'Android 12L');
      expect(androidVersionName(36), 'Android 16');
      expect(androidVersionName(99), 'Android (API 99)');
      expect(androidVersionName(26), contains('Android 8 or older'));
      expect(androidVersionName(0), 'Unknown');
    });

    test('RAM, tier, feature and state labels', () {
      expect(ramLabel(0), 'Unknown');
      expect(ramLabel(980), '980 MB');
      expect(ramLabel(5800), '5.7 GB');
      expect(ramLabel(8192), '8.0 GB');
      expect(tierLabel(DeviceTier.low), 'Basic');
      expect(tierLabel(DeviceTier.mid), 'Standard');
      expect(tierLabel(DeviceTier.high), 'High');
      for (final f in AudioFeature.values) {
        expect(featureLabel(f), isNotEmpty);
      }
      expect(AudioFeature.values.map(featureLabel).toSet().length, AudioFeature.values.length);
      for (final s in FeatureState.values) {
        expect(stateLabel(s), isNotEmpty);
      }
    });

    test('every feature has a state on every tier', () {
      for (final t in DeviceTier.values) {
        for (final f in AudioFeature.values) {
          expect(FeatureState.values, contains(featureStateFor(f, t)));
        }
      }
    });
  });

  group('lock-screen cover file', () {
    test('same song = same file, different songs differ, looks like md5.jpg', () {
      final a = coverFileName('/storage/emulated/0/Music/a.mp3');
      expect(a, coverFileName('/storage/emulated/0/Music/a.mp3'));
      expect(a, isNot(coverFileName('/storage/emulated/0/Music/b.mp3')));
      expect(RegExp(r'^[0-9a-f]{32}\.jpg$').hasMatch(a), isTrue);
    });
  });

  test('files of this session exist', () {
    expect(File('lib/features/settings/device_compat_screen.dart').existsSync(), isTrue);
    expect(File('lib/features/settings/settings_screen.dart').readAsStringSync(), contains('DeviceCompatScreen'));
    expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('artUri'));
  });
}
