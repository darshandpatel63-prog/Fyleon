import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/files/domain/file_item.dart';
import 'package:fyleon/features/files/domain/file_kind.dart';
import 'package:fyleon/features/music/music_logic.dart';

FileItem song(String name, {DateTime? added, DateTime? modified}) {
  final a = added ?? DateTime(2026, 11, 20, 9);
  return FileItem(path: '/m/$name', name: name, size: 10, modified: modified ?? a, added: a, kind: FileKind.audio);
}

void main() {
  final now = DateTime(2026, 11, 29, 12);

  group('added time with the Android media database', () {
    test('order: Fyleon time > media database > file time', () {
      final item = song('a.mp3', added: DateTime(2026, 11, 28, 8));
      final store = DateTime(2026, 11, 25, 7).millisecondsSinceEpoch;
      final fromStore = addedTimeOf(item, null, now, storeMs: store);
      expect(fromStore.source, TimeSource.mediaStore);
      expect(fromStore.time, DateTime(2026, 11, 25, 7));

      final rec = MusicRecord(addedAtMs: DateTime(2026, 11, 29, 10).millisecondsSinceEpoch, source: TimeSource.fyleonRecording);
      expect(addedTimeOf(item, rec, now, storeMs: store).source, TimeSource.fyleonRecording);

      expect(addedTimeOf(item, null, now).source, TimeSource.fileSystem);
      expect(addedTimeOf(item, null, now, storeMs: 0).source, TimeSource.fileSystem);
    });

    test('a bad media database time is ignored', () {
      final item = song('a.mp3', added: DateTime(2026, 11, 28, 8));
      expect(addedTimeOf(item, null, now, storeMs: DateTime(1999).millisecondsSinceEpoch).source, TimeSource.fileSystem);
      expect(addedTimeOf(item, null, now, storeMs: DateTime(2040).millisecondsSinceEpoch).source, TimeSource.fileSystem);
    });

    test('songs are grouped and sorted by the media database time', () {
      final a = Song(song('a.mp3', added: DateTime(2026, 1, 1)), storeAddedMs: DateTime(2026, 11, 29, 9).millisecondsSinceEpoch);
      final b = Song(song('b.mp3', added: DateTime(2026, 11, 28)), storeAddedMs: DateTime(2026, 11, 28, 9).millisecondsSinceEpoch);
      final c = Song(song('c.mp3', added: DateTime(2026, 11, 27)));
      expect([for (final s in sortSongs([c, b, a], MusicSort.recentlyAdded, now)) s.item.name], ['a.mp3', 'b.mp3', 'c.mp3']);
      final g = groupSongsByDay([a, b, c], now);
      expect([for (final x in g) x.label], ['Today', 'Yesterday', '27 Nov 2026']);
    });

    test('label says where the time comes from', () {
      expect(sourceLabel(TimeSource.mediaStore), contains('media database'));
    });
  });

  group('continue where the music stopped', () {
    const q = SavedQueue(paths: ['/a.mp3', '/b.mp3', '/c.mp3'], index: 1, positionMs: 42000);

    test('round trip and garbage', () {
      final back = SavedQueue.decode(q.encode())!;
      expect(back.paths, ['/a.mp3', '/b.mp3', '/c.mp3']);
      expect(back.index, 1);
      expect(back.positionMs, 42000);
      expect(back.currentPath, '/b.mp3');
      expect(SavedQueue.decode('nope'), isNull);
      expect(SavedQueue.decode(null), isNull);
      expect(SavedQueue.decode('{"p":[]}'), isNull);
      expect(SavedQueue.decode('{"p":["/x.mp3"],"i":9,"t":-5}')!.index, 0);
      expect(SavedQueue.decode('{"p":["/x.mp3"],"i":9,"t":-5}')!.positionMs, 0);
    });

    test('songs that are gone are dropped', () {
      final r = q.onlyExisting((p) => p != '/a.mp3')!;
      expect(r.paths, ['/b.mp3', '/c.mp3']);
      expect(r.currentPath, '/b.mp3');
      expect(r.positionMs, 42000);
    });

    test('the playing song is gone: position dropped, nothing invented', () {
      final r = q.onlyExisting((p) => p != '/b.mp3')!;
      expect(r.paths, ['/a.mp3', '/c.mp3']);
      expect(r.positionMs, 0);
      expect(q.onlyExisting((_) => false), isNull);
    });

    test('a long queue is trimmed around the current song', () {
      final paths = [for (var i = 0; i < 2000; i++) '/s$i.mp3'];
      final t = SavedQueue(paths: paths, index: 1500, positionMs: 5).trimmed(max: 600);
      expect(t.paths.length, 600);
      expect(t.currentPath, '/s1500.mp3');
      final small = SavedQueue(paths: ['/a.mp3'], index: 0).trimmed();
      expect(small.paths.length, 1);
      final start = SavedQueue(paths: paths, index: 3).trimmed(max: 600);
      expect(start.paths.first, '/s0.mp3');
      expect(start.currentPath, '/s3.mp3');
    });
  });

  group('A-B repeat', () {
    test('needs A then a later B', () {
      var ab = AbLoop.none;
      expect(ab.active, isFalse);
      ab = ab.setB(const Duration(seconds: 30)); // B without A is ignored
      expect(ab.b, isNull);
      ab = ab.setA(const Duration(seconds: 10));
      expect(ab.active, isFalse);
      ab = ab.setB(const Duration(seconds: 10)); // less than 1 s after A
      expect(ab.b, isNull);
      ab = ab.setB(const Duration(seconds: 30));
      expect(ab.active, isTrue);
      expect(ab.label(), 'A 0:10 - B 0:30');
    });

    test('jumps back to A when B is reached', () {
      const ab = AbLoop(a: Duration(seconds: 10), b: Duration(seconds: 30));
      expect(ab.seekTarget(const Duration(seconds: 20)), isNull);
      expect(ab.seekTarget(const Duration(seconds: 30)), const Duration(seconds: 10));
      expect(ab.seekTarget(const Duration(seconds: 31)), const Duration(seconds: 10));
      expect(AbLoop.none.seekTarget(const Duration(seconds: 99)), isNull);
    });

    test('moving A after B removes B', () {
      const ab = AbLoop(a: Duration(seconds: 10), b: Duration(seconds: 30));
      expect(ab.setA(const Duration(seconds: 40)).b, isNull);
      expect(ab.setA(const Duration(seconds: 20)).b, const Duration(seconds: 30));
      expect(AbLoop.none.label(), 'A-B repeat');
    });
  });

  test('songs with the same time always come in the same order (queue = list)', () {
    final t = DateTime(2026, 11, 28, 9);
    final songs = [for (final n in ['c.mp3', 'a.mp3', 'b.mp3']) Song(song(n, added: t))];
    final first = [for (final s in sortSongs(songs, MusicSort.recentlyAdded, now)) s.item.name];
    final again = [for (final s in sortSongs(sortSongs(songs, MusicSort.recentlyAdded, now), MusicSort.recentlyAdded, now)) s.item.name];
    expect(first, ['a.mp3', 'b.mp3', 'c.mp3']);
    expect(again, first);
    final grouped = groupSongsByDay(songs, now);
    expect([for (final s in grouped.single.songs) s.item.name], first);
    expect([for (final s in sortSongs(songs, MusicSort.mostPlayed, now)) s.item.name], ['a.mp3', 'b.mp3', 'c.mp3']);
  });

  test('native side has the media database query', () {
    expect(File('tool/templates/MainActivity.kt').readAsStringSync(), contains('"audioDates"'));
    expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), contains('"audioDates"'));
  });
}
