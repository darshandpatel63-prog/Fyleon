import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
