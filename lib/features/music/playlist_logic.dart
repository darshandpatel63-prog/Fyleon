import 'dart:convert';

import 'package:path/path.dart' as p;

/// Session 31: playlists (pure Dart, unit tested). Songs are kept by file path, in the order the owner chose.

class Playlist {
  const Playlist({required this.id, required this.name, this.paths = const [], this.createdMs = 0});

  final String id;
  final String name;
  final List<String> paths;
  final int createdMs;

  Playlist copyWith({String? name, List<String>? paths}) => Playlist(id: id, name: name ?? this.name, paths: paths ?? this.paths, createdMs: createdMs);

  Map<String, Object> toJson() => {'id': id, 'n': name, 'p': paths, 'c': createdMs};

  static Playlist? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], n = j['n'];
    if (id is! String || id.isEmpty || n is! String) return null;
    final raw = j['p'];
    return Playlist(
      id: id,
      name: n,
      paths: raw is List ? [for (final v in raw) if (v is String && v.isNotEmpty) v] : const [],
      createdMs: j['c'] is num ? (j['c'] as num).toInt() : 0,
    );
  }
}

const maxPlaylistNameLength = 40;

class PlaylistStore {
  const PlaylistStore([this.lists = const []]);

  final List<Playlist> lists;

  Playlist? byId(String id) {
    for (final l in lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// A message for the owner when the name cannot be used, null when it is fine.
  String? validateName(String raw, {String? exceptId}) {
    final name = raw.trim();
    if (name.isEmpty) return 'Write a name for the playlist.';
    if (name.length > maxPlaylistNameLength) return 'The name can have at most $maxPlaylistNameLength letters.';
    for (final l in lists) {
      if (l.id != exceptId && l.name.toLowerCase() == name.toLowerCase()) return 'You already have a playlist with this name.';
    }
    return null;
  }

  /// A new empty playlist (the name must be valid; call [validateName] first).
  PlaylistStore create(String name, int nowMs) {
    var id = 'pl$nowMs';
    var n = 2;
    while (byId(id) != null) {
      id = 'pl$nowMs-$n';
      n++;
    }
    return PlaylistStore([...lists, Playlist(id: id, name: name.trim(), createdMs: nowMs)]);
  }

  PlaylistStore rename(String id, String name) => PlaylistStore([for (final l in lists) l.id == id ? l.copyWith(name: name.trim()) : l]);

  PlaylistStore delete(String id) => PlaylistStore([for (final l in lists) if (l.id != id) l]);

  /// Adds songs at the end; a song that is already in the playlist is not added twice. [added] = how many were new.
  ({PlaylistStore store, int added}) addPaths(String id, Iterable<String> paths) {
    final l = byId(id);
    if (l == null) return (store: this, added: 0);
    final have = l.paths.toSet();
    final fresh = <String>[];
    for (final x in paths) {
      if (have.add(x)) fresh.add(x);
    }
    if (fresh.isEmpty) return (store: this, added: 0);
    return (store: PlaylistStore([for (final e in lists) e.id == id ? e.copyWith(paths: [...e.paths, ...fresh]) : e]), added: fresh.length);
  }

  PlaylistStore removePath(String id, String path) =>
      PlaylistStore([for (final l in lists) l.id == id ? l.copyWith(paths: [for (final x in l.paths) if (x != path) x]) : l]);

  PlaylistStore setPaths(String id, List<String> paths) => PlaylistStore([for (final l in lists) l.id == id ? l.copyWith(paths: paths) : l]);

  /// Forgets songs whose files are gone (the playlist itself stays).
  PlaylistStore onlyExisting(bool Function(String path) exists) =>
      PlaylistStore([for (final l in lists) l.copyWith(paths: [for (final x in l.paths) if (exists(x)) x])]);

  String encode() => jsonEncode([for (final l in lists) l.toJson()]);

  static PlaylistStore decode(String? raw) {
    if (raw == null || raw.isEmpty) return const PlaylistStore();
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const PlaylistStore();
      final out = <Playlist>[];
      final ids = <String>{};
      for (final e in j) {
        final l = Playlist.fromJson(e);
        if (l != null && ids.add(l.id)) out.add(l);
      }
      return PlaylistStore(out);
    } catch (_) {
      return const PlaylistStore();
    }
  }
}

/// "12 songs" / "1 song" / "Empty"
String playlistCountLabel(int n) => n == 0 ? 'Empty' : (n == 1 ? '1 song' : '$n songs');

/// A playlist built from a folder name suggestion, e.g. "Road trip" -> shown in the "New playlist" box (file name without extension).
String suggestPlaylistName(Iterable<String> paths) {
  final dirs = {for (final x in paths) p.basename(p.dirname(x))};
  return dirs.length == 1 && dirs.first.isNotEmpty ? dirs.first : '';
}

/// A playlist name for an import that is valid and not used yet: "Road trip", then "Road trip 2" ... (at most 40 letters).
String uniquePlaylistName(String base, PlaylistStore store) {
  var b = base.trim();
  if (b.isEmpty) b = 'Imported playlist';
  if (b.length > maxPlaylistNameLength) b = b.substring(0, maxPlaylistNameLength).trim();
  if (store.validateName(b) == null) return b;
  var n = 2;
  while (true) {
    final suffix = ' $n';
    final cut = b.length + suffix.length > maxPlaylistNameLength ? b.substring(0, maxPlaylistNameLength - suffix.length).trim() : b;
    final candidate = '$cut$suffix';
    if (store.validateName(candidate) == null) return candidate;
    n++;
  }
}
