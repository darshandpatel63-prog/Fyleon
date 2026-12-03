import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/utils/list_utils.dart';
import 'package:fyleon/features/editor/edit_logic.dart';
import 'package:fyleon/features/music/eq_logic.dart';
import 'package:fyleon/features/music/lyrics_logic.dart';
import 'package:fyleon/features/music/playlist_logic.dart';
import 'package:fyleon/features/recorder/recorder_logic.dart';

void main() {
  group('reorder', () {
    final l = ['a', 'b', 'c', 'd'];
    test('moves like ReorderableListView reports it', () {
      expect(reordered(l, 0, 3), ['b', 'c', 'a', 'd']);
      expect(reordered(l, 3, 0), ['d', 'a', 'b', 'c']);
      expect(reordered(l, 1, 2), ['a', 'b', 'c', 'd']);
      expect(reordered(l, 0, 10), ['b', 'c', 'd', 'a']);
      expect(reordered(l, 9, 0), l);
      expect(l, ['a', 'b', 'c', 'd']); // the input is never changed
    });
  });

  group('segments: cut out, split, names', () {
    test('cut a part out', () {
      final r = cutOutSegments('p', 10000, 2000, 6000);
      expect([for (final s in r) (s.startMs, s.endMs)], [(0, 2000), (6000, 10000)]);
      expect([for (final s in cutOutSegments('p', 10000, 0, 4000)) (s.startMs, s.endMs)], [(4000, 10000)]);
      expect([for (final s in cutOutSegments('p', 10000, 3000, 10000)) (s.startMs, s.endMs)], [(0, 3000)]);
      expect(cutOutSegments('p', 10000, 0, 10000), isEmpty);
      // pieces shorter than half a second are dropped
      expect([for (final s in cutOutSegments('p', 10000, 400, 5000)) (s.startMs, s.endMs)], [(5000, 10000)]);
      expect([for (final s in cutOutSegments('p', 10000, 5000, 9700)) (s.startMs, s.endMs)], [(0, 5000)]);
    });

    test('split', () {
      final r = splitSegments('p', 10000, 4000)!;
      expect((r.first.startMs, r.first.endMs), (0, 4000));
      expect((r.second.startMs, r.second.endMs), (4000, 10000));
      expect(splitSegments('p', 10000, 300), isNull);
      expect(splitSegments('p', 10000, 9800), isNull);
    });

    test('segment map for the native side', () {
      expect(const AudioSegment('/a.mp3', 1, 5).toMap(), {'path': '/a.mp3', 'startMs': 1, 'endMs': 5});
      expect(const AudioSegment('/a.mp3', 1000, 5500).lengthMs, 4500);
    });

    test('file names never overwrite', () {
      expect(partFileName('Song.mp3', 1, 'm4a', (_) => false), 'Song (part 1).m4a');
      expect(partFileName('Song.mp3', 1, 'm4a', (n) => n == 'Song (part 1).m4a'), 'Song (part 1, 2).m4a');
      expect(editedFileNameFor('Song.flac', 'wav', (_) => false), 'Song (edited).wav');
      expect(editedFileNameFor('Song.flac', 'wav', (n) => n == 'Song (edited).wav'), 'Song (edited 2).wav');
      expect(mergedFileName(3, 'm4a', (_) => false), 'Merged (3 songs).m4a');
      expect(mergedFileName(3, 'm4a', (n) => n == 'Merged (3 songs).m4a'), 'Merged (3 songs 2).m4a');
    });

    test('formats and sizes', () {
      expect(ExportFormat.wav.ext, 'wav');
      expect(ExportFormat.m4a.ext, 'm4a');
      expect(ExportFormat.wav.shortLabel, 'WAV');
      expect(estimateWavBytes(1000), 176400);
      expect(estimateFormatBytes(ExportFormat.m4a, 60000, 128000), 960000);
      expect(estimateFormatBytes(ExportFormat.wav, 60000, 128000), 10584000);
      expect(estimateWavBytes(1000, sampleRate: 22050, channels: 1), 44100);
    });
  });

  group('merge plan', () {
    List<AudioSegment> two([int len = 60000]) => [AudioSegment('/a.mp3', 0, len), AudioSegment('/b.mp3', 0, len)];

    test('valid plan and total length with gaps', () {
      final p = MergePlan(segments: two(), gapMs: 1000);
      expect(p.validate(), isNull);
      expect(p.totalMs, 121000);
      expect(MergePlan(segments: [...two(), const AudioSegment('/c.mp3', 0, 1000)], gapMs: 500).totalMs, 122000);
    });

    test('messages', () {
      expect(MergePlan(segments: [const AudioSegment('/a.mp3', 0, 60000)]).validate(), contains('at least two'));
      expect(MergePlan(segments: [const AudioSegment('/a.mp3', 0, 60000), const AudioSegment('/b.mp3', 0, 0)]).validate(), contains('too short'));
      expect(MergePlan(segments: two(), gapMs: 6000).validate(), contains('gap'));
      expect(MergePlan(segments: two(4 * 3600 * 1000)).validate(), contains('6 hours'));
      expect(MergePlan(segments: two(), fadeInMs: 100000, fadeOutMs: 100000).validate(), contains('fades'));
      expect(MergePlan(segments: two(), gainDb: 30).validate(), contains('-24'));
    });

    test('gap labels', () {
      expect(gapLabel(0), 'No gap');
      expect(gapLabel(500), '0.5 s gap');
      expect(gapLabel(2000), '2.0 s gap');
      expect(mergeGaps.first, 0);
    });
  });

  group('playlists', () {
    test('names are checked', () {
      final s = const PlaylistStore().create('Road trip', 1);
      expect(s.validateName(''), isNotNull);
      expect(s.validateName('   '), isNotNull);
      expect(s.validateName('x' * 41), contains('40'));
      expect(s.validateName('road TRIP'), contains('already'));
      expect(s.validateName('Gym'), isNull);
      // renaming a playlist to its own name is fine
      expect(s.validateName('Road trip', exceptId: s.lists.first.id), isNull);
    });

    test('create, add (no duplicates), remove, reorder, rename, delete', () {
      var s = const PlaylistStore().create('A', 5).create('B', 5); // same millisecond: ids must differ
      expect(s.lists.map((l) => l.id).toSet().length, 2);
      final id = s.lists.first.id;
      var r = s.addPaths(id, ['/a.mp3', '/b.mp3', '/a.mp3']);
      expect(r.added, 2);
      s = r.store;
      r = s.addPaths(id, ['/b.mp3', '/c.mp3']);
      expect(r.added, 1);
      s = r.store;
      expect(s.byId(id)!.paths, ['/a.mp3', '/b.mp3', '/c.mp3']);
      expect(s.addPaths(id, ['/a.mp3']).added, 0);
      expect(s.addPaths('nope', ['/a.mp3']).added, 0);
      s = s.removePath(id, '/b.mp3');
      expect(s.byId(id)!.paths, ['/a.mp3', '/c.mp3']);
      s = s.setPaths(id, ['/c.mp3', '/a.mp3']);
      expect(s.byId(id)!.paths, ['/c.mp3', '/a.mp3']);
      s = s.rename(id, '  New name ');
      expect(s.byId(id)!.name, 'New name');
      s = s.delete(id);
      expect(s.byId(id), isNull);
      expect(s.lists.length, 1);
    });

    test('songs whose files are gone are forgotten, the playlist stays', () {
      var s = const PlaylistStore().create('A', 1);
      final id = s.lists.first.id;
      s = s.addPaths(id, ['/a.mp3', '/b.mp3']).store.onlyExisting((p) => p == '/b.mp3');
      expect(s.byId(id)!.paths, ['/b.mp3']);
    });

    test('save and load, garbage, duplicate ids', () {
      var s = const PlaylistStore().create('A', 1);
      s = s.addPaths(s.lists.first.id, ['/a.mp3']).store;
      final back = PlaylistStore.decode(s.encode());
      expect(back.lists.single.name, 'A');
      expect(back.lists.single.paths, ['/a.mp3']);
      expect(PlaylistStore.decode('nope').lists, isEmpty);
      expect(PlaylistStore.decode(null).lists, isEmpty);
      expect(PlaylistStore.decode('{"a":1}').lists, isEmpty);
      expect(PlaylistStore.decode('[{"id":"x","n":"A"},{"id":"x","n":"B"},{"n":"no id"},5]').lists.map((l) => l.name), ['A']);
    });

    test('labels and suggestions', () {
      expect(playlistCountLabel(0), 'Empty');
      expect(playlistCountLabel(1), '1 song');
      expect(playlistCountLabel(12), '12 songs');
      expect(suggestPlaylistName(['/m/Rock/a.mp3', '/m/Rock/b.mp3']), 'Rock');
      expect(suggestPlaylistName(['/m/Rock/a.mp3', '/m/Pop/b.mp3']), '');
    });
  });

  group('lyrics (.lrc)', () {
    test('synced lyrics: times, metadata tags are hidden', () {
      final l = parseLrc('[ti:Hello]\n[ar:Someone]\n[00:12.00]Line one\n[00:15.5]Line two\n[01:02]Third');
      expect(l.synced, isTrue);
      expect(l.lines.map((e) => e.text), ['Line one', 'Line two', 'Third']);
      expect(l.lines.map((e) => e.time!.inMilliseconds), [12000, 15500, 62000]);
    });

    test('several time tags repeat the line, result is sorted', () {
      final l = parseLrc('[00:20.00]B\n[00:10.00][00:30.00]Chorus');
      expect(l.lines.map((e) => '${e.time!.inSeconds}:${e.text}'), ['10:Chorus', '20:B', '30:Chorus']);
    });

    test('fraction digits', () {
      expect(parseLrc('[00:05.25]a').lines.single.time!.inMilliseconds, 5250);
      expect(parseLrc('[00:05.5]a').lines.single.time!.inMilliseconds, 5500);
      expect(parseLrc('[00:05.123]a').lines.single.time!.inMilliseconds, 5123);
      expect(parseLrc('[00:05]a').lines.single.time!.inMilliseconds, 5000);
    });

    test('offset moves the lines', () {
      expect(parseLrc('[offset:+500]\n[00:10.00]A').lines.single.time!.inMilliseconds, 9500);
      expect(parseLrc('[offset:-500]\n[00:10.00]A').lines.single.time!.inMilliseconds, 10500);
      expect(parseLrc('[offset:+5000]\n[00:01.00]A').lines.single.time!.inMilliseconds, 0); // never negative
    });

    test('plain lyrics, Windows line ends, BOM, empty', () {
      final l = parseLrc('\uFEFFfirst line\r\n\r\nsecond line\r\n');
      expect(l.synced, isFalse);
      expect(l.lines.map((e) => e.text), ['first line', 'second line']);
      expect(l.lines.every((e) => e.time == null), isTrue);
      expect(parseLrc('').isEmpty, isTrue);
      expect(parseLrc('[ti:Only a title]').isEmpty, isTrue);
    });

    test('an empty line with a time stays (instrumental break)', () {
      final l = parseLrc('[00:10.00]Sing\n[00:20.00]\n[00:30.00]More');
      expect(l.lines.length, 3);
      expect(l.lines[1].text, '');
    });

    test('which line is current', () {
      final lines = parseLrc('[00:12.00]a\n[00:15.50]b\n[01:02.00]c').lines;
      expect(currentLyricIndex(lines, Duration.zero), -1);
      expect(currentLyricIndex(lines, const Duration(seconds: 12)), 0);
      expect(currentLyricIndex(lines, const Duration(seconds: 15)), 0);
      expect(currentLyricIndex(lines, const Duration(milliseconds: 15500)), 1);
      expect(currentLyricIndex(lines, const Duration(minutes: 5)), 2);
      expect(currentLyricIndex(const [], const Duration(seconds: 5)), -1);
    });

    test('where the lyrics file is expected', () {
      expect(lrcPathFor('/m/Music/Song.mp3'), '/m/Music/Song.lrc');
      expect(lrcPathFor('/m/Music/My.Song.v2.flac'), '/m/Music/My.Song.v2.lrc');
    });
  });

  group('my equalizer presets', () {
    test('names', () {
      const s = UserEqStore();
      expect(s.validateName(''), isNotNull);
      expect(s.validateName('x' * 25), contains('24'));
      expect(s.validateName('Flat'), contains('built-in'));
      expect(s.validateName('bass boost'), contains('built-in'));
      expect(s.validateName('rock'), contains('built-in'));
      expect(s.validateName('Night'), isNull);
    });

    test('saving under an existing name replaces it; the list is limited', () {
      var s = const UserEqStore().save('My', [1, 2]).save('my', [3, 4]);
      expect(s.presets.length, 1);
      expect(s.presets.single.name, 'my');
      expect(s.presets.single.gains, [3, 4]);
      for (var i = 0; i < maxUserEqPresets - 1; i++) {
        s = s.save('n$i', [0, 0]);
      }
      expect(s.presets.length, maxUserEqPresets);
      expect(s.validateName('brand new'), contains('$maxUserEqPresets'));
      expect(s.validateName('n3'), isNull); // replacing is allowed when full
      expect(s.remove('n3').presets.length, maxUserEqPresets - 1);
    });

    test('fits only a phone with the same number of bands', () {
      const u = UserEqPreset('a', [0, 1, 2, 3, 4]);
      expect(u.fits(5), isTrue);
      expect(u.fits(10), isFalse);
    });

    test('save and load, garbage', () {
      final s = const UserEqStore().save('Night', [1.5, -2, 0]);
      final back = UserEqStore.decode(s.encode());
      expect(back.presets.single.name, 'Night');
      expect(back.presets.single.gains, [1.5, -2, 0]);
      expect(UserEqStore.decode('x').presets, isEmpty);
      expect(UserEqStore.decode('[{"n":"a","g":[]},{"n":"","g":[1]},{"n":"ok","g":[1,"x",2]},7]').presets.map((e) => e.name), ['ok']);
    });

    test('same gains', () {
      expect(sameGains([1, 2], [1.01, 2]), isTrue);
      expect(sameGains([1, 2], [1.2, 2]), isFalse);
      expect(sameGains([1, 2], [1, 2, 3]), isFalse);
    });
  });

  group('recorder free-space guard', () {
    const mb = 1024 * 1024;

    test('levels', () {
      expect(storageLevel(10 * mb), StorageLevel.critical);
      expect(storageLevel(50 * mb - 1), StorageLevel.critical);
      expect(storageLevel(50 * mb), StorageLevel.low);
      expect(storageLevel(100 * mb), StorageLevel.low);
      expect(storageLevel(300 * mb), StorageLevel.ok);
      expect(storageLevel(5000 * mb), StorageLevel.ok);
    });

    test('minutes left', () {
      final std = profileById('standard'); // 720000 bytes per minute
      expect(minutesLeft(criticalFreeBytes + 7200000, std), 10);
      expect(minutesLeft(criticalFreeBytes, std), 0);
      expect(minutesLeft(10 * mb, std), 0);
      expect(minutesLeftLabel(0), 'less than 1 min');
      expect(minutesLeftLabel(45), 'about 45 min');
      expect(minutesLeftLabel(120), 'about 2 h');
      expect(minutesLeftLabel(130), 'about 2 h 10 min');
      expect(minutesLeftLabel(2000), 'more than 24 h');
    });
  });

  group('native side of session 31', () {
    final kt = File('tool/templates/AudioEditor.kt').readAsStringSync();
    final main = File('tool/templates/MainActivity.kt').readAsStringSync();

    test('engine can join, convert and write WAV', () {
      expect(kt, contains('fun exportSegments('));
      expect(kt, contains('private class Converter'));
      expect(kt, contains('private class WavWriter'));
      expect(kt, contains('private interface PcmSink'));
      expect(kt, contains('"RIFF"'));
    });

    test('MainActivity exposes it and the Android copies match the templates', () {
      expect(main, contains('"audioExportSegments"'));
      expect(File('android/app/src/main/kotlin/com/fyleon/app/AudioEditor.kt').readAsStringSync(), kt);
      expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), main);
    });
  });
}
