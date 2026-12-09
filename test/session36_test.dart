import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/editor/edit_logic.dart';
import 'package:fyleon/features/music/music_logic.dart';

void main() {
  group('output formats', () {
    test('file extensions and labels', () {
      expect(ExportFormat.values.map((f) => f.ext), ['m4a', 'opus', 'flac', 'wav']);
      expect(ExportFormat.values.map((f) => f.shortLabel).toSet().length, 4);
      for (final f in ExportFormat.values) {
        expect(f.label, isNotEmpty);
      }
      expect(ExportFormat.m4a.usesBitrate, isTrue);
      expect(ExportFormat.opus.usesBitrate, isTrue);
      expect(ExportFormat.flac.usesBitrate, isFalse);
      expect(ExportFormat.wav.usesBitrate, isFalse);
    });

    test('only formats the phone can write are offered, M4A and WAV always', () {
      expect(offeredFormats(const []), [ExportFormat.m4a, ExportFormat.wav]);
      expect(offeredFormats(const ['m4a', 'wav']), baseExportFormats);
      expect(offeredFormats(const ['flac']), [ExportFormat.m4a, ExportFormat.flac, ExportFormat.wav]);
      expect(offeredFormats(const ['wav', 'opus', 'flac', 'm4a']), [ExportFormat.m4a, ExportFormat.opus, ExportFormat.flac, ExportFormat.wav]);
      expect(offeredFormats(const ['mp3', 'ogg']), baseExportFormats); // not supported, ignored
      expect(exportFormatFromName('opus'), ExportFormat.opus);
      expect(exportFormatFromName('mp3'), isNull);
      expect(exportFormatFromName(null), isNull);
    });

    test('bit rates only for compressed formats', () {
      expect(bitratesFor(ExportFormat.m4a), exportBitrates);
      expect(bitratesFor(ExportFormat.opus), [32000, 64000, 96000, 128000, 192000]);
      expect(bitratesFor(ExportFormat.flac), isEmpty);
      expect(bitratesFor(ExportFormat.wav), isEmpty);
      expect(defaultBitrateFor(ExportFormat.m4a), 128000);
      expect(defaultBitrateFor(ExportFormat.opus), 96000);
      for (final f in [ExportFormat.m4a, ExportFormat.opus]) {
        expect(bitratesFor(f), contains(defaultBitrateFor(f)));
      }
    });

    test('size estimates', () {
      expect(estimateFormatBytes(ExportFormat.wav, 60000, 0), 10584000);
      expect(estimateFormatBytes(ExportFormat.flac, 60000, 0), 6350400); // about 60 % of WAV
      expect(estimateFormatBytes(ExportFormat.opus, 60000, 96000), 720000);
      expect(estimateFormatBytes(ExportFormat.m4a, 60000, 128000), 960000);
      expect(estimateFormatBytes(ExportFormat.flac, 60000, 0), lessThan(estimateFormatBytes(ExportFormat.wav, 60000, 0)));
    });
  });

  group('noise reduction and click removal', () {
    test('levels get stronger step by step', () {
      expect(denoiseLevels.map((d) => d.id), ['off', 'light', 'medium', 'strong']);
      for (var i = 1; i < denoiseLevels.length; i++) {
        expect(denoiseLevels[i].db, greaterThan(denoiseLevels[i - 1].db));
      }
      expect(denoiseLevelById('nope').id, 'off');
      expect(denoiseLevelById(null).db, 0);
      expect(denoiseLevelById('medium').db, 12);
      expect(denoiseLevelById('medium').alpha, 1.6);
    });

    test('what the engine receives', () {
      expect(const EnhanceSettings(denoise: 'medium').toMap(), {'denoiseDb': 12.0, 'denoiseAlpha': 1.6});
      expect(const EnhanceSettings(declick: true).toMap(), {'declick': true});
      final all = const EnhanceSettings(presetId: 'clean', humHz: 50, denoise: 'strong', declick: true).toMap()!;
      expect(all['hpHz'], 80);
      expect(all['humHz'], 50);
      expect(all['denoiseDb'], 18.0);
      expect(all['declick'], true);
      expect(const EnhanceSettings(denoise: 'off').toMap(), isNull);
    });

    test('off / on and the description', () {
      expect(const EnhanceSettings().isOff, isTrue);
      expect(const EnhanceSettings(denoise: 'light').isOff, isFalse);
      expect(const EnhanceSettings(declick: true).isOff, isFalse);
      expect(const EnhanceSettings(presetId: 'clean', denoise: 'strong', declick: true).describe(), 'Clean voice + noise reduction (strong) + clicks removed');
      expect(const EnhanceSettings(denoise: 'light').describe(), 'noise reduction (light)');
      const e = EnhanceSettings();
      expect(e.copyWith(denoise: 'medium').denoise, 'medium');
      expect(e.copyWith(declick: true).declick, isTrue);
      expect(e.copyWith(denoise: 'medium').presetId, 'off');
    });
  });

  group('loudness target', () {
    test('choices', () {
      expect(loudnessChoices.map((c) => c.id).toSet().length, loudnessChoices.length);
      expect(loudnessChoiceById('off').lufs, isNull);
      expect(loudnessChoiceById('podcast').lufs, -16);
      expect(loudnessChoiceById('streaming').lufs, -14);
      expect(loudnessChoiceById('broadcast').lufs, -23);
      expect(loudnessChoiceById('nope').id, 'off');
      expect(loudnessChoiceById(null).lufs, isNull);
      for (final c in loudnessChoices) {
        expect(c.hint, isNotEmpty);
      }
    });
  });

  group('music ducking', () {
    test('only added to the map when switched on', () {
      const b = BedMusic('/b.mp3');
      expect(b.duck, isFalse);
      expect(b.toMap().containsKey('duckDb'), isFalse);
      final d = b.withDuck(true);
      expect(d.toMap()['duckDb'], -12.0);
      expect(duckAmountDb, -12.0);
      // changing the volume keeps the ducking choice, and the other way round
      expect(d.withGain(-25).duck, isTrue);
      expect(d.withGain(-25).gainDb, -25);
      expect(d.withDuck(false).gainDb, d.gainDb);
      expect(d.withDuck(false).toMap().containsKey('duckDb'), isFalse);
    });
  });

  group('sleep after N songs and the widget line', () {
    test('notes', () {
      expect(sleepAfterNote(1), 'Stops after this song');
      expect(sleepAfterNote(0), 'Stops after this song');
      expect(sleepAfterNote(3), 'Stops after 3 songs');
    });

    test('Now playing text for the Music widget', () {
      expect(widgetNowPlayingText(playing: true, title: 'My Song'), 'My Song');
      expect(widgetNowPlayingText(playing: false, title: 'My Song'), isNull);
      expect(widgetNowPlayingText(playing: true, title: '   '), isNull);
      expect(widgetNowPlayingText(playing: true, title: null), isNull);
      final long = widgetNowPlayingText(playing: true, title: 'x' * 60)!;
      expect(long.length, 42);
      expect(long.endsWith('...'), isTrue);
    });
  });

  test('centre-tile ad is OFF unless switched on remotely', () {
    expect(const RemoteSettings().musicCenterNativeEnabled, isFalse);
    expect(RemoteSettings.fromJson({}).musicCenterNativeEnabled, isFalse);
    expect(RemoteSettings.fromJson({'ads': {'musicCenterNative': true}}).musicCenterNativeEnabled, isTrue);
    expect(RemoteSettings.fromJson(const RemoteSettings(musicCenterNativeEnabled: true).toJson()).musicCenterNativeEnabled, isTrue);
  });

  group('native side of session 36', () {
    final kt = File('tool/templates/AudioEditor.kt').readAsStringSync();
    final main = File('tool/templates/MainActivity.kt').readAsStringSync();
    final widgets = File('tool/templates/widgets/FyleonShortcutWidgets.kt').readAsStringSync();

    test('engine has the new DSP and encoders', () {
      for (final s in [
        'private class SpectralDenoise',
        'private object Fft1024',
        'private class LoudnessMeter',
        'private class FlacWriter',
        'private class MuxWriter',
        'private class NullSink',
        'private abstract class EncoderWriter',
        'MUXER_OUTPUT_OGG',
        'lufsTarget',
        'duckDb',
        'fun availableFormats()',
        '"declick"',
        '"denoiseDb"',
      ]) {
        expect(kt, contains(s), reason: s);
      }
    });

    test('the loudness job runs twice: first only measuring', () {
      expect(kt, contains('measure: Boolean'));
      expect(kt, contains('progress(50 + p / 2)'));
      expect(kt, contains('m.peak * g > 0.98'));
    });

    test('MainActivity and the widget are wired', () {
      expect(main, contains('"exportFormats"'));
      expect(main, contains('"widgetNowPlaying"'));
      expect(main, contains('call.argument<Number>("lufs")'));
      expect(main, contains('"info" to AudioEditor.lastInfo'));
      expect(widgets, contains('fun setNowPlaying('));
      expect(widgets, contains('override fun subtitleText('));
    });

    test('Android copies equal the templates', () {
      const dir = 'android/app/src/main/kotlin/com/fyleon/app/';
      expect(File('${dir}AudioEditor.kt').readAsStringSync(), kt);
      expect(File('${dir}MainActivity.kt').readAsStringSync(), main);
      expect(File('${dir}FyleonShortcutWidgets.kt').readAsStringSync(), widgets);
    });

    test('screens use the new pieces', () {
      expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('void sleepAfterSongs('));
      expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('void enableWidgetUpdates('));
      expect(File('lib/features/music/music_player_screen.dart').readAsStringSync(), contains('Stop after 3 songs'));
      expect(File('lib/features/music/music_player_screen.dart').readAsStringSync(), contains('class _CenterAdOrArt'));
      expect(File('lib/features/editor/export_options.dart').readAsStringSync(), contains('class LoudnessOptions'));
      expect(File('lib/features/editor/audio_editor_screen.dart').readAsStringSync(), contains('FormatOptions('));
      expect(File('lib/features/editor/merge_screen.dart').readAsStringSync(), contains('DenoiseOptions('));
    });
  });
}
