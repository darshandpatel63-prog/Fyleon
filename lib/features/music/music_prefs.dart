import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/native/native_bridge.dart';
import '../../core/storage/prefs.dart';
import 'music_logic.dart';

/// Play history + Fyleon time stamps of the songs (Session 25). Kept on this phone only.
class MusicStatsNotifier extends Notifier<MusicStats> {
  static const _key = 'music_stats_v1';

  @override
  MusicStats build() => MusicStats.decode(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> _save() => ref.read(sharedPrefsProvider).setString(_key, state.encode());

  Future<void> played(String path) {
    state = state.played(path, DateTime.now().millisecondsSinceEpoch);
    return _save();
  }

  /// A recording made in Fyleon / a file imported by Fyleon: remembers the real time Fyleon got it.
  Future<void> stamp(String path, TimeSource source) {
    final next = state.stamped(path, source, DateTime.now().millisecondsSinceEpoch);
    if (identical(next, state)) return Future.value();
    state = next;
    return _save();
  }

  /// A renamed file keeps its history and its real recording time.
  Future<void> move(String oldPath, String newPath) {
    state = state.moved(oldPath, newPath);
    return _save();
  }

  Future<void> forget(String path) {
    state = state.without(path);
    return _save();
  }
}

final musicStatsProvider = NotifierProvider<MusicStatsNotifier, MusicStats>(MusicStatsNotifier.new);

/// Tags + cover pictures, read on demand and cached for the session (one native call per song).
class MusicMetaCache {
  MusicMetaCache._();

  static final MusicMetaCache instance = MusicMetaCache._();

  final Map<String, AudioTags?> _tags = {};
  final Map<String, Future<AudioTags?>> _pending = {};
  final Map<String, Uint8List?> _art = {};
  final Map<String, Future<Uint8List?>> _artPending = {};

  AudioTags? tagsNow(String path) => _tags[path];

  /// true once the tags of this song were asked for (the answer may still be "none").
  bool hasTags(String path) => _tags.containsKey(path);

  Future<AudioTags?> tags(String path) {
    if (_tags.containsKey(path)) return Future.value(_tags[path]);
    return _pending.putIfAbsent(path, () async {
      final t = await NativeBridge.instance.audioInfo(path);
      _tags[path] = t;
      _pending.remove(path);
      return t;
    });
  }

  Future<Uint8List?> art(String path, {int maxSize = 700}) {
    final key = '$path|$maxSize';
    if (_art.containsKey(key)) return Future.value(_art[key]);
    return _artPending.putIfAbsent(key, () async {
      final b = await NativeBridge.instance.audioArt(path, maxSize: maxSize);
      // keep the cache small: at most 40 covers
      if (_art.length >= 40) _art.remove(_art.keys.first);
      _art[key] = b;
      _artPending.remove(key);
      return b;
    });
  }

  void forget(String path) {
    _tags.remove(path);
    _art.removeWhere((k, _) => k.startsWith('$path|'));
  }
}

/// Is [path] still a readable file (the list may be old).
bool songExists(String path) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}


/// Session 27: DATE_ADDED of the songs from the Android media database (empty when Android does not allow it).
final mediaDatesProvider = FutureProvider<Map<String, int>>((ref) => NativeBridge.instance.audioDates());

/// Session 27: where the music stopped (saved on this phone), offered as "Continue" after a restart.
class SavedQueueNotifier extends Notifier<SavedQueue?> {
  static const _key = 'music_saved_queue_v1';

  @override
  SavedQueue? build() {
    final q = SavedQueue.decode(ref.read(sharedPrefsProvider).getString(_key));
    return q?.onlyExisting(songExists);
  }

  Future<void> save(SavedQueue q) {
    state = q.trimmed();
    return ref.read(sharedPrefsProvider).setString(_key, state!.encode());
  }

  Future<void> clear() {
    state = null;
    return ref.read(sharedPrefsProvider).remove(_key);
  }
}

final savedQueueProvider = NotifierProvider<SavedQueueNotifier, SavedQueue?>(SavedQueueNotifier.new);


/// Session 29: writes the song's own cover picture to the cache folder and returns its file address, so the lock screen and
/// the notification can show it. null = the song has no cover (or it could not be written); nothing breaks then.
Future<Uri?> coverUriFor(String songPath) async {
  try {
    final bytes = await MusicMetaCache.instance.art(songPath, maxSize: 512);
    if (bytes == null || bytes.isEmpty) return null;
    final base = await getTemporaryDirectory();
    final dir = Directory(p.join(base.path, 'fyleon_covers'));
    await dir.create(recursive: true);
    final f = File(p.join(dir.path, coverFileName(songPath)));
    if (!f.existsSync() || f.lengthSync() != bytes.length) await f.writeAsBytes(bytes, flush: true);
    return Uri.file(f.path);
  } catch (_) {
    return null;
  }
}


/// Session 32: progress of reading the tags of ALL songs in the background (needed for Albums and Artists).
class TagIndexState {
  const TagIndexState(this.done, this.total);

  final int done;
  final int total;

  bool get running => total > 0 && done < total;
}

class TagIndexNotifier extends Notifier<TagIndexState> {
  int _run = 0;

  @override
  TagIndexState build() => const TagIndexState(0, 0);

  /// Reads the tags of every song not read yet, 8 at a time (a new call replaces a running one).
  Future<void> start(List<String> paths) async {
    final run = ++_run;
    final todo = [for (final p in paths) if (!MusicMetaCache.instance.hasTags(p)) p];
    state = TagIndexState(0, todo.length);
    var done = 0;
    for (var i = 0; i < todo.length; i += 8) {
      if (run != _run) return;
      final end = i + 8 > todo.length ? todo.length : i + 8;
      await Future.wait([for (final p in todo.sublist(i, end)) MusicMetaCache.instance.tags(p)]);
      done += end - i;
      state = TagIndexState(done, todo.length);
    }
  }
}

final tagIndexProvider = NotifierProvider<TagIndexNotifier, TagIndexState>(TagIndexNotifier.new);


/// Session 35: soft transition between songs, in seconds (0 = off, at most 10).
class FadeBetweenNotifier extends Notifier<int> {
  static const _key = 'music_fade_between_v1';

  @override
  int build() => (ref.read(sharedPrefsProvider).getInt(_key) ?? 0).clamp(0, 10);

  Future<void> set(int seconds) {
    state = seconds.clamp(0, 10);
    return ref.read(sharedPrefsProvider).setInt(_key, state);
  }
}

final fadeBetweenProvider = NotifierProvider<FadeBetweenNotifier, int>(FadeBetweenNotifier.new);
