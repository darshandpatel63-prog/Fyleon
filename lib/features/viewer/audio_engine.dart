import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/utils/platform_utils.dart';

/// One song of a queue (Session 25).
class QueueSong {
  const QueueSong({required this.path, required this.title, this.artist, this.album, this.duration});

  final String path;
  final String title;
  final String? artist;
  final String? album;
  final Duration? duration;
}

/// One shared audio player for the whole app. With `just_audio_background` it keeps playing when
/// the app is minimised or the screen is locked, and shows a notification with play / pause.
/// Videos use it too, when the owner switches a video to "audio only" or leaves the app.
class AudioEngine {
  AudioEngine._();

  static final AudioEngine instance = AudioEngine._();

  bool _backgroundReady = false;
  bool _askedNotification = false;
  AudioPlayer? _player;

  bool get backgroundReady => _backgroundReady;

  /// Called once from main(). Never throws: if it fails, audio still plays in the foreground.
  static Future<void> initBackground() async {
    if (!isAndroid && !isIOS) return;
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.fyleon.app.playback',
        androidNotificationChannelName: 'Fyleon playback',
        androidNotificationOngoing: true,
      );
      instance._backgroundReady = true;
    } catch (e) {
      debugPrint('Background audio init failed: $e');
    }
  }

  AudioPlayer get player => _player ??= AudioPlayer();

  /// Android 13+ needs this to show the playback notification (playback itself works without it).
  Future<void> ensureNotificationPermission() async {
    if (!isAndroid || _askedNotification) return;
    _askedNotification = true;
    try {
      await Permission.notification.request();
    } catch (_) {}
  }

  Future<void> load(String path, String title, {Duration? start}) async {
    await ensureNotificationPermission();
    await player.setAudioSource(
      AudioSource.uri(
        Uri.file(path),
        tag: MediaItem(id: path, title: title, album: 'Fyleon'),
      ),
      initialPosition: start,
    );
    queuePaths = [path];
  }

  /// Session 25: the songs now loaded (paths), in play order. Used to avoid reloading when the player screen is opened again.
  List<String> queuePaths = const [];

  /// Loads a whole queue and starts at [index]. Songs keep playing when the player screen is closed.
  Future<void> loadQueue(List<QueueSong> songs, int index, {Duration? start}) async {
    await ensureNotificationPermission();
    final sources = [
      for (final s in songs)
        AudioSource.uri(
          Uri.file(s.path),
          tag: MediaItem(id: s.path, title: s.title, artist: s.artist, album: s.album ?? 'Fyleon', duration: s.duration),
        ),
    ];
    await player.setAudioSources(sources, initialIndex: index.clamp(0, sources.length - 1), initialPosition: start);
    queuePaths = [for (final s in songs) s.path];
  }

  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
  }
}
