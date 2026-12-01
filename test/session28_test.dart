import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/capability/capability.dart';
import 'package:fyleon/features/editor/edit_logic.dart';

void main() {
  group('edit plan', () {
    const dur = 180000;

    test('whole song is valid and unchanged', () {
      final p = EditPlan.whole(dur);
      expect(p.validate(dur), isNull);
      expect(p.isUnchanged(dur), isTrue);
      expect(p.lengthMs, dur);
    });

    test('a changed plan is not "unchanged"', () {
      expect(EditPlan.whole(dur).copyWith(startMs: 1000).isUnchanged(dur), isFalse);
      expect(EditPlan.whole(dur).copyWith(fadeOutMs: 500).isUnchanged(dur), isFalse);
      expect(EditPlan.whole(dur).copyWith(gainDb: 1).isUnchanged(dur), isFalse);
      expect(EditPlan.whole(dur).copyWith(endMs: 100000).isUnchanged(dur), isFalse);
    });

    test('validation messages', () {
      expect(const EditPlan(startMs: 0, endMs: 100).validate(0), contains('unknown'));
      expect(const EditPlan(startMs: -5, endMs: 1000).validate(dur), contains('outside'));
      expect(const EditPlan(startMs: 0, endMs: dur + 5000).validate(dur), contains('outside'));
      expect(const EditPlan(startMs: 5000, endMs: 5000).validate(dur), contains('after the start'));
      expect(const EditPlan(startMs: 6000, endMs: 5000).validate(dur), contains('after the start'));
      expect(const EditPlan(startMs: 0, endMs: 300).validate(dur), contains('half a second'));
      expect(const EditPlan(startMs: 0, endMs: 10000, fadeInMs: 6000, fadeOutMs: 6000).validate(dur), contains('fades'));
      expect(const EditPlan(startMs: 0, endMs: 10000, gainDb: 30).validate(dur), contains('-24'));
      expect(const EditPlan(startMs: 0, endMs: 10000, fadeInMs: 5000, fadeOutMs: 5000, gainDb: -24).validate(dur), isNull);
      // a few milliseconds past the reported length is tolerated (rounding)
      expect(const EditPlan(startMs: 0, endMs: dur + 40).validate(dur), isNull);
    });

    test('description for the result card', () {
      final d = const EditPlan(startMs: 5000, endMs: 65300, fadeInMs: 1500, fadeOutMs: 2000, gainDb: 3).describe();
      expect(d, 'Part 0:05.0 - 1:05.3 · fade in 1.5 s · fade out 2.0 s · +3.0 dB');
      expect(const EditPlan(startMs: 0, endMs: 1000).describe(), 'Part 0:00.0 - 0:01.0');
      expect(const EditPlan(startMs: 0, endMs: 1000, gainDb: -2.5).describe(), contains('-2.5 dB'));
    });

    test('time labels', () {
      expect(editTime(0), '0:00.0');
      expect(editTime(65300), '1:05.3');
      expect(editTime(3723400), '1:02:03.4');
    });
  });

  group('fade maths (same formula as the native engine)', () {
    test('fade in', () {
      expect(fadeGain(0, 1000, 100, 0), 0);
      expect(fadeGain(50, 1000, 100, 0), closeTo(0.5, 1e-9));
      expect(fadeGain(100, 1000, 100, 0), 1);
      expect(fadeGain(500, 1000, 100, 0), 1);
    });

    test('fade out', () {
      expect(fadeGain(900, 1000, 0, 100), 1);
      expect(fadeGain(950, 1000, 0, 100), closeTo(0.5, 1e-9));
      expect(fadeGain(999, 1000, 0, 100), closeTo(0.01, 1e-9));
      expect(fadeGain(1000, 1000, 0, 100), 0);
    });

    test('both, and no fade at all', () {
      expect(fadeGain(10, 100, 20, 20), closeTo(0.5, 1e-9));
      expect(fadeGain(50, 100, 0, 0), 1);
      // overlapping fades multiply, never exceed 1 or go below 0
      final g = fadeGain(10, 20, 15, 15);
      expect(g, inInclusiveRange(0, 1));
    });
  });

  group('normalise', () {
    test('peak to gain', () {
      expect(peakToGainDb(1.0), closeTo(-1, 1e-9)); // already at full scale: pull down to -1 dB
      expect(peakToGainDb(0.5), closeTo(5.02, 0.01)); // -6.02 dB peak -> +5.02 dB
      expect(peakToGainDb(0.1), closeTo(19, 0.01));
      expect(peakToGainDb(0.001), 24); // limited
      expect(peakToGainDb(0), isNull); // silence
      expect(peakToGainDb(0.00001), isNull);
    });
  });

  group('file names and sizes', () {
    test('never overwrites', () {
      expect(editedFileName('Song.mp3', (_) => false), 'Song (edited).m4a');
      expect(editedFileName('Song.mp3', (n) => n == 'Song (edited).m4a'), 'Song (edited 2).m4a');
      expect(editedFileName('Song.mp3', (n) => n == 'Song (edited).m4a' || n == 'Song (edited 2).m4a'), 'Song (edited 3).m4a');
      expect(editedFileName('My.Song.v2.flac', (_) => false), 'My.Song.v2 (edited).m4a');
    });

    test('size estimate and bit rate labels', () {
      expect(estimateBytes(60000, 128000), 960000);
      expect(estimateBytes(0, 128000), 0);
      expect(bitrateChoiceLabel(192000), '192 kbps');
      expect(exportBitrates, contains(128000));
    });
  });

  group('capability for the editor', () {
    test('limited on a slow phone with a message', () {
      expect(featureStateFor(AudioFeature.editor, DeviceTier.low), FeatureState.limited);
      expect(featureStateFor(AudioFeature.editor, DeviceTier.mid), FeatureState.full);
      expect(lowPerformanceMessage(AudioFeature.editor, DeviceTier.low), isNotNull);
      expect(lowPerformanceMessage(AudioFeature.editor, DeviceTier.high), isNull);
    });
  });

  group('native side', () {
    test('engine file, methods and patch step exist', () {
      final kt = File('tool/templates/AudioEditor.kt').readAsStringSync();
      expect(kt, contains('object AudioEditor'));
      expect(kt, contains('MediaMuxer'));
      expect(kt, contains('AACObjectLC'));
      final main = File('tool/templates/MainActivity.kt').readAsStringSync();
      for (final m in ['"audioPeaks"', '"audioExport"', '"audioExportCancel"', '"editProgress"']) {
        expect(main, contains(m));
      }
      expect(File('tool/patch_android.py').readAsStringSync(), contains('patch_audio_editor()'));
      expect(File('android/app/src/main/kotlin/com/fyleon/app/AudioEditor.kt').readAsStringSync(), kt);
      expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), main);
    });
  });
}
