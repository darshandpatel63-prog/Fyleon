import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/files/domain/file_item.dart';
import 'package:fyleon/features/files/domain/file_kind.dart';
import 'package:fyleon/features/music/browse_logic.dart';
import 'package:fyleon/features/music/eq_logic.dart';
import 'package:fyleon/features/music/m3u_logic.dart';
import 'package:fyleon/features/music/music_logic.dart';
import 'package:fyleon/features/music/playlist_logic.dart';
import 'package:fyleon/features/recorder/recorder_logic.dart';

Song s(String name, {String? title, String? artist, String? album, int? track}) {
  final t = DateTime(2026, 11, 20, 9);
  return Song(
    FileItem(path: '/m/$name', name: name, size: 10, modified: t, added: t, kind: FileKind.audio),
    title: title,
    artist: artist,
    album: album,
    trackNo: track,
  );
}

void main() {
  group('track numbers', () {
    test('parse', () {
      expect(parseTrackNumber('3'), 3);
      expect(parseTrackNumber('3/12'), 3);
      expect(parseTrackNumber(' 07 '), 7);
      expect(parseTrackNumber('0'), isNull);
      expect(parseTrackNumber('abc'), isNull);
      expect(parseTrackNumber(null), isNull);
    });
  });

  group('albums and artists', () {
    test('albums: same name in any letter case is one album, ordered by track, unknown last', () {
      final g = groupByAlbum([
        s('a.mp3', album: 'Abbey', artist: 'Beatles', track: 2),
        s('b.mp3', album: 'abbey', artist: 'Beatles', track: 1),
        s('c.mp3', album: 'Zed', artist: 'X'),
        s('d.mp3'),
      ]);
      expect(g.map((x) => x.name), ['Abbey', 'Zed', unknownAlbum]);
      expect(g.first.songs.map((x) => x.item.name), ['b.mp3', 'a.mp3']);
      expect(g.first.subtitle, 'Beatles');
      expect(g.last.isUnknown, isTrue);
      expect(g.last.subtitle, isNull);
    });

    test('the main artist of an album is the most common one, ties go alphabetically', () {
      final g = groupByAlbum([s('a.mp3', album: 'X', artist: 'B'), s('b.mp3', album: 'X', artist: 'A'), s('c.mp3', album: 'X', artist: 'A')]);
      expect(g.single.subtitle, 'A');
      final tie = groupByAlbum([s('a.mp3', album: 'X', artist: 'b'), s('b.mp3', album: 'X', artist: 'a')]);
      expect(tie.single.subtitle, 'a');
    });

    test('artists: one group per artist, songs by album then track, unknown last', () {
      final g = groupByArtist([
        s('1.mp3', artist: 'Zed', album: 'Two', track: 1),
        s('2.mp3', artist: 'abe', album: 'B', track: 2),
        s('3.mp3', artist: 'Abe', album: 'A', track: 5),
        s('4.mp3', artist: 'Abe', album: 'a', track: 1),
        s('5.mp3'),
      ]);
      expect(g.map((x) => x.name), ['abe', 'Zed', unknownArtist]);
      expect(g.first.songs.map((x) => x.item.name), ['4.mp3', '3.mp3', '2.mp3']);
      expect(g.first.subtitle, '2 albums');
      expect(g[1].subtitle, '1 album');
    });

    test('an artist whose songs have no album tag has no album text', () {
      expect(groupByArtist([s('a.mp3', artist: 'Solo')]).single.subtitle, '');
    });

    test('order inside an album: track numbers first, unnumbered songs after, then title', () {
      final l = [s('x.mp3', title: 'B'), s('y.mp3', title: 'A'), s('z.mp3', track: 3), s('w.mp3', track: 1)]..sort(cmpAlbumOrder);
      expect(l.map((e) => e.item.name), ['w.mp3', 'z.mp3', 'y.mp3', 'x.mp3']);
    });

    test('labels', () {
      expect(groupLine(SongGroup('X', [s('a.mp3')], subtitle: 'Y')), '1 song · Y');
      expect(groupLine(SongGroup('X', [s('a.mp3'), s('b.mp3')], subtitle: '')), '2 songs');
      expect(groupLine(SongGroup('X', [s('a.mp3'), s('b.mp3')])), '2 songs');
      expect(tagProgressLabel(5, 10), 'Reading song info 5 of 10');
      expect(tagProgressLabel(10, 10), '');
      expect(tagProgressLabel(0, 0), '');
    });
  });

  group('sleep timer and speed labels', () {
    test('fade out volume', () {
      expect(sleepFadeVolume(const Duration(seconds: 20)), 1);
      expect(sleepFadeVolume(const Duration(seconds: 15)), 1);
      expect(sleepFadeVolume(const Duration(milliseconds: 7500)), closeTo(0.5, 1e-9));
      expect(sleepFadeVolume(Duration.zero), 0);
      expect(sleepFadeVolume(const Duration(seconds: -3)), 0);
      expect(sleepFadeVolume(const Duration(seconds: 5), fade: const Duration(seconds: 10)), closeTo(0.5, 1e-9));
    });

    test('note text rounds up', () {
      expect(sleepNoteFor(const Duration(minutes: 15)), 'Stops in 15 min');
      expect(sleepNoteFor(const Duration(minutes: 14, seconds: 30)), 'Stops in 15 min');
      expect(sleepNoteFor(const Duration(seconds: 61)), 'Stops in 2 min');
      expect(sleepNoteFor(const Duration(seconds: 30)), 'Stops in under 1 min');
      expect(sleepNoteFor(Duration.zero), 'Stopping...');
    });

    test('speed label', () {
      expect(speedLabel(1.0), '1x');
      expect(speedLabel(0.75), '0.75x');
      expect(speedLabel(1.25), '1.25x');
      expect(speedLabel(1.5), '1.5x');
      expect(speedLabel(2.0), '2x');
      expect(speedLabel(1.05), '1.05x');
    });
  });

  group('equalizer per output', () {
    test('route names and labels', () {
      expect(audioRouteFromName('bluetooth'), AudioRoute.bluetooth);
      expect(audioRouteFromName('wired'), AudioRoute.wired);
      expect(audioRouteFromName('speaker'), AudioRoute.speaker);
      expect(audioRouteFromName('whatever'), AudioRoute.speaker);
      expect(audioRouteFromName(null), AudioRoute.speaker);
      expect(AudioRoute.values.map(audioRouteLabel).toSet().length, AudioRoute.values.length);
    });

    test('profiles: save, load, switch, garbage', () {
      var p = const RouteProfiles().withEnabled(true).withRoute(AudioRoute.speaker, const EqSettings(enabled: true, presetId: 'rock', boostDb: 2));
      p = p.withRoute(AudioRoute.wired, const EqSettings(presetId: 'vocal'));
      final back = RouteProfiles.decode(p.encode());
      expect(back.enabled, isTrue);
      expect(back.of(AudioRoute.speaker)!.presetId, 'rock');
      expect(back.of(AudioRoute.speaker)!.boostDb, 2);
      expect(back.of(AudioRoute.speaker)!.enabled, isTrue);
      expect(back.of(AudioRoute.wired)!.presetId, 'vocal');
      expect(back.of(AudioRoute.bluetooth), isNull);
      expect(back.withEnabled(false).enabled, isFalse);
      expect(back.withEnabled(false).of(AudioRoute.speaker), isNotNull); // the settings are kept when the switch is off
      expect(RouteProfiles.decode('nope').enabled, isFalse);
      expect(RouteProfiles.decode(null).routes, isEmpty);
      expect(RouteProfiles.decode('{"e":true,"r":{"moon":"{}","speaker":5}}').routes, isEmpty);
    });
  });

  group('M3U playlists', () {
    test('safe file name', () {
      expect(safeFileName('Road/trip: 1?'), 'Road_trip_ 1_');
      expect(safeFileName(''), 'playlist');
      expect(safeFileName('..'), 'playlist');
      expect(safeFileName('a' * 100).length, 60);
    });

    test('build', () {
      expect(buildM3u('Mix', ['/m/a.mp3', '/m/b.flac']), '#EXTM3U\n#PLAYLIST:Mix\n#EXTINF:-1,a\n/m/a.mp3\n#EXTINF:-1,b\n/m/b.flac\n');
      expect(buildM3u('Two\nlines', []), '#EXTM3U\n#PLAYLIST:Two lines\n');
    });

    test('parse: relative, windows, file address, web streams, duplicates, name', () {
      final r = parseM3u(
        '#EXTM3U\n#PLAYLIST:Gym\n#EXTINF:-1,x\n/m/a.mp3\nsub/b.mp3\nC:\\Music\\c.mp3\nfile:///m/d%20e.mp3\nhttp://radio.example/stream\n/m/a.mp3\n',
        '/base',
      );
      expect(r.name, 'Gym');
      expect(r.paths, ['/m/a.mp3', '/base/sub/b.mp3', '/base/c.mp3', '/m/d e.mp3']);
      expect(r.skipped, 1);
    });

    test('parse: BOM, Windows line ends, empty', () {
      expect(parseM3u('\uFEFF#EXTM3U\r\n/m/x.mp3\r\n', '/b').paths, ['/m/x.mp3']);
      expect(parseM3u('', '/b').paths, isEmpty);
      expect(parseM3u('#EXTM3U\n#PLAYLIST:\n', '/b').name, isNull);
    });

    test('export then import gives the same songs', () {
      final text = buildM3u('Same', ['/m/Rock/a.mp3', '/m/Pop/b.mp3']);
      final r = parseM3u(text, '/elsewhere');
      expect(r.paths, ['/m/Rock/a.mp3', '/m/Pop/b.mp3']);
      expect(r.name, 'Same');
    });

    test('unique playlist names for imports', () {
      const empty = PlaylistStore();
      expect(uniquePlaylistName('Road', empty), 'Road');
      final one = empty.create('Road', 1);
      expect(uniquePlaylistName('Road', one), 'Road 2');
      final two = one.create('Road 2', 2);
      expect(uniquePlaylistName('road', two), 'road 3');
      expect(uniquePlaylistName('  ', empty), 'Imported playlist');
      expect(uniquePlaylistName('x' * 45, empty), 'x' * 40);
      final long = empty.create('x' * 40, 3);
      final n = uniquePlaylistName('x' * 45, long);
      expect(n, '${'x' * 38} 2');
      expect(n.length, 40);
    });
  });

  group('renaming a recording', () {
    test('final file name', () {
      expect(finalFileName('  Lecture  ', 'm4a'), 'Lecture.m4a');
      expect(finalFileName('Lecture.m4a', 'm4a'), 'Lecture.m4a');
      expect(finalFileName('LECTURE.M4A', 'm4a'), 'LECTURE.m4a');
      expect(finalFileName('Take 2', 'wav'), 'Take 2.wav');
    });

    test('messages', () {
      bool none(String _) => false;
      expect(validateNewFileName('Lecture', 'm4a', none), isNull);
      expect(validateNewFileName('Lecture.m4a', 'm4a', none), isNull);
      expect(validateNewFileName('', 'm4a', none), 'Write a name.');
      expect(validateNewFileName('   ', 'm4a', none), 'Write a name.');
      expect(validateNewFileName('.m4a', 'm4a', none), 'Write a name.');
      expect(validateNewFileName('a/b', 'm4a', none), contains('cannot contain'));
      expect(validateNewFileName('a:b', 'm4a', none), contains('cannot contain'));
      expect(validateNewFileName('what?', 'm4a', none), contains('cannot contain'));
      expect(validateNewFileName('.hidden', 'm4a', none), contains('dot'));
      expect(validateNewFileName('x' * 101, 'm4a', none), contains('100'));
      expect(validateNewFileName('Lecture', 'm4a', (n) => n == 'Lecture.m4a'), contains('already exists'));
      // its own present name is fine
      expect(validateNewFileName('Lecture', 'm4a', (n) => n == 'Lecture.m4a', currentName: 'Lecture.m4a'), isNull);
    });

    test('a renamed song keeps its history', () {
      final st = const MusicStats().played('/a.mp3', 5).moved('/a.mp3', '/b.mp3');
      expect(st.of('/b.mp3')!.playCount, 1);
      expect(st.of('/a.mp3'), isNull);
      final same = st.moved('/b.mp3', '/b.mp3');
      expect(same.of('/b.mp3')!.playCount, 1);
      expect(const MusicStats().moved('/x.mp3', '/y.mp3').map, isEmpty);
    });
  });

  test('native and screen files of session 32 are in place', () {
    expect(File('tool/templates/MainActivity.kt').readAsStringSync(), contains('"audioRoute"'));
    expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), contains('"audioRoute"'));
    expect(File('lib/features/viewer/audio_engine.dart').readAsStringSync(), contains('void sleepIn('));
    expect(File('lib/features/music/music_library_screen.dart').readAsStringSync(), contains("Tab(text: 'Browse')"));
    expect(File('lib/features/music/playlist_ui.dart').readAsStringSync(), contains('Import an M3U playlist file'));
  });
}
