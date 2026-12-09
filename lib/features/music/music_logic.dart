import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../files/domain/file_item.dart';

/// Pure Music logic (Session 25, unit tested): dates, grouping, sorting, search, play history.

/// Where a time stamp comes from. Blueprint 13.1: never present a guess as a fact.
enum TimeSource { fyleonRecording, fyleonImport, mediaStore, fileSystem, unknown }

const musicSpeeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// "Today", "Yesterday" or "28 Nov 2026" in the phone's local calendar (daylight-saving safe: compares y/m/d only).
String dayLabel(DateTime t, DateTime now) {
  final local = t.toLocal();
  final n = now.toLocal();
  if (_sameDay(local, n)) return 'Today';
  if (_sameDay(local, DateTime(n.year, n.month, n.day - 1))) return 'Yesterday';
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

/// "10:13 AM"
String timeLabel(DateTime t) {
  final l = t.toLocal();
  final h12 = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final mm = l.minute.toString().padLeft(2, '0');
  return '$h12:$mm ${l.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today · 10:13 AM", "Yesterday · 7:42 PM", "28 Nov 2026 · 11:05 AM" or "Date unavailable".
String dateTimeLabel(DateTime? t, DateTime now) => t == null ? 'Date unavailable' : '${dayLabel(t, now)} · ${timeLabel(t)}';

/// Always the full date and time (details sheet): "28 Nov 2026 · 11:05 AM".
String fullDateTime(DateTime? t) {
  if (t == null) return 'Date unavailable';
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year} · ${timeLabel(l)}';
}

/// Title shown when the file has no title tag: the file name without its extension.
String titleFromFileName(String name) {
  final base = p.basenameWithoutExtension(name).trim();
  return base.isEmpty ? name : base;
}

/// Plays, history and the Fyleon-owned time stamp of one song.
class MusicRecord {
  const MusicRecord({this.addedAtMs, this.source = TimeSource.unknown, this.lastPlayedMs, this.playCount = 0});

  /// Time Fyleon itself knows (a recording made in Fyleon or a file imported by Fyleon). Null for ordinary files.
  final int? addedAtMs;
  final TimeSource source;
  final int? lastPlayedMs;
  final int playCount;

  MusicRecord played(int nowMs) => MusicRecord(addedAtMs: addedAtMs, source: source, lastPlayedMs: nowMs, playCount: playCount + 1);

  Map<String, Object?> toJson() => {
        if (addedAtMs != null) 'a': addedAtMs,
        's': source.name,
        if (lastPlayedMs != null) 'l': lastPlayedMs,
        'n': playCount,
      };

  static MusicRecord fromJson(Map<String, Object?> m) {
    final s = m['s'];
    return MusicRecord(
      addedAtMs: m['a'] is num ? (m['a'] as num).toInt() : null,
      source: TimeSource.values.firstWhere((e) => e.name == s, orElse: () => TimeSource.unknown),
      lastPlayedMs: m['l'] is num ? (m['l'] as num).toInt() : null,
      playCount: m['n'] is num ? (m['n'] as num).toInt() : 0,
    );
  }
}

/// path -> record. JSON in SharedPreferences (newest 2000 by last activity).
class MusicStats {
  const MusicStats([this.map = const {}]);

  final Map<String, MusicRecord> map;

  MusicRecord? of(String path) => map[path];

  MusicStats withRecord(String path, MusicRecord r) {
    final next = Map<String, MusicRecord>.from(map)..[path] = r;
    if (next.length > 2000) {
      final keys = next.keys.toList()..sort((a, b) => _activity(next[b]!).compareTo(_activity(next[a]!)));
      for (final k in keys.skip(2000)) {
        next.remove(k);
      }
    }
    return MusicStats(next);
  }

  MusicStats played(String path, int nowMs) => withRecord(path, (map[path] ?? const MusicRecord()).played(nowMs));

  /// Marks a file as added by Fyleon (recording / import) at [nowMs]. Never overwrites an existing Fyleon time (blueprint 13.4).
  MusicStats stamped(String path, TimeSource source, int nowMs) {
    final old = map[path];
    if (old?.addedAtMs != null) return this;
    return withRecord(path, MusicRecord(addedAtMs: nowMs, source: source, lastPlayedMs: old?.lastPlayedMs, playCount: old?.playCount ?? 0));
  }

  MusicStats without(String path) => MusicStats(Map<String, MusicRecord>.from(map)..remove(path));

  /// The history and Fyleon time of a song that was renamed / moved: they follow the file to its new path.
  MusicStats moved(String oldPath, String newPath) {
    final r = map[oldPath];
    if (r == null || oldPath == newPath) return this;
    final next = Map<String, MusicRecord>.from(map)
      ..remove(oldPath)
      ..[newPath] = r;
    return MusicStats(next);
  }

  static int _activity(MusicRecord r) => [r.addedAtMs ?? 0, r.lastPlayedMs ?? 0].reduce((a, b) => a > b ? a : b);

  String encode() => jsonEncode({for (final e in map.entries) e.key: e.value.toJson()});

  static MusicStats decode(String? raw) {
    if (raw == null || raw.isEmpty) return const MusicStats();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const MusicStats();
      final out = <String, MusicRecord>{};
      for (final e in j.entries) {
        if (e.value is Map) out[e.key as String] = MusicRecord.fromJson((e.value as Map).cast<String, Object?>());
      }
      return MusicStats(out);
    } catch (_) {
      return const MusicStats();
    }
  }
}

