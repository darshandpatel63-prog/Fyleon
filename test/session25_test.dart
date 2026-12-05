import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide clock;
import 'package:fyleon/core/native/native_bridge.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/files/domain/file_item.dart';
import 'package:fyleon/features/files/domain/file_kind.dart';
import 'package:fyleon/features/music/music_logic.dart';
import 'package:fyleon/features/recorder/recorder_logic.dart';
import 'package:fyleon/features/widgets/widget_routes.dart';

FileItem song(String name, {DateTime? added, DateTime? modified, int size = 1000, String dir = '/m/Music'}) {
  final a = added ?? DateTime(2026, 11, 20, 9);
  return FileItem(path: '$dir/$name', name: name, size: size, modified: modified ?? a, added: a, kind: FileKind.audio);
}

void main() {
  final now = DateTime(2026, 11, 29, 12, 0);

  group('music dates', () {
    test('Today / Yesterday / exact date', () {
      expect(dayLabel(DateTime(2026, 11, 29, 0, 1), now), 'Today');
      expect(dayLabel(DateTime(2026, 11, 28, 23, 59), now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 11, 27, 10), now), '27 Nov 2026');
      // yesterday across a month border
      expect(dayLabel(DateTime(2026, 11, 30, 22), DateTime(2026, 12, 1, 9)), 'Yesterday');
    });

    test('time and combined labels', () {
      expect(timeLabel(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(timeLabel(DateTime(2026, 1, 1, 12, 0)), '12:00 PM');
      expect(timeLabel(DateTime(2026, 1, 1, 13, 7)), '1:07 PM');
      expect(timeLabel(DateTime(2026, 1, 1, 10, 13)), '10:13 AM');
      expect(dateTimeLabel(DateTime(2026, 11, 29, 10, 13), now), 'Today · 10:13 AM');
      expect(dateTimeLabel(DateTime(2026, 11, 28, 19, 42), now), 'Yesterday · 7:42 PM');
      expect(dateTimeLabel(DateTime(2026, 11, 20, 11, 5), now), '20 Nov 2026 · 11:05 AM');
      expect(dateTimeLabel(null, now), 'Date unavailable');
      expect(fullDateTime(DateTime(2026, 11, 28, 11, 5)), '28 Nov 2026 · 11:05 AM');
      expect(fullDateTime(null), 'Date unavailable');
    });

    test('added time: Fyleon time wins, bad file times are never invented', () {
      final rec = MusicRecord(addedAtMs: DateTime(2026, 11, 29, 10).millisecondsSinceEpoch, source: TimeSource.fyleonRecording);
      final r = addedTimeOf(song('a.m4a', added: DateTime(2020, 1, 1)), rec, now);
      expect(r.source, TimeSource.fyleonRecording);
      expect(r.time, DateTime(2026, 11, 29, 10));

      final plain = addedTimeOf(song('b.mp3', added: DateTime(2026, 11, 28, 8)), null, now);
      expect(plain.source, TimeSource.fileSystem);
      expect(plain.time, DateTime(2026, 11, 28, 8));

      // added time is the epoch (unknown) -> falls back to the modified time
      final fallback = addedTimeOf(song('c.mp3', added: DateTime(1970), modified: DateTime(2026, 5, 5, 5)), null, now);
      expect(fallback.time, DateTime(2026, 5, 5, 5));
      // a time far in the future is not believed
      final future = addedTimeOf(song('d.mp3', added: DateTime(2035), modified: DateTime(2026, 5, 5, 5)), null, now);
      expect(future.time, DateTime(2026, 5, 5, 5));
      // nothing believable at all
      final none = addedTimeOf(song('e.mp3', added: DateTime(1970), modified: DateTime(1970)), null, now);
      expect(none.time, isNull);
      expect(none.source, TimeSource.unknown);
      // a play-only record without a Fyleon time never replaces the file time
      final onlyPlayed = addedTimeOf(song('f.mp3', added: DateTime(2026, 11, 1)), const MusicRecord(lastPlayedMs: 5, playCount: 1), now);
      expect(onlyPlayed.source, TimeSource.fileSystem);
    });

    test('grouping: Today, Yesterday, unknown at the end, newest first', () {
      final songs = [
        Song(song('old.mp3', added: DateTime(2026, 11, 28, 20))),
        Song(song('t1.mp3', added: DateTime(2026, 11, 29, 8))),
        Song(song('t2.mp3', added: DateTime(2026, 11, 29, 10))),
        Song(song('x.mp3', added: DateTime(1970), modified: DateTime(1970))),
        Song(song('older.mp3', added: DateTime(2026, 11, 10, 7))),
      ];
      final g = groupSongsByDay(songs, now);
      expect([for (final x in g) x.label], ['Today', 'Yesterday', '10 Nov 2026', 'Date unavailable']);
      expect([for (final s in g.first.songs) s.item.name], ['t2.mp3', 't1.mp3']);
    });
  });

  group('music stats', () {
    test('played, stamped, round trip, garbage', () {
      var st = const MusicStats();
      st = st.played('/a.mp3', 100).played('/a.mp3', 200);
      expect(st.of('/a.mp3')!.playCount, 2);
      expect(st.of('/a.mp3')!.lastPlayedMs, 200);
      st = st.stamped('/a.mp3', TimeSource.fyleonRecording, 300);
      expect(st.of('/a.mp3')!.addedAtMs, 300);
      // a Fyleon time is never overwritten by a later, less meaningful one
      final again = st.stamped('/a.mp3', TimeSource.fyleonImport, 999);
      expect(again.of('/a.mp3')!.addedAtMs, 300);
      expect(again.of('/a.mp3')!.source, TimeSource.fyleonRecording);
      final back = MusicStats.decode(st.encode());
      expect(back.of('/a.mp3')!.playCount, 2);
      expect(back.of('/a.mp3')!.source, TimeSource.fyleonRecording);
      expect(MusicStats.decode('not json').map, isEmpty);
      expect(MusicStats.decode(null).map, isEmpty);
      expect(st.without('/a.mp3').of('/a.mp3'), isNull);
    });

    test('keeps at most 2000 records', () {
      var st = const MusicStats();
      for (var i = 0; i < 2100; i++) {
        st = st.played('/s$i.mp3', i + 1);
      }
      expect(st.map.length, 2000);
      expect(st.of('/s2099.mp3'), isNotNull);
      expect(st.of('/s0.mp3'), isNull);
    });
  });

  group('music sort, search, folders', () {
    final a = Song(song('b_song.mp3', size: 5, dir: '/m/Rock', added: DateTime(2026, 11, 1)), artist: 'Zed');
    final b = Song(song('A_song.mp3', size: 50, dir: '/m/Pop', added: DateTime(2026, 11, 3)), title: 'Alpha');
    final c = Song(song('c_song.mp3', size: 9, dir: '/m/Pop', added: DateTime(2026, 11, 2)), record: const MusicRecord(lastPlayedMs: 10, playCount: 7));

    List<String> names(List<Song> l) => [for (final s in l) s.item.name];

    test('sorts', () {
      expect(names(sortSongs([a, b, c], MusicSort.recentlyAdded, now)), ['A_song.mp3', 'c_song.mp3', 'b_song.mp3']);
      expect(names(sortSongs([a, b, c], MusicSort.oldestAdded, now)), ['b_song.mp3', 'c_song.mp3', 'A_song.mp3']);
      expect(names(sortSongs([a, b, c], MusicSort.titleAz, now)), ['A_song.mp3', 'b_song.mp3', 'c_song.mp3']);
      expect(names(sortSongs([a, b, c], MusicSort.titleZa, now)), ['c_song.mp3', 'b_song.mp3', 'A_song.mp3']);
      expect(names(sortSongs([a, b, c], MusicSort.largest, now)), ['A_song.mp3', 'c_song.mp3', 'b_song.mp3']);
      expect(names(sortSongs([a, b, c], MusicSort.mostPlayed, now)).first, 'c_song.mp3');
      expect(names(sortSongs([a, b, c], MusicSort.recentlyPlayed, now)).first, 'c_song.mp3');
    });

    test('oldest first keeps unknown dates at the end', () {
      final u = Song(song('u.mp3', added: DateTime(1970), modified: DateTime(1970)));
      expect(names(sortSongs([u, a, b], MusicSort.oldestAdded, now)).last, 'u.mp3');
    });

    test('search looks at title, artist, file name and folder', () {
      expect(songMatches(a, 'zed'), isTrue);
      expect(songMatches(b, 'alpha'), isTrue);
      expect(songMatches(a, 'rock'), isTrue);
      expect(songMatches(c, 'C_SONG'), isTrue);
      expect(songMatches(a, 'nothing here'), isFalse);
      expect(songMatches(a, '  '), isTrue);
    });

    test('folders: biggest first', () {
      final f = songFolders([a, b, c]);
      expect(f.first.path, '/m/Pop');
      expect(f.first.count, 2);
      expect(f.last.path, '/m/Rock');
    });

    test('title falls back to the file name', () {
      expect(a.displayTitle, 'b_song');
      expect(b.displayTitle, 'Alpha');
      expect(titleFromFileName('My Song.mp3'), 'My Song');
    });
  });

  group('player helpers', () {
    test('seekBy stays inside the song', () {
      const d = Duration(seconds: 100);
      expect(seekBy(const Duration(seconds: 50), 10, d), const Duration(seconds: 60));
      expect(seekBy(const Duration(seconds: 50), -10, d), const Duration(seconds: 40));
      expect(seekBy(const Duration(seconds: 5), -10, d), Duration.zero);
      expect(seekBy(const Duration(seconds: 95), 10, d), d);
      expect(seekBy(const Duration(seconds: 95), 10, Duration.zero), const Duration(seconds: 105));
    });

    test('clock and technical labels', () {
      expect(clock(const Duration(seconds: 187)), '3:07');
      expect(clock(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
      expect(bitrateLabel(128000), '128 kbps');
      expect(bitrateLabel(1411000), '1.4 Mbps');
      expect(bitrateLabel(0), '');
      expect(sampleRateLabel(44100), '44.1 kHz');
      expect(sampleRateLabel(48000), '48 kHz');
      expect(sampleRateLabel(null), '');
      expect(channelsLabel(1), 'Mono');
      expect(channelsLabel(2), 'Stereo');
      expect(channelsLabel(6), '6 channels');
      expect(channelsLabel(null), '');
    });

    test('speed list has 1.0x and 10 s buttons exist as +-10', () {
      expect(musicSpeeds, contains(1.0));
      expect(musicSpeeds.first, lessThan(1.0));
    });

    test('native ad slots: short screens drop them first, never more than 2', () {
      expect(playerNativeSlots(height: 500, configuredMax: 2), 0);
      expect(playerNativeSlots(height: 700, configuredMax: 2), 1);
      expect(playerNativeSlots(height: 700, configuredMax: 1), 1);
      expect(playerNativeSlots(height: 1000, configuredMax: 2), 2);
      expect(playerNativeSlots(height: 1000, configuredMax: 5), 2);
      expect(playerNativeSlots(height: 1000, configuredMax: 0), 0);
    });

    test('AudioTags.fromMap keeps only what the file says', () {
      final t = AudioTags.fromMap({'title': ' Hello ', 'artist': '', 'durationMs': 200000, 'bitrate': 0, 'sampleRate': 44100, 'channels': 2, 'hasArt': true});
      expect(t.title, 'Hello');
      expect(t.artist, isNull);
      expect(t.durationMs, 200000);
      expect(t.bitrate, 0);
      expect(t.sampleRate, 44100);
      expect(t.hasArt, isTrue);
      expect(t.duration, const Duration(milliseconds: 200000));
    });

    test('remote settings for the music screens', () {
      expect(RemoteSettings.fromJson({}).musicNativeSlots, 1);
      expect(RemoteSettings.fromJson({}).musicBannerEnabled, isTrue);
      expect(RemoteSettings.fromJson({'ads': {'musicNativeSlots': 9}}).musicNativeSlots, 2);
      expect(RemoteSettings.fromJson({'ads': {'musicNativeSlots': -3}}).musicNativeSlots, 0);
      expect(RemoteSettings.fromJson({'ads': {'musicBanner': false}}).musicBannerEnabled, isFalse);
      final back = RemoteSettings.fromJson(const RemoteSettings(musicNativeSlots: 2, musicListNativeEnabled: false).toJson());
      expect(back.musicNativeSlots, 2);
      expect(back.musicListNativeEnabled, isFalse);
    });
  });

  group('voice recorder logic', () {
    test('file names', () {
      expect(recordingFileName(DateTime(2026, 11, 29, 10, 13, 5), 'm4a'), 'Recording 2026-11-29 10-13-05.m4a');
      expect(workingFileName(DateTime.fromMillisecondsSinceEpoch(123), 'wav'), '.recording_123.wav');
    });

    test('level meter maths', () {
      expect(levelFromDb(-80), 0);
      expect(levelFromDb(-60), 0);
      expect(levelFromDb(-30), closeTo(0.5, 1e-9));
      expect(levelFromDb(0), 1);
      expect(levelFromDb(6), 1);
      expect(levelFromDb(double.nan), 0);
    });

    test('profiles describe what is really recorded', () {
      final std = profileById('standard');
      expect(std.summary, 'AAC · 96 kbps · 44.1 kHz · mono');
      expect(std.extension, 'm4a');
      expect(std.bytesPerMinute, 720000);
      expect(sizePerMinute(std), 'about 0.7 MB per minute');
      final studio = profileById('studio');
      expect(studio.summary, 'WAV 16-bit · 48 kHz · stereo');
      expect(studio.extension, 'wav');
      expect(studio.bytesPerMinute, 11520000);
      expect(sizePerMinute(studio), 'about 11 MB per minute');
      expect(profileById('does-not-exist').id, 'standard');
      expect(recordProfiles.map((p) => p.id).toSet().length, recordProfiles.length);
    });

    test('clock and meter history', () {
      expect(recordClock(const Duration(seconds: 7)), '0:07');
      expect(recordClock(const Duration(minutes: 12, seconds: 3)), '12:03');
      expect(recordClock(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
      var l = <double>[];
      for (var i = 0; i < 100; i++) {
        l = pushLevel(l, i / 100, max: 10);
      }
      expect(l.length, 10);
      expect(l.last, 0.99);
    });
  });

  group('home-screen widgets', () {
    test('route names', () {
      expect(widgetRouteFromName('video'), WidgetRoute.video);
      expect(widgetRouteFromName('gallery'), WidgetRoute.gallery);
      expect(widgetRouteFromName('music'), WidgetRoute.music);
      expect(widgetRouteFromName('recorder'), WidgetRoute.recorder);
      expect(widgetRouteFromName('gps_camera'), WidgetRoute.gpsCamera);
      expect(widgetRouteFromName('nope'), isNull);
      expect(widgetRouteFromName(null), isNull);
    });

    test('five widgets are offered and their pictures exist', () {
      expect(fyleonWidgets.map((w) => w.name), ['video', 'gallery', 'music', 'recorder', 'gps_camera']);
      for (final w in fyleonWidgets) {
        expect(File(w.asset).existsSync(), isTrue, reason: w.asset);
      }
    });

    final kotlin = File('tool/templates/MainActivity.kt').readAsStringSync();
    final widgetsKt = File('tool/templates/widgets/FyleonShortcutWidgets.kt').readAsStringSync();
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('native side maps every action to the route the Dart side knows', () {
      const pairs = {
        'FYLEON_ACTION_VIDEO': '"video"',
        'FYLEON_ACTION_GALLERY': '"gallery"',
        'FYLEON_ACTION_MUSIC': '"music"',
        'FYLEON_ACTION_RECORDER': '"recorder"',
        'FYLEON_ACTION_GPS_CAMERA': '"gps_camera"',
      };
      pairs.forEach((action, route) {
        expect(kotlin, contains('$action -> $route'));
        // the Dart enum accepts the same name
        expect(widgetRouteFromName(route.replaceAll('"', '')), isNotNull);
      });
    });

    test('each widget has a class, a receiver, an info file, a preview and a Fyleon-logo picture', () {
      const classes = {'video': 'VideoWidget', 'gallery': 'GalleryWidget', 'music': 'MusicWidget', 'recorder': 'RecorderWidget'};
      classes.forEach((name, cls) {
        expect(widgetsKt, contains('class $cls : FyleonShortcutWidget()'));
        expect(manifest, contains('android:name=".$cls"'));
        final info = File('tool/templates/widgets/res/xml/fyleon_widget_${name}_info.xml').readAsStringSync();
        expect(info, contains('@drawable/widget_${name}_preview'));
        expect(info, contains('android:updatePeriodMillis="0"'));
        expect(File('tool/templates/widgets/res/drawable-nodpi/widget_${name}_preview.png').existsSync(), isTrue);
        expect(File('tool/templates/widgets/res/drawable-nodpi/ic_widget_$name.png').existsSync(), isTrue);
        expect(File('android/app/src/main/res/drawable-nodpi/ic_widget_$name.png').existsSync(), isTrue);
        expect(File('android/app/src/main/res/xml/fyleon_widget_${name}_info.xml').existsSync(), isTrue);
      });
    });

    test('the GPS Camera widget is still there and untouched by the new code', () {
      expect(manifest, contains('android:name=".GpsCameraWidget"'));
      expect(File('tool/templates/gps_camera/GpsCameraWidget.kt').existsSync(), isTrue);
      expect(File('android/app/src/main/kotlin/com/fyleon/app/GpsCameraWidget.kt').readAsStringSync(), contains('FYLEON_ACTION_GPS_CAMERA'));
      expect(widgetsKt.contains('GpsCameraWidget'), isFalse);
    });

    test('the microphone is optional hardware and the permission is declared', () {
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
      expect(manifest, contains('android.hardware.microphone'));
    });

    test('committed android Kotlin = template', () {
      expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), kotlin);
      expect(File('android/app/src/main/kotlin/com/fyleon/app/FyleonShortcutWidgets.kt').readAsStringSync(), widgetsKt);
    });
  });
}
