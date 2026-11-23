// Video player v2: quality engine models, picture + sound enhancement, tracks, decoder sizes.
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/native/native_bridge.dart';
import 'package:fyleon/features/video/engine/fy_models.dart';
import 'package:fyleon/features/video/video_models.dart';

void main() {
  group('picture enhancement', () {
    test('neutral values give the identity colour matrix', () {
      final m = enhanceColorMatrix(const EnhanceValues(0, 0, 0));
      const id = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
      expect(m.length, 20);
      for (var i = 0; i < 20; i++) {
        expect(m[i], closeTo(id[i].toDouble(), 1e-9), reason: 'cell $i');
      }
    });

    test('contrast scales and shifts, saturation -1 makes grey', () {
      final c = enhanceColorMatrix(const EnhanceValues(0.2, 0, 0));
      expect(c[0], closeTo(1.2, 1e-9));
      expect(c[4], closeTo(128 * (1 - 1.2), 1e-9));
      final g = enhanceColorMatrix(const EnhanceValues(0, 0, -1));
      expect(g[0], closeTo(0.2126, 1e-9));
      expect(g[1], closeTo(0.7152, 1e-9));
      expect(g[2], closeTo(0.0722, 1e-9));
    });

    test('presets', () {
      expect(const VideoFx().enhance.isNeutral, isTrue);
      expect(const VideoFx(preset: EnhancePreset.auto).enhance.isNeutral, isFalse);
      expect(const VideoFx(preset: EnhancePreset.custom, contrast: 0.3).enhance.contrast, 0.3);
      expect(const VideoFx(preset: EnhancePreset.vivid, contrast: 0.9).enhance.contrast, 0.15); // custom values ignored
    });
  });

  group('sound effects', () {
    const bands = [
      FxBand(freq: 60, min: -1500, max: 1500, level: 0),
      FxBand(freq: 1000, min: -1500, max: 1500, level: 0),
      FxBand(freq: 4000, min: -1500, max: 1500, level: 0),
      FxBand(freq: 14000, min: -1500, max: 1500, level: 0),
    ];

    test('nothing chosen = nothing changed', () {
      final m = buildAudioFx(const VideoFx(), bands);
      expect(m['eq'], false);
      expect(m['preset'], -1);
      expect(m['levels'], isEmpty);
      expect(m['bass'], 0);
      expect(m['virt'], 0);
      expect(m['loud'], 0);
    });

    test('smart sound shapes the bands and adds bass, width and loudness', () {
      final m = buildAudioFx(const VideoFx(smartSound: true), bands);
      expect(m['eq'], true);
      expect(m['levels'], [300, 100, 250, 200]);
      expect(m['bass'], 250);
      expect(m['virt'], 300);
      expect(m['loud'], 400);
      expect(buildAudioFx(const VideoFx(smartSound: true, boostDb: 6), bands)['loud'], 1000);
      expect(buildAudioFx(const VideoFx(smartSound: true, boostDb: 12), bands)['loud'], 1500); // capped
    });

    test('levels never leave the range of the band', () {
      const small = [FxBand(freq: 60, min: -100, max: 150, level: 0)];
      expect(buildAudioFx(const VideoFx(smartSound: true), small)['levels'], [150]);
    });

    test('own equalizer values pass through', () {
      final m = buildAudioFx(const VideoFx(eqOn: true, eqPreset: -1, eqLevels: [100, -200], bass: 500), bands);
      expect(m['eq'], true);
      expect(m['levels'], [100, -200]);
      expect(m['bass'], 500);
    });

    test('band names', () {
      expect(const FxBand(freq: 60, min: 0, max: 0, level: 0).label, '60 Hz');
      expect(const FxBand(freq: 14000, min: 0, max: 0, level: 0).label, '14 kHz');
      expect(const FxBand(freq: 3600, min: 0, max: 0, level: 0).label, '3.6 kHz');
    });

    test('the phone report is read', () {
      final i = FxInfo.fromMap({
        'bands': [
          {'freq': 60, 'min': -1500, 'max': 1500, 'level': 0},
        ],
        'presets': ['Normal', 'Rock'],
        'bass': true,
        'virtualizer': false,
        'loudness': true,
      });
      expect(i.bands.single.freq, 60);
      expect(i.presets, ['Normal', 'Rock']);
      expect(i.bass, isTrue);
      expect(i.virtualizer, isFalse);
      expect(i.loudness, isTrue);
    });
  });

  group('settings', () {
    test('VideoFx survives JSON and is clamped', () {
      final fx = const VideoFx().copyWith(preset: EnhancePreset.custom, contrast: 0.3, smartSound: true, boostDb: 6, eqOn: true, eqLevels: [100, -200], bass: 400, surround: 200, skipSilence: true, maxHeight: 1080);
      final back = VideoFx.fromJson(fx.toJson());
      expect(back.preset, EnhancePreset.custom);
      expect(back.contrast, 0.3);
      expect(back.smartSound, isTrue);
      expect(back.boostDb, 6);
      expect(back.eqLevels, [100, -200]);
      expect(back.skipSilence, isTrue);
      expect(back.maxHeight, 1080);
      final wild = VideoFx.fromJson({'boost': 99, 'maxh': 99999, 'c': 5, 'p': 'zzz'});
      expect(wild.boostDb, 12);
      expect(wild.maxHeight, 8640);
      expect(wild.contrast, 1);
      expect(wild.preset, EnhancePreset.original);
      expect(VideoFx.fromJson('x').boostDb, 0);
    });

    test('engine switch and effects are part of the video settings', () {
      expect(const VideoSettings().qualityEngine, isTrue);
      final s = const VideoSettings().copyWith(qualityEngine: false, fx: const VideoFx(smartSound: true));
      final back = VideoSettings.fromJson(s.toJson());
      expect(back.qualityEngine, isFalse);
      expect(back.fx.smartSound, isTrue);
    });

    test('picture size limits', () {
      expect(pictureLimits[1080], (1920, 1080));
      expect(pictureLimits[0], (0, 0));
    });
  });

  group('tracks and labels', () {
    test('picture stream with HDR', () {
      const t = FyTrack(type: 'video', group: 0, index: 0, selected: true, supported: true, mime: 'video/hevc', width: 3840, height: 2160, fps: 29.97, bitrate: 25000000, hdr: 'HDR10');
      expect(t.describe(), '3840x2160  30 fps  H.265 (HEVC)  25.0 Mbit/s  HDR10');
    });

    test('sound stream', () {
      const t = FyTrack(type: 'audio', group: 1, index: 0, selected: false, supported: true, mime: 'audio/mp4a-latm', lang: 'guj', channels: 2, sampleRate: 48000);
      expect(t.describe(), 'Gujarati  AAC  Stereo  48 kHz');
    });

    test('subtitle stream, unsupported and unknown ones', () {
      const text = FyTrack(type: 'text', group: 2, index: 0, selected: false, supported: true, lang: 'en', label: 'English');
      expect(text.describe(), 'English');
      const bad = FyTrack(type: 'audio', group: 1, index: 1, selected: false, supported: false, mime: 'audio/vnd.dts');
      expect(bad.describe(), 'DTS  (not supported)');
      const empty = FyTrack(type: 'audio', group: 1, index: 1, selected: false, supported: true);
      expect(empty.describe(), 'Audio 2');
    });

    test('tracks from the platform map', () {
      final t = FyTrack.fromMap({'type': 'audio', 'group': 3, 'track': 1, 'selected': true, 'mime': 'audio/opus', 'channels': 6})!;
      expect(t.group, 3);
      expect(t.index, 1);
      expect(t.selected, isTrue);
      expect(t.supported, isTrue);
      expect(t.describe(), 'Opus  5.1');
      expect(FyTrack.fromMap({'group': 1}), isNull);
    });

    test('language names', () {
      expect(languageName('en'), 'English');
      expect(languageName('guj'), 'Gujarati');
      expect(languageName('xx'), 'xx');
      expect(languageName('und'), isNull);
      expect(languageName('```'), isNull);
      expect(languageName(null), isNull);
    });

    test('error codes in plain words', () {
      expect(describeNativeError('ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES'), contains('6K'));
      expect(describeNativeError('ERROR_CODE_DECODER_INIT_FAILED'), contains('decoder'));
      expect(describeNativeError('ERROR_CODE_PARSING_CONTAINER_MALFORMED'), contains('damaged'));
      expect(describeNativeError('SOMETHING_NEW'), contains('SOMETHING_NEW'));
    });

    test('player value', () {
      expect(const FyValue().aspectRatio, 1);
      expect(const FyValue(size: Size(1920, 1080)).aspectRatio, closeTo(16 / 9, 1e-9));
      expect(const FyValue().copyWith(isPlaying: true).isPlaying, isTrue);
    });
  });

  group('decoder size (4K / 6K / 8K)', () {
    test('sizes are read, and default to "fits" when unknown', () {
      final d = DecoderCheck.fromMap({'supported': true, 'name': 'c2.x', 'maxW': 4096, 'maxH': 2176, 'anyMaxW': 7680, 'anyMaxH': 4320, 'sizeOk': false})!;
      expect(d.sizeSupported, isFalse);
      expect(d.maxWidth, 4096);
      expect(d.anyMaxHeight, 4320);
      expect(DecoderCheck.fromMap({'supported': true})!.sizeSupported, isTrue);
    });
  });
}