/// The time to show as "added". Order: a Fyleon time (recording / import) > the Android media database (DATE_ADDED) >
/// the file's own time on the phone. A time in the future or before 2000 is treated as unknown, never invented.
({DateTime? time, TimeSource source}) addedTimeOf(FileItem item, MusicRecord? rec, DateTime now, {int? storeMs}) {
  bool ok(DateTime t) => t.year >= 2000 && !t.isAfter(now.add(const Duration(days: 1)));
  final a = rec?.addedAtMs;
  if (a != null && (rec!.source == TimeSource.fyleonRecording || rec.source == TimeSource.fyleonImport)) {
    return (time: DateTime.fromMillisecondsSinceEpoch(a), source: rec.source);
  }
  if (storeMs != null && storeMs > 0) {
    final t = DateTime.fromMillisecondsSinceEpoch(storeMs);
    if (ok(t)) return (time: t, source: TimeSource.mediaStore);
  }
  if (ok(item.added)) return (time: item.added, source: TimeSource.fileSystem);
  if (ok(item.modified)) return (time: item.modified, source: TimeSource.fileSystem);
  return (time: null, source: TimeSource.unknown);
}

String sourceLabel(TimeSource s) => switch (s) {
      TimeSource.fyleonRecording => 'Recorded in Fyleon',
      TimeSource.fyleonImport => 'Added to Fyleon',
      TimeSource.mediaStore => 'Added to this phone (Android media database)',
      TimeSource.fileSystem => 'File time on this phone',
      TimeSource.unknown => 'Unknown',
    };

enum MusicSort { recentlyAdded, oldestAdded, titleAz, titleZa, recentlyPlayed, mostPlayed, largest, longestName }

String musicSortLabel(MusicSort s) => switch (s) {
      MusicSort.recentlyAdded => 'Recently added',
      MusicSort.oldestAdded => 'Oldest added',
      MusicSort.titleAz => 'Title A-Z',
      MusicSort.titleZa => 'Title Z-A',
      MusicSort.recentlyPlayed => 'Recently played',
      MusicSort.mostPlayed => 'Most played',
      MusicSort.largest => 'Largest',
      MusicSort.longestName => 'Longest name',
    };

/// A song of the library: the file, its optional tags (filled lazily) and its history.
class Song {
  const Song(this.item, {this.title, this.artist, this.album, this.record, this.storeAddedMs, this.trackNo});

  final FileItem item;
  final String? title;
  final String? artist;
  final String? album;
  final MusicRecord? record;

  /// DATE_ADDED from the Android media database in milliseconds (null = not known).
  final int? storeAddedMs;

  /// Track number from the tag ("3" or "3/12" -> 3), null when unknown.
  final int? trackNo;

  String get displayTitle => title ?? titleFromFileName(item.name);
  String get folder => p.basename(p.dirname(item.path));

  Song copyWith({String? title, String? artist, String? album, MusicRecord? record}) =>
      Song(item, title: title ?? this.title, artist: artist ?? this.artist, album: album ?? this.album, record: record ?? this.record, storeAddedMs: storeAddedMs, trackNo: trackNo);
}

List<Song> sortSongs(Iterable<Song> songs, MusicSort sort, DateTime now) {
  final list = songs.toList();
  int ms(Song s) => addedTimeOf(s.item, s.record, now, storeMs: s.storeAddedMs).time?.millisecondsSinceEpoch ?? 0;
  int cmpTitle(Song a, Song b) => a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
  final int Function(Song, Song) primary = switch (sort) {
    MusicSort.recentlyAdded => (a, b) => ms(b).compareTo(ms(a)),
    MusicSort.oldestAdded => (a, b) {
        // unknown dates stay at the end in both directions
        final x = ms(a), y = ms(b);
        if (x == 0 && y != 0) return 1;
        if (y == 0 && x != 0) return -1;
        return x.compareTo(y);
      },
    MusicSort.titleAz => cmpTitle,
    MusicSort.titleZa => (a, b) => cmpTitle(b, a),
    MusicSort.recentlyPlayed => (a, b) => (b.record?.lastPlayedMs ?? 0).compareTo(a.record?.lastPlayedMs ?? 0),
    MusicSort.mostPlayed => (a, b) => (b.record?.playCount ?? 0).compareTo(a.record?.playCount ?? 0),
    MusicSort.largest => (a, b) => b.item.size.compareTo(a.item.size),
    MusicSort.longestName => (a, b) => b.item.name.length.compareTo(a.item.name.length),
  };
  // ties are broken by the path, so the order is always the same (the queue must match what the list shows)
  list.sort((a, b) {
    final c = primary(a, b);
    return c != 0 ? c : a.item.path.compareTo(b.item.path);
  });
  return list;
}

