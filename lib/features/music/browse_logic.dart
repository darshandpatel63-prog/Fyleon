import 'music_logic.dart';

/// Session 32: Albums and Artists views (pure Dart, unit tested). They are built from the tags of the songs; songs without the
/// tag go to "Unknown album" / "Unknown artist" at the end of the list.

const unknownAlbum = 'Unknown album';
const unknownArtist = 'Unknown artist';

class SongGroup {
  const SongGroup(this.name, this.songs, {this.subtitle});

  final String name;
  final List<Song> songs;

  /// For an album: its artist; for an artist: "N albums".
  final String? subtitle;

  bool get isUnknown => name == unknownAlbum || name == unknownArtist;
}

int _cmpName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

/// Track number first (songs without one after), then title.
int cmpAlbumOrder(Song a, Song b) {
  final x = a.trackNo, y = b.trackNo;
  if (x != null && y != null && x != y) return x.compareTo(y);
  if (x != null && y == null) return -1;
  if (x == null && y != null) return 1;
  final t = _cmpName(a.displayTitle, b.displayTitle);
  return t != 0 ? t : a.item.path.compareTo(b.item.path);
}

String? _clean(String? v) {
  final t = v?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// The artist that appears most often (ties: first alphabetically); null when no song has an artist.
String? _mainArtist(Iterable<Song> songs) {
  final count = <String, int>{};
  final shown = <String, String>{};
  for (final s in songs) {
    final a = _clean(s.artist);
    if (a == null) continue;
    final k = a.toLowerCase();
    count[k] = (count[k] ?? 0) + 1;
    shown.putIfAbsent(k, () => a);
  }
  if (count.isEmpty) return null;
  final keys = count.keys.toList()
    ..sort((a, b) {
      final c = count[b]!.compareTo(count[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  return shown[keys.first];
}

/// Albums A-Z (same name in different letter case = one album); "Unknown album" last.
List<SongGroup> groupByAlbum(Iterable<Song> songs) {
  final by = <String, List<Song>>{};
  final shown = <String, String>{};
  final unknown = <Song>[];
  for (final s in songs) {
    final a = _clean(s.album);
    if (a == null) {
      unknown.add(s);
      continue;
    }
    final k = a.toLowerCase();
    by.putIfAbsent(k, () => []).add(s);
    shown.putIfAbsent(k, () => a);
  }
  final out = [
    for (final e in by.entries) SongGroup(shown[e.key]!, [...e.value]..sort(cmpAlbumOrder), subtitle: _mainArtist(e.value)),
  ]..sort((a, b) => _cmpName(a.name, b.name));
  if (unknown.isNotEmpty) out.add(SongGroup(unknownAlbum, [...unknown]..sort(cmpAlbumOrder)));
  return out;
}

/// Artists A-Z; songs of an artist are ordered by album then track; "Unknown artist" last.
List<SongGroup> groupByArtist(Iterable<Song> songs) {
  final by = <String, List<Song>>{};
  final shown = <String, String>{};
  final unknown = <Song>[];
  for (final s in songs) {
    final a = _clean(s.artist);
    if (a == null) {
      unknown.add(s);
      continue;
    }
    final k = a.toLowerCase();
    by.putIfAbsent(k, () => []).add(s);
    shown.putIfAbsent(k, () => a);
  }
  int cmp(Song a, Song b) {
    final x = _clean(a.album)?.toLowerCase() ?? '\uffff';
    final y = _clean(b.album)?.toLowerCase() ?? '\uffff';
    final c = x.compareTo(y);
    return c != 0 ? c : cmpAlbumOrder(a, b);
  }

  String albums(List<Song> l) {
    final n = {for (final s in l) if (_clean(s.album) != null) _clean(s.album)!.toLowerCase()}.length;
    return n == 0 ? '' : (n == 1 ? '1 album' : '$n albums');
  }

  final out = [
    for (final e in by.entries) SongGroup(shown[e.key]!, [...e.value]..sort(cmp), subtitle: albums(e.value)),
  ]..sort((a, b) => _cmpName(a.name, b.name));
  if (unknown.isNotEmpty) out.add(SongGroup(unknownArtist, [...unknown]..sort(cmp)));
  return out;
}

/// "12 songs · Artist"
String groupLine(SongGroup g) {
  final n = g.songs.length == 1 ? '1 song' : '${g.songs.length} songs';
  final sub = g.subtitle;
  return sub == null || sub.isEmpty ? n : '$n · $sub';
}

/// Progress text of the background tag reading ("Reading song info 120 of 800"), empty when finished.
String tagProgressLabel(int done, int total) => total <= 0 || done >= total ? '' : 'Reading song info $done of $total';
