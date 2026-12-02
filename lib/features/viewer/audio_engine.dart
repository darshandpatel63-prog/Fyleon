import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/utils/platform_utils.dart';
import '../music/eq_logic.dart';

/// One song of a queue (Session 25).
class QueueSong {
  const QueueSong({required this.path, required this.title, this.artist, this.album, this.duration, this.artUri});

  final String path;
  final String title;
  final String? artist;
  final String? album;
  final Duration? duration;

  /// Cover picture file for the lock screen / notification (null = none).
  final Uri? artUri;
}

/// Band centre frequencies and limits of the phone's equalizer.
class EqBands {
  const EqBands(this.centerHz, this.minDb, this.maxDb);

  final List<double> centerHz;
  final double minDb;
  final double maxDb;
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

  /// Session 26: the phone's own equalizer + loudness enhancer, attached to the player (both OFF until the owner switches them on).
  final AndroidEqualizer equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer loudness = AndroidLoudnessEnhancer();

  AudioPlayer get player => _player ??= AudioPlayer(
        audioPipeline: isAndroid ? AudioPipeline(androidAudioEffects: [loudness, equalizer]) : null,
      );

  /// The bands this phone really has (null = no equalizer here, or no song loaded yet).
  Future<EqBands?> eqBands() async {
    if (!isAndroid) return null;
    try {
      final p = await equalizer.parameters;
      return EqBands([for (final b in p.bands) b.centerFrequency], p.minDecibels, p.maxDecibels);
    } catch (_) {
      return null;
    }
  }

  /// Sends the owner's equalizer + boost settings to the phone. Never throws (a phone without the effect just plays normally).
  Future<void> applyEq(EqSettings s) async {
    if (!isAndroid) return;
    try {
      await equalizer.setEnabled(s.enabled);
      if (s.enabled) {
        final p = await equalizer.parameters;
        final gains = s.gains([for (final b in p.bands) b.centerFrequency], minDb: p.minDecibels, maxDb: p.maxDecibels);
        for (var i = 0; i < p.bands.length && i < gains.length; i++) {
          await p.bands[i].setGain(gains[i]);
        }
      }
    } catch (e) {
      debugPrint('Equalizer not available: $e');
    }
    try {
      await loudness.setEnabled(s.boostDb > 0);
      await loudness.setTargetGain(s.boostDb);
    } catch (e) {
      debugPrint('Volume boost not available: $e');
    }
  }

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

  /// Session 28: plays only [start]..[end] of a file (preview in the audio editor). just_audio_background allows one player only,
  /// so the preview uses the shared player; the library then shows no mini player for it.
  Future<void> previewClip(String path, Duration start, Duration end) async {
    final item = MediaItem(id: '$path#preview', title: 'Preview', album: 'Fyleon');
    await player.setAudioSource(
      ClippingAudioSource(child: AudioSource.uri(Uri.file(path), tag: item), start: start, end: end, tag: item),
    );
    queuePaths = const [];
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
          tag: MediaItem(id: s.path, title: s.title, artist: s.artist, album: s.album ?? 'Fyleon', duration: s.duration, artUri: s.artUri),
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