class DayGroup {
  const DayGroup(this.label, this.songs);

  final String label;
  final List<Song> songs;
}

/// Newest day first (Today, Yesterday, exact dates); songs with an unknown date go to "Date unavailable" at the end.
/// Songs inside a day are newest first.
List<DayGroup> groupSongsByDay(Iterable<Song> songs, DateTime now) {
  final byDay = <String, List<Song>>{};
  final order = <String>[];
  final unknown = <Song>[];
  final sorted = sortSongs(songs, MusicSort.recentlyAdded, now);
  for (final s in sorted) {
    final t = addedTimeOf(s.item, s.record, now, storeMs: s.storeAddedMs).time;
    if (t == null) {
      unknown.add(s);
      continue;
    }
    final label = dayLabel(t, now);
    if (!byDay.containsKey(label)) order.add(label);
    byDay.putIfAbsent(label, () => []).add(s);
  }
  return [
    for (final l in order) DayGroup(l, byDay[l]!),
    if (unknown.isNotEmpty) DayGroup('Date unavailable', unknown),
  ];
}

/// Title, artist, album, file name and folder (blueprint 5.2). Case-insensitive; empty query = everything.
bool songMatches(Song s, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return [s.displayTitle, s.artist, s.album, s.item.name, s.folder].any((x) => x != null && x.toLowerCase().contains(q));
}

/// Folders that contain songs, biggest first.
List<({String path, int count})> songFolders(Iterable<Song> songs) {
  final count = <String, int>{};
  for (final s in songs) {
    final d = p.dirname(s.item.path);
    count[d] = (count[d] ?? 0) + 1;
  }
  final out = [for (final e in count.entries) (path: e.key, count: e.value)];
  out.sort((a, b) {
    final c = b.count.compareTo(a.count);
    return c != 0 ? c : p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase());
  });
  return out;
}

/// Seek by [seconds] inside 0..[duration] (10 second buttons).
Duration seekBy(Duration position, int seconds, Duration duration) {
  final t = position + Duration(seconds: seconds);
  if (t < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && t > duration) return duration;
  return t;
}

/// "3:07" or "1:02:09"
String clock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

/// "128 kbps" / "1.4 Mbps"; empty when unknown.
String bitrateLabel(int bps) {
  if (bps <= 0) return '';
  if (bps >= 1000000) return '${(bps / 1000000).toStringAsFixed(1)} Mbps';
  return '${(bps / 1000).round()} kbps';
}

/// "44.1 kHz"; empty when unknown.
String sampleRateLabel(int? hz) {
  if (hz == null || hz <= 0) return '';
  final k = hz / 1000;
  return '${k == k.roundToDouble() ? k.toStringAsFixed(0) : k.toStringAsFixed(1)} kHz';
}

String channelsLabel(int? c) => switch (c) { null => '', 1 => 'Mono', 2 => 'Stereo', _ => '$c channels' };

/// Slot policy for the player screen (blueprint 4.8): at most two large native ads, never more than configured.
/// The ads live in the scrolling middle part (controls are pinned), so a short screen simply drops them first.
/// [height] = free height under the toolbar in logical pixels.
int playerNativeSlots({required double height, required int configuredMax}) {
  if (configuredMax <= 0) return 0;
  final cap = configuredMax > 2 ? 2 : configuredMax;
  if (height < 640) return 0;
  if (height < 900) return 1;
  return cap;
}


/// Session 27: where the music stopped, so Fyleon can offer "Continue" after a restart. Pure (unit tested).
class SavedQueue {
  const SavedQueue({required this.paths, required this.index, this.positionMs = 0});

  final List<String> paths;
  final int index;
  final int positionMs;

  String get currentPath => paths[index.clamp(0, paths.length - 1)];

  String encode() => jsonEncode({'p': paths, 'i': index, 't': positionMs});

