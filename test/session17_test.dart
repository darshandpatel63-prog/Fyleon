// Session 17 (video v3.1): real sound effects info, HW / SW decoder chip, double tap that adds up, decoder setting.
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/video/engine/fy_models.dart';
import 'package:fyleon/features/video/video_models.dart';

void main() {
  group('double tap adds up', () {
    final t0 = DateTime(2026, 11, 27, 11);
    test('same direction within the window', () {
      var total = accumulateSkip(previousTotal: 0, previousAt: null, now: t0, step: 10);
      expect(total, 10);
      total = accumulateSkip(previousTotal: total, previousAt: t0, now: t0.add(const Duration(milliseconds: 500)), step: 10);
      expect(total, 20);
      total = accumulateSkip(previousTotal: total, previousAt: t0, now: t0.add(const Duration(milliseconds: 900)), step: 10);
      expect(total, 30);
    });
    test('new count after a pause or when the direction changes', () {
      expect(accumulateSkip(previousTotal: 30, previousAt: t0, now: t0.add(const Duration(seconds: 3)), step: 10), 10);
      expect(accumulateSkip(previousTotal: 30, previousAt: t0, now: t0.add(const Duration(milliseconds: 300)), step: -10), -10);
      expect(accumulateSkip(previousTotal: -10, previousAt: t0, now: t0.add(const Duration(milliseconds: 300)), step: -10), -20);
    });
  });

  group('HW / SW chip', () {
    test('software decoder names', () {
      expect(DecoderUse.isSoftwareName('c2.android.avc.decoder'), isTrue);
      expect(DecoderUse.isSoftwareName('OMX.google.h264.decoder'), isTrue);
      expect(DecoderUse.isSoftwareName('c2.qti.avc.decoder'), isFalse);
      expect(DecoderUse.isSoftwareName('OMX.Exynos.hevc.dec'), isFalse);
      expect(DecoderUse.isSoftwareName(null), isFalse);
    });
    test('chip text', () {
      expect(const DecoderUse(mode: 'std').chip, 'STD');
      expect(const DecoderUse().chip, 'HW');
      expect(const DecoderUse(video: 'c2.qti.hevc.decoder').chip, 'HW');
      expect(const DecoderUse(mode: 'sw', video: 'c2.android.hevc.decoder').chip, 'SW');
      // asked for software but the phone only had a hardware decoder for this format
      expect(const DecoderUse(mode: 'sw', video: 'c2.qti.hevc.decoder').chip, 'SW*');
      expect(DecoderUse.fromMap({'mode': 'sw', 'video': 'x', 'audio': 'y'}).mode, 'sw');
    });
  });

  group('sound effects info', () {
    test('control + session + anyEffect', () {
      final i = FxInfo.fromMap({
        'bands': [
          {'freq': 60, 'min': -1500, 'max': 1500, 'level': 0},
        ],
        'presets': ['Normal'],
        'bass': true,
        'virtualizer': false,
        'loudness': true,
        'control': false,
        'session': 42,
      });
      expect(i.bands.length, 1);
      expect(i.control, isFalse);
      expect(i.session, 42);
      expect(i.anyEffect, isTrue);
      expect(const FxInfo().anyEffect, isFalse);
      expect(FxInfo.fromMap({}).control, isTrue); // old engines did not send it
    });
  });

  group('decoder setting', () {
    test('default HW, saved SW, junk = HW', () {
      expect(const VideoSettings().decoder, 'hw');
      expect(VideoSettings.fromJson(const VideoSettings().copyWith(decoder: 'sw').toJson()).decoder, 'sw');
      expect(VideoSettings.fromJson({'dec': 'turbo'}).decoder, 'hw');
    });
  });
}
