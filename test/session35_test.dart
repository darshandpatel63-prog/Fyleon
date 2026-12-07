import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/editor/edit_logic.dart';
import 'package:fyleon/features/music/eq_logic.dart';
import 'package:fyleon/features/music/music_logic.dart';
import 'package:fyleon/features/recorder/recorder_logic.dart';

void main() {
  group('background music under the audio', () {
    test('validation', () {
      expect(const BedMusic('').validate(), contains('Choose a song'));
      expect(const BedMusic('/a.mp3').validate(mainPath: '/a.mp3'), contains('different file'));
      expect(const BedMusic('/b.mp3').validate(mainPath: '/a.mp3'), isNull);
      expect(const BedMusic('/b.mp3', gainDb: -50).validate(), contains('between'));
      expect(const BedMusic('/b.mp3', gainDb: -3).validate(), contains('between'));
      expect(const BedMusic('/b.mp3').validate(), isNull);
    });

    test('default volume is quiet, the slider limits hold, the map goes to the engine', () {
      const b = BedMusic('/b.mp3');
      expect(b.gainDb, -18);
      expect(b.gainLabel(), '-18 dB');
      expect(b.withGain(-60).gainDb, -40);
      expect(b.withGain(0).gainDb, -6);
      expect(b.withGain(-25).gainDb, -25);
      expect(b.toMap(), {'path': '/b.mp3', 'gainDb': -18.0});
      expect(minBedGainDb < defaultBedGainDb && defaultBedGainDb < maxBedGainDb, isTrue);
    });
  });

  group('soft transition between songs', () {
    const fade = Duration(seconds: 2);
    const dur = Duration(seconds: 10);
    test('fade in, middle, fade out', () {
      expect(fadeBetweenVolume(Duration.zero, dur, fade), 0);
      expect(fadeBetweenVolume(const Duration(seconds: 1), dur, fade), closeTo(0.5, 1e-9));
      expect(fadeBetweenVolume(const Duration(seconds: 2), dur, fade), 1);
      expect(fadeBetweenVolume(const Duration(seconds: 5), dur, fade), 1);
      expect(fadeBetweenVolume(const Duration(seconds: 9), dur, fade), closeTo(0.5, 1e-9));
      expect(fadeBetweenVolume(dur, dur, fade), 0);
      expect(fadeBetweenVolume(const Duration(seconds: 11), dur, fade), 0);
    });

    test('off, unknown length, very short songs', () {
      expect(fadeBetweenVolume(Duration.zero, dur, Duration.zero), 1);
      expect(fadeBetweenVolume(const Duration(seconds: 3), Duration.zero, fade), 1);
      // a 3 second song with a 5 second fade: the fade is limited to half of the song
      const short = Duration(seconds: 3);
      const long = Duration(seconds: 5);
      expect(fadeBetweenVolume(const Duration(milliseconds: 750), short, long), closeTo(0.5, 1e-9));
      expect(fadeBetweenVolume(const Duration(milliseconds: 1500), short, long), 1);
    });

    test('labels', () {
      expect(fadeSecondsLabel(0), 'Off');
      expect(fadeSecondsLabel(4), '4 s');
    });
  });

  group('spatial sound + limiter settings', () {
    test('defaults, limits, limiter follows the boost', () {
      const d = EqSettings();
      expect(d.spatial, 0);
      expect(d.limiter, isFalse);
      expect(d.useLimiter, isFalse);
      expect(d.copyWith(boostDb: 3).useLimiter, isTrue);
      expect(d.copyWith(limiter: true).useLimiter, isTrue);
      expect(d.copyWith(spatial: 150).spatial, 100);
      expect(d.copyWith(spatial: -5).spatial, 0);
    });

    test('saved and loaded, old saves still load', () {
      final s = const EqSettings(enabled: true, spatial: 60, limiter: true, boostDb: 2);
      final back = EqSettings.decode(s.encode());
      expect(back.spatial, 60);
      expect(back.limiter, isTrue);
      expect(back.boostDb, 2);
      final old = EqSettings.decode('{"e":true,"p":"rock","b":1.5}');
      expect(old.spatial, 0);
      expect(old.limiter, isFalse);
      expect(old.presetId, 'rock');
    });
  });

  group('custom recording quality', () {
    test('summary shows the real sample rate', () {
      expect(const CustomRecordProfile(sampleRate: 22050, bitRate: 64000).toProfile().summary, 'AAC · 64 kbps · 22.05 kHz · mono');
      expect(profileById('standard').summary, 'AAC · 96 kbps · 44.1 kHz · mono');
      expect(const CustomRecordProfile(format: 'wav', sampleRate: 48000, channels: 2).toProfile().summary, 'WAV 16-bit · 48 kHz · stereo');
      expect(const CustomRecordProfile(sampleRate: 16000).toProfile().summary, contains('16 kHz'));
    });

    test('validation', () {
      expect(const CustomRecordProfile().validate(), isNull);
      expect(const CustomRecordProfile(format: 'mp3').validate(), isNotNull);
      expect(const CustomRecordProfile(sampleRate: 12345).validate(), isNotNull);
      expect(const CustomRecordProfile(channels: 3).validate(), isNotNull);
      expect(const CustomRecordProfile(bitRate: 100000).validate(), isNotNull);
      // a WAV does not use the bit rate
      expect(const CustomRecordProfile(format: 'wav', bitRate: 12345).validate(), isNull);
    });

    test('advice for choices that waste space or sound poor', () {
      expect(const CustomRecordProfile().advice(), isNull);
      expect(const CustomRecordProfile(channels: 2, bitRate: 64000).advice(), contains('muffled'));
      expect(const CustomRecordProfile(sampleRate: 16000, bitRate: 320000).advice(), contains('does not help'));
      expect(const CustomRecordProfile(format: 'wav', sampleRate: 48000, channels: 2).advice(), contains('very large'));
      expect(const CustomRecordProfile(format: 'wav', sampleRate: 22050).advice(), isNull);
    });

    test('profile data', () {
      final p = const CustomRecordProfile(format: 'wav', sampleRate: 44100, channels: 2, bitRate: 192000).toProfile();
      expect(p.id, 'custom');
      expect(p.format, 'wav');
      expect(p.bitRate, 0); // WAV has no bit rate
      expect(p.extension, 'wav');
      final a = const CustomRecordProfile(bitRate: 192000).toProfile();
      expect(a.bitRate, 192000);
      expect(a.extension, 'm4a');
    });

    test('save and load, garbage and impossible combinations', () {
      const c = CustomRecordProfile(format: 'aac', sampleRate: 48000, channels: 2, bitRate: 256000);
      final back = CustomRecordProfile.decode(c.encode());
      expect((back.format, back.sampleRate, back.channels, back.bitRate), ('aac', 48000, 2, 256000));
      expect(CustomRecordProfile.decode(null).sampleRate, 44100);
      expect(CustomRecordProfile.decode('x').sampleRate, 44100);
      expect(CustomRecordProfile.decode('mp3|44100|1|128000').format, 'aac');
      expect(CustomRecordProfile.decode('aac|999|1|128000').sampleRate, 44100);
    });
  });

  group('native + wiring of session 35', () {
    final ed = File('tool/templates/AudioEditor.kt').readAsStringSync();
    final fx = File('tool/templates/AudioFx.kt').readAsStringSync();
    final main = File('tool/templates/MainActivity.kt').readAsStringSync();

    test('mix engine and effects exist', () {
      expect(ed, contains('private class BedReader'));
      expect(ed, contains('bed: Map<String, Any?>?'));
      expect(ed, contains('decodeBedToFile'));
      expect(ed, contains('bedFile.delete()'));
      expect(fx, contains('Virtualizer'));
      expect(fx, contains('DynamicsProcessing'));
      expect(main, contains('"audioFxApply"'));
      expect(main, contains('call.argument<Map<String, Any?>>("bed")'));
      expect(File('tool/patch_android.py').readAsStringSync(), contains('AudioFx.kt'));
    });

    test('Android copies equal the templates', () {
      const dir = 'android/app/src/main/kotlin/com/fyleon/app/';
      expect(File('${dir}AudioEditor.kt').readAsStringSync(), ed);
      expect(File('${dir}AudioFx.kt').readAsStringSync(), fx);
      expect(File('${dir}MainActivity.kt').readAsStringSync(), main);
    });

    test('screens use the new pieces', () {
      expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('void enableAutoSave('));
      expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('void setFadeSeconds('));
      expect(File('lib/features/recorder/recorder_screen.dart').readAsStringSync(), contains('listInputDevices'));
      expect(File('lib/features/editor/audio_editor_screen.dart').readAsStringSync(), contains('Add music under the voice'));
      expect(File('lib/features/editor/merge_screen.dart').readAsStringSync(), contains('Voice clean-up (for the whole merged file)'));
      expect(File('lib/features/music/eq_sheet.dart').readAsStringSync(), contains('Fyleon spatial sound'));
    });
  });
}