  static SavedQueue? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['p'] is! List) return null;
      final paths = [for (final v in j['p'] as List) if (v is String && v.isNotEmpty) v];
      if (paths.isEmpty) return null;
      final i = j['i'] is num ? (j['i'] as num).toInt() : 0;
      final t = j['t'] is num ? (j['t'] as num).toInt() : 0;
      return SavedQueue(paths: paths, index: i.clamp(0, paths.length - 1), positionMs: t < 0 ? 0 : t);
    } catch (_) {
      return null;
    }
  }

  /// Keeps only songs that still exist. If the song that was playing is gone, the position is dropped and the queue
  /// starts at the song now at that place. null = nothing left.
  SavedQueue? onlyExisting(bool Function(String path) exists) {
    final current = currentPath;
    final kept = [for (final x in paths) if (exists(x)) x];
    if (kept.isEmpty) return null;
    final at = kept.indexOf(current);
    if (at >= 0) return SavedQueue(paths: kept, index: at, positionMs: positionMs);
    return SavedQueue(paths: kept, index: index.clamp(0, kept.length - 1), positionMs: 0);
  }

  /// A queue is saved as at most [max] songs around the current one (a folder with thousands of songs stays small).
  SavedQueue trimmed({int max = 600}) {
    if (paths.length <= max) return this;
    final from = (index - max ~/ 2).clamp(0, paths.length - max);
    return SavedQueue(paths: paths.sublist(from, from + max), index: index - from, positionMs: positionMs);
  }
}

/// A-B repeat: loops the part of a song between two points (Session 27).
class AbLoop {
  const AbLoop({this.a, this.b});

  final Duration? a;
  final Duration? b;

  bool get active => a != null && b != null && b! > a!;

  /// Setting A removes B if B is not after the new A.
  AbLoop setA(Duration p) => AbLoop(a: p, b: (b != null && b! > p) ? b : null);

  /// B only counts when A is set and B is later than A (at least one second).
  AbLoop setB(Duration p) => (a != null && p >= a! + const Duration(seconds: 1)) ? AbLoop(a: a, b: p) : this;

  static const none = AbLoop();

  /// Where to jump when the song has reached B; null = keep playing.
  Duration? seekTarget(Duration position) => active && position >= b! ? a : null;

  String label() => a == null ? 'A-B repeat' : (b == null ? 'A ${clock(a!)}' : 'A ${clock(a!)} - B ${clock(b!)}');
}


/// Name of the cached cover picture of a song for the lock screen: the same song always gets the same file,
/// different songs never share one. (Session 29)
String coverFileName(String songPath) => '${md5.convert(utf8.encode(songPath))}.jpg';


/// "3" or "3/12" -> 3; anything else -> null.
int? parseTrackNumber(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^\s*(\d{1,4})').firstMatch(raw);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return n > 0 ? n : null;
}


/// Volume (0..1) during the last [fade] of a sleep timer: full volume until [fade] is left, then a straight line down to silence.
double sleepFadeVolume(Duration remaining, {Duration fade = const Duration(seconds: 15)}) {
  if (remaining <= Duration.zero) return 0;
  if (remaining >= fade) return 1;
  return remaining.inMilliseconds / fade.inMilliseconds;
}

/// "Stops in 15 min" (rounded up to whole minutes, so it never says 0 while music still plays); "Stops in under 1 min".
String sleepNoteFor(Duration remaining) {
  if (remaining <= Duration.zero) return 'Stopping...';
  final m = (remaining.inSeconds + 59) ~/ 60;
  return m <= 1 ? 'Stops in under 1 min' : 'Stops in $m min';
}

/// "0.75x", "1x", "1.25x" (no trailing zeros).
String speedLabel(double v) {
  final r = (v * 100).round() / 100;
  final t = r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString();
  return '${t}x';
}


/// Soft transition between songs (Session 35): volume 0..1 at [pos] of a song of length [dur]: a straight fade in over the first
/// [fade] and a fade out over the last [fade] (each at most half of the song, so very short songs still work). 1 when off.
double fadeBetweenVolume(Duration pos, Duration dur, Duration fade) {
  if (fade <= Duration.zero || dur <= Duration.zero) return 1;
  var f = fade;
  if (f * 2 > dur) f = dur ~/ 2;
  if (f <= Duration.zero) return 1;
  final fin = pos.inMilliseconds / f.inMilliseconds;
  final fout = (dur - pos).inMilliseconds / f.inMilliseconds;
  final v = fin < fout ? fin : fout;
  return v >= 1 ? 1 : (v < 0 ? 0 : v);
}

/// "Off" / "3 s"
String fadeSecondsLabel(int s) => s <= 0 ? 'Off' : '$s s';


/// Note shown while a "stop after N songs" sleep timer runs.
String sleepAfterNote(int remaining) => remaining <= 1 ? 'Stops after this song' : 'Stops after $remaining songs';

/// The text of the Now playing line on the Music widget: the song title while playing, otherwise null (the widget shows its normal text).
String? widgetNowPlayingText({required bool playing, required String? title}) {
  final t = title?.trim();
  return playing && t != null && t.isNotEmpty ? (t.length > 40 ? '${t.substring(0, 39)}...' : t) : null;
}
