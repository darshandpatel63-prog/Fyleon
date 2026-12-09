import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../capability/capability.dart';
import '../utils/platform_utils.dart';

class StorageInfo {
  const StorageInfo(this.total, this.free);
  final int total;
  final int free;
}

/// A photo that was written to the gallery (GPS Camera).
class SavedPhoto {
  const SavedPhoto({this.uri, this.path});

  /// content:// address of the gallery entry.
  final String? uri;

  /// Real file path when Android reports one (can be null).
  final String? path;
}


/// One installed app as reported by MainActivity.kt.
class InstalledApp {
  const InstalledApp({
    required this.pkg,
    required this.label,
    required this.system,
    required this.game,
    required this.apkSize,
    required this.installed,
    required this.updated,
    required this.version,
    required this.launchable,
  });

  final String pkg;
  final String label;
  final bool system;
  final bool game;
  final int apkSize;
  final DateTime installed;
  final DateTime updated;
  final String version;
  final bool launchable;

  static InstalledApp? fromMap(Map<Object?, Object?> m) {
    final pkg = m['pkg'];
    if (pkg is! String) return null;
    int n(Object? v) => v is int ? v : (v is num ? v.toInt() : 0);
    return InstalledApp(
      pkg: pkg,
      label: (m['label'] as String?) ?? pkg,
      system: m['system'] == true,
      game: m['game'] == true,
      apkSize: n(m['apkSize']),
      installed: DateTime.fromMillisecondsSinceEpoch(n(m['installed'])),
      updated: DateTime.fromMillisecondsSinceEpoch(n(m['updated'])),
      version: (m['version'] as String?) ?? '',
      launchable: m['launchable'] == true,
    );
  }
}

/// Sizes of one app (needs "Usage access"). All values are bytes; [lastUsed] is null if unknown.
class AppStats {
  const AppStats({required this.app, required this.data, required this.cache, required this.lastUsed});

  final int app;
  final int data;
  final int cache;
  final DateTime? lastUsed;

  int get total => app + data + cache;
}


/// One stream inside a media file (from MediaExtractor).
class MediaTrackInfo {
  const MediaTrackInfo({required this.type, required this.mime, this.lang, this.channels, this.sampleRate, this.width, this.height, this.fps, this.bitrate});

  final String type; // video | audio | text | other
  final String mime;
  final String? lang;
  final int? channels;
  final int? sampleRate;
  final int? width;
  final int? height;
  final double? fps;
  final int? bitrate;

  static MediaTrackInfo? fromMap(Map<Object?, Object?> m) {
    final mime = m['mime'];
    if (mime is! String) return null;
    int? i(Object? v) => v is num ? v.toInt() : null;
    return MediaTrackInfo(
      type: (m['type'] as String?) ?? 'other',
      mime: mime,
      lang: m['lang'] as String?,
      channels: i(m['channels']),
      sampleRate: i(m['sampleRate']),
      width: i(m['width']),
      height: i(m['height']),
      fps: m['fps'] is num ? (m['fps'] as num).toDouble() : null,
      bitrate: i(m['bitrate']),
    );
  }
}

/// Waveform of an audio file (Session 28): [peaks] = loudest value (0..1) of each slice, [peak] = loudest value of the whole file.
class AudioPeaks {
  const AudioPeaks(this.peaks, this.peak, this.sampleRate, this.channels);

  final List<double> peaks;
  final double peak;
  final int sampleRate;
  final int channels;
}

/// Tags and technical facts of one audio file (Session 25). Every value is null when the file does not say it.
class AudioTags {
  const AudioTags({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.track,
    this.durationMs = 0,
    this.bitrate = 0,
    this.sampleRate,
    this.channels,
    this.mime,
    this.codec,
    this.hasArt = false,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final String? year;
  final String? track;
  final int durationMs;
  final int bitrate;
  final int? sampleRate;
  final int? channels;
  final String? mime;
  final String? codec;
  final bool hasArt;

  Duration get duration => Duration(milliseconds: durationMs);

  static AudioTags fromMap(Map<Object?, Object?> m) {
    String? s(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    int? n(Object? v) => v is num && v > 0 ? v.toInt() : null;
    return AudioTags(
      title: s(m['title']),
      artist: s(m['artist']),
      album: s(m['album']),
      albumArtist: s(m['albumArtist']),
      genre: s(m['genre']),
      year: s(m['year']),
      track: s(m['track']),
      durationMs: n(m['durationMs']) ?? 0,
      bitrate: n(m['bitrate']) ?? 0,
      sampleRate: n(m['sampleRate']),
      channels: n(m['channels']),
      mime: s(m['mime']),
      codec: s(m['codec']),
      hasArt: m['hasArt'] == true,
    );
  }
}

/// Container details of a video file (from MediaMetadataRetriever + MediaExtractor).
class VideoInfo {
  const VideoInfo({this.durationMs = 0, this.width = 0, this.height = 0, this.rotation = 0, this.bitrate = 0, this.mime, this.fps, this.tracks = const []});

  final int durationMs;
  final int width;
  final int height;
  final int rotation;
  final int bitrate;
  final String? mime;
  final double? fps;
  final List<MediaTrackInfo> tracks;

  Duration get duration => Duration(milliseconds: durationMs);
  Iterable<MediaTrackInfo> get video => tracks.where((t) => t.type == 'video');
  Iterable<MediaTrackInfo> get audio => tracks.where((t) => t.type == 'audio');
  Iterable<MediaTrackInfo> get text => tracks.where((t) => t.type == 'text');

  static VideoInfo fromMap(Map<Object?, Object?> m) {
    int i(Object? v) => v is num ? v.toInt() : 0;
    final tracks = <MediaTrackInfo>[];
    final raw = m['tracks'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          final t = MediaTrackInfo.fromMap(e.cast<Object?, Object?>());
          if (t != null) tracks.add(t);
        }
      }
    }
    return VideoInfo(
      durationMs: i(m['durationMs']),
      width: i(m['width']),
      height: i(m['height']),
      rotation: i(m['rotation']),
      bitrate: i(m['bitrate']),
      mime: m['mime'] as String?,
      fps: m['fps'] is num ? (m['fps'] as num).toDouble() : null,
      tracks: tracks,
    );
  }
}

/// Does this phone have a decoder for a codec, and is it hardware or software?
class DecoderCheck {
  const DecoderCheck({
    required this.supported,
    this.name,
    this.software = false,
    this.hardwareExists = false,
    this.decoders = const [],
    this.maxWidth = 0,
    this.maxHeight = 0,
    this.anyMaxWidth = 0,
    this.anyMaxHeight = 0,
    this.sizeSupported = true,
  });

  final bool supported;
  final String? name; // the decoder Android would pick
  final bool software; // the picked decoder is software-only (can be slow / hot)
  final bool hardwareExists;
  final List<String> decoders;

  /// Biggest picture the picked decoder can do (0 = unknown) and the biggest of any decoder for this codec.
  final int maxWidth;
  final int maxHeight;
  final int anyMaxWidth;
  final int anyMaxHeight;

  /// false when this video is bigger than what the picked decoder can handle (for example 6K / 8K).
  final bool sizeSupported;

  static DecoderCheck? fromMap(Map<Object?, Object?> m) {
    if (!m.containsKey('supported')) return null;
    return DecoderCheck(
      supported: m['supported'] == true,
      name: m['name'] as String?,
      software: m['software'] == true,
      hardwareExists: m['hardware'] == true,
      decoders: [for (final d in (m['decoders'] as List? ?? const [])) d.toString()],
      maxWidth: (m['maxW'] as num?)?.toInt() ?? 0,
      maxHeight: (m['maxH'] as num?)?.toInt() ?? 0,
      anyMaxWidth: (m['anyMaxW'] as num?)?.toInt() ?? 0,
      anyMaxHeight: (m['anyMaxH'] as num?)?.toInt() ?? 0,
      sizeSupported: m['sizeOk'] != false,
    );
  }
}

/// Talks to MainActivity.kt (Android): files received from "Open with / Share",
/// and free storage space.
class NativeBridge {
  NativeBridge._() {
    _channel.setMethodCallHandler(_onCall);
  }

  static final NativeBridge instance = NativeBridge._();
  static const _channel = MethodChannel('fyleon/native');

  final _filesReady = StreamController<void>.broadcast();
  final _editProgress = StreamController<int>.broadcast();
  final _recControl = StreamController<String>.broadcast();
  final _peaksProgress = StreamController<int>.broadcast();

  /// Session 34: progress (0-99) of the waveform that is being read.
  Stream<int> get onPeaksProgress => _peaksProgress.stream;

  /// Session 30: buttons of the recording notification: 'pause', 'resume' or 'stop'.
  Stream<String> get onRecControl => _recControl.stream;

  /// Session 28: progress (0-100) of the running audio export.
  Stream<int> get onEditProgress => _editProgress.stream;

  /// Fires when new incoming files were copied and are ready to be taken.
  Stream<void> get onFilesReady => _filesReady.stream;

  /// true while the app is shown as a small Picture-in-Picture window.
  final ValueNotifier<bool> pipActive = ValueNotifier<bool>(false);

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'filesReady') _filesReady.add(null);
    if (call.method == 'routeReady') _routeReady.add(null);
    if (call.method == 'recControl' && call.arguments is String) _recControl.add(call.arguments as String);
    if (call.method == 'editProgress' && call.arguments is num) _editProgress.add((call.arguments as num).toInt());
    if (call.method == 'peaksProgress' && call.arguments is num) _peaksProgress.add((call.arguments as num).toInt());
    if (call.method == 'pipChanged') {
      final a = call.arguments;
      pipActive.value = a is Map && a['on'] == true;
    }
    if (call.method == 'pipControl') {
      final a = call.arguments;
      final c = a is Map ? a['c'] : null;
      if (c is String) _pipControl.add(c);
    }
    return null;
  }

  final _routeReady = StreamController<void>.broadcast();

  /// Fires when the home-screen widget / app shortcut asks for a screen while Fyleon is already running.
  Stream<void> get onRouteReady => _routeReady.stream;

  /// The screen the launcher asked for ('gps_camera') when Fyleon was started by the widget / shortcut, then forgets it.
  Future<String?> takeRoute() async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('takeRoute');
    } catch (_) {
      return null;
    }
  }

  /// Opens a web page in the phone's browser.
  Future<bool> openUrl(String url) => _bool('openUrl', {'url': url});

  /// GPS Camera: copies [path] into the gallery folder Pictures/[album]. [exif] (optional) = lat, lon, alt, method are written
  /// into the COPY; the date taken is always written. The source file is never changed. Returns null when saving failed.
  Future<SavedPhoto?> saveImageToGallery({
    required String path,
    required String name,
    required String album,
    required int takenMs,
    Map<String, Object?>? exif,
  }) async {
    if (!isAndroid) return null;
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>('saveImageToGallery', {
        'path': path,
        'name': name,
        'album': album,
        'takenMs': takenMs,
        'exif': exif,
      });
      if (m == null) return null;
      return SavedPhoto(uri: m['uri'] as String?, path: m['path'] as String?);
    } catch (_) {
      return null;
    }
  }

  /// Android 13+: switches one of OUR runtime permissions off (takes effect when Fyleon is closed). false = not possible here.
  Future<bool> revokePermission(String androidPermission) => _bool('revokePermission', {'permission': androidPermission});

  /// Asks the launcher to add the GPS Camera widget to the home screen (Android 8+, launcher must support it).
  Future<bool> pinGpsWidget() => _bool('pinGpsWidget');

  /// Session 25: asks the launcher to add one widget to the home screen: 'video', 'gallery', 'music', 'recorder' or 'gps_camera'.
  /// false = this launcher / Android version cannot do it (the user then adds it by long-pressing the home screen).
  Future<bool> pinWidget(String name) => _bool('pinWidget', {'name': name});

  final _pipControl = StreamController<String>.broadcast();

  /// Buttons pressed inside the picture-in-picture window: 'play', 'pause', 'prev', 'next'.
  Stream<String> get onPipControl => _pipControl.stream;

  /// Tells Android how the small window should look and whether Home should open it by itself (MX-Player style).
  /// [auto] = go to picture-in-picture when the user presses Home while [playing].
  Future<bool> setPip({required bool auto, required bool playing, required int width, required int height, bool hasPrev = false, bool hasNext = false}) =>
      _bool('setPip', {'auto': auto, 'playing': playing, 'w': width, 'h': height, 'prev': hasPrev, 'next': hasNext});

  /// Copies a file into the phone's public Download/<sub> folder (stays after uninstall). Returns the new path or null.
  Future<String?> saveToDownloads(String path, {String sub = 'Fyleon'}) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('saveToDownloads', {'path': path, 'sub': sub});
    } catch (_) {
      return null;
    }
  }

  /// Lets the gallery / other apps see files we wrote directly.
  Future<bool> scanFiles(List<String> paths) => _bool('scanFiles', {'paths': paths});

  /// Saves the video frame at [position] as a PNG in Pictures/Fyleon. Returns where it went, or null.
  Future<String?> videoFrame(String path, Duration position) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('videoFrame', {'path': path, 'ms': position.inMilliseconds});
    } catch (_) {
      return null;
    }
  }

  /// Battery level 0..100 and charging (null when unknown). Shown in the video player like MX Player.
  Future<(int, bool)?> battery() async {
    if (!isAndroid) return null;
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>('battery');
      final l = m?['level'];
      if (l is! num || l < 0) return null;
      return (l.toInt(), m?['charging'] == true);
    } catch (_) {
      return null;
    }
  }

  /// true on Wi-Fi / Ethernet (Format Packs "Wi-Fi only"). false on mobile data or when unknown.
  Future<bool> isWifi() => _bool('isWifi');

  /// true when the phone's own battery saver is on.
  Future<bool> isPowerSave() => _bool('isPowerSave');

  /// Small floating window (Android 8+). [width] x [height] = the shape of the video.
  Future<bool> enterPip(int width, int height) => _bool('enterPip', {'w': width, 'h': height});

  Future<List<String>> takeFiles() async {
    if (!isAndroid) return const [];
    try {
      final r = await _channel.invokeMethod<List<Object?>>('takeFiles');
      return r?.whereType<String>().toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Opens the system installer for an APK. Returns started / need_permission / error...
  Future<String> installApk(String path) async {
    if (!isAndroid) return 'unsupported';
    try {
      return await _channel.invokeMethod<String>('installApk', {'path': path}) ?? 'error';
    } catch (e) {
      return 'error: $e';
    }
  }

  Future<bool> openPlayProtect() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openPlayProtect') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<StorageInfo?> storageInfo(String path) async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('storageInfo', {'path': path});
      if (r == null) return null;
      final total = r['total'];
      final free = r['free'];
      if (total is int && free is int) return StorageInfo(total, free);
    } catch (_) {}
    return null;
  }

  // ------------------------------------------------------------ share / open with
  Future<bool> shareFiles(List<String> paths) async {
    if (!isAndroid || paths.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('shareFiles', {'paths': paths}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openWith(String path) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openWith', {'path': path}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String> deviceName() async {
    if (!isAndroid) return '';
    try {
      return await _channel.invokeMethod<String>('deviceName') ?? '';
    } catch (_) {
      return '';
    }
  }

  // ------------------------------------------------------------ apps
  Future<List<InstalledApp>> listApps({bool includeSystem = true}) async {
    if (!isAndroid) return const [];
    try {
      final r = await _channel.invokeMethod<List<Object?>>('listApps', {'includeSystem': includeSystem});
      final out = <InstalledApp>[];
      for (final e in r ?? const <Object?>[]) {
        if (e is Map) {
          final a = InstalledApp.fromMap(e.cast<Object?, Object?>());
          if (a != null) out.add(a);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<Uint8List?> appIcon(String pkg, {int size = 96}) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('appIcon', {'pkg': pkg, 'size': size});
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasUsageAccess() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openUsageAccess() => _bool('openUsageAccess');

  /// Sizes of all apps, or only of [pkgs] (much faster). Empty without "Usage access".
  Future<Map<String, AppStats>> appStats({List<String>? pkgs}) async {
    if (!isAndroid) return const {};
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('appStats', {'pkgs': pkgs});
      final out = <String, AppStats>{};
      r?.forEach((k, v) {
        if (k is String && v is Map) {
          int n(Object? x) => x is int ? x : (x is num ? x.toInt() : 0);
          final last = n(v['last']);
          out[k] = AppStats(
            app: n(v['app']),
            data: n(v['data']),
            cache: n(v['cache']),
            lastUsed: last > 0 ? DateTime.fromMillisecondsSinceEpoch(last) : null,
          );
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  Future<bool> openAppInfo(String pkg) => _bool('openAppInfo', {'pkg': pkg});

  Future<bool> uninstallApp(String pkg) => _bool('uninstallApp', {'pkg': pkg});

  Future<bool> launchApp(String pkg) => _bool('launchApp', {'pkg': pkg});

  /// Copies the app's base APK to the cache folder and returns the path (null on error).
  Future<String?> extractApk(String pkg) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('extractApk', {'pkg': pkg});
    } catch (_) {
      return null;
    }
  }

  /// Android's own dialog "clear all apps' cache" (external cache folders only).
  /// Returns cleared / cancelled / unsupported / error...
  Future<String> clearAllCacheDialog() async {
    if (!isAndroid) return 'unsupported';
    try {
      return await _channel.invokeMethod<String>('clearAllCache') ?? 'error';
    } catch (e) {
      return 'error: $e';
    }
  }

  // ------------------------------------------------------------ Dash helpers
  Future<bool> openHotspotSettings() => _bool('openHotspotSettings');

  Future<bool> openWifiSettings() => _bool('openWifiSettings');

  Future<bool> multicastLock(bool on) => _bool('multicastLock', {'on': on});

  // ------------------------------------------------------------ video player
  Future<VideoInfo?> videoInfo(String path) async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('videoInfo', {'path': path});
      return r == null ? null : VideoInfo.fromMap(r);
    } catch (_) {
      return null;
    }
  }

  /// Session 26: RAM, low-RAM flag, Android version and cores for the capability contract. Unknown facts = tier "mid".
  Future<DeviceFacts> deviceFacts() async {
    if (!isAndroid) return const DeviceFacts();
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('deviceInfo');
      return r == null ? const DeviceFacts() : DeviceFacts.fromMap(r);
    } catch (_) {
      return const DeviceFacts();
    }
  }

  /// Session 33: Android system spatial audio (API 32+). Fyleon only reports it.
  Future<SpatialInfo> spatialInfo() async {
    if (!isAndroid) return const SpatialInfo();
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('spatialInfo');
      if (r == null) return const SpatialInfo();
      return SpatialInfo(supported: r['supported'] == true, available: r['available'] == true, enabled: r['enabled'] == true, immersive: r['immersive'] == true);
    } catch (_) {
      return const SpatialInfo();
    }
  }

  /// Session 32: where the sound goes now: 'speaker', 'wired' or 'bluetooth'.
  Future<String> audioRoute() async {
    if (!isAndroid) return 'speaker';
    try {
      return (await _channel.invokeMethod<String>('audioRoute')) ?? 'speaker';
    } catch (_) {
      return 'speaker';
    }
  }

  /// Session 30: starts the voice-recorder foreground service (visible notification, keeps recording alive in the background).
  /// false = Android refused; the recorder then works only while Fyleon is open.
  Future<bool> recServiceStart() => _bool('recServiceStart');

  /// Session 30: tells the notification that the recording is paused or running again.
  Future<bool> recServiceState(bool paused) => _bool('recServiceState', {'paused': paused});

  /// Session 30: removes the recording notification and stops the service.
  Future<bool> recServiceStop() => _bool('recServiceStop');

  /// Session 28: waveform + overall peak of an audio file (decodes the whole file, so it takes a moment). null = could not be read.
  Future<AudioPeaks?> audioPeaks(String path, {int buckets = 240}) async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioPeaks', {'path': path, 'buckets': buckets});
      if (r == null || r['peaks'] is! List) return null;
      return AudioPeaks(
        [for (final v in r['peaks'] as List) (v as num).toDouble()],
        (r['peak'] as num?)?.toDouble() ?? 0,
        (r['sampleRate'] as num?)?.toInt() ?? 0,
        (r['channels'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Session 28: cuts [startMs, endMs) of [input], applies fades and gain and writes an AAC .m4a to [output].
  /// Progress arrives on [onEditProgress]. error == 'cancelled' when the owner cancelled.
  Future<({bool ok, String? error})> audioExport({
    required String input,
    required String output,
    required int startMs,
    required int endMs,
    int fadeInMs = 0,
    int fadeOutMs = 0,
    double gainDb = 0,
    int bitrate = 128000,
  }) async {
    if (!isAndroid) return (ok: false, error: 'Only on Android');
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioExport', {
        'input': input,
        'output': output,
        'startMs': startMs,
        'endMs': endMs,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'gainDb': gainDb,
        'bitrate': bitrate,
      });
      return (ok: r?['ok'] == true, error: r?['error'] as String?);
    } catch (e) {
      return (ok: false, error: '$e');
    }
  }

  /// Session 31: joins [segments] (a list of {path, startMs, endMs}) with optional silence between them, applies fades and gain
  /// over the whole result and writes [format] 'm4a' or 'wav' to [output]. Progress on [onEditProgress].
  Future<({bool ok, String? error, String? info})> audioExportSegments({
    required List<Map<String, Object>> segments,
    required String output,
    String format = 'm4a',
    int bitrate = 128000,
    int gapMs = 0,
    int fadeInMs = 0,
    int fadeOutMs = 0,
    double gainDb = 0,
    Map<String, Object>? fx,
    Map<String, Object>? bed,
    double? lufs,
  }) async {
    if (!isAndroid) return (ok: false, error: 'Only on Android', info: null);
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioExportSegments', {
        if (fx != null && fx.isNotEmpty) 'fx': fx,
        if (bed != null) 'bed': bed,
        if (lufs != null) 'lufs': lufs,
        'segments': segments,
        'output': output,
        'format': format,
        'bitrate': bitrate,
        'gapMs': gapMs,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'gainDb': gainDb,
      });
      return (ok: r?['ok'] == true, error: r?['error'] as String?, info: r?['info'] as String?);
    } catch (e) {
      return (ok: false, error: '$e', info: null);
    }
  }

  Future<bool> cancelAudioExport() => _bool('audioExportCancel');

  /// Session 36: shows [title] on the Music widget (the song that plays now); null = back to the widget's normal text.
  Future<bool> widgetNowPlaying(String? title) => _bool('widgetNowPlaying', {'title': title ?? ''});

  /// Session 36: the output formats this phone can really write ("m4a", "wav" always; "flac", "opus" when the phone has the encoder).
  Future<List<String>> exportFormats() async {
    if (!isAndroid) return const ['m4a', 'wav'];
    try {
      final r = await _channel.invokeMethod<List<Object?>>('exportFormats');
      return [for (final v in r ?? const []) if (v is String) v];
    } catch (_) {
      return const ['m4a', 'wav'];
    }
  }

  /// Session 35: switches the Virtualizer ("spatial sound", 0-100 %) and the limiter on the player's audio session.
  /// Returns what really works on this phone (an effect the phone refuses is reported as false).
  Future<({bool spatial, bool limiter})> audioFxApply({required int session, required int spatial, required bool limiter}) async {
    if (!isAndroid) return (spatial: false, limiter: false);
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioFxApply', {'session': session, 'spatial': spatial, 'limiter': limiter});
      return (spatial: r?['spatial'] == true, limiter: r?['limiter'] == true);
    } catch (_) {
      return (spatial: false, limiter: false);
    }
  }

  /// Session 34: stops the waveform job (leaving the editor).
  Future<bool> cancelAudioPeaks() => _bool('audioPeaksCancel');

  /// Session 27: DATE_ADDED of every song in the Android media database (path -> milliseconds). Empty = not available.
  Future<Map<String, int>> audioDates() async {
    if (!isAndroid) return const {};
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioDates');
      if (r == null) return const {};
      return {for (final e in r.entries) if (e.key is String && e.value is num) e.key as String: (e.value as num).toInt()};
    } catch (_) {
      return const {};
    }
  }

  /// Session 25: title / artist / album and technical facts of an audio file (MediaMetadataRetriever + MediaExtractor).
  Future<AudioTags?> audioInfo(String path) async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('audioInfo', {'path': path});
      return r == null ? null : AudioTags.fromMap(r);
    } catch (_) {
      return null;
    }
  }

  /// Session 25: JPEG bytes of the cover picture inside an audio file (at most [maxSize] px), or null when it has none.
  Future<Uint8List?> audioArt(String path, {int maxSize = 600}) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('audioArt', {'path': path, 'maxSize': maxSize});
    } catch (_) {
      return null;
    }
  }

  /// JPEG bytes of a frame of the video, or null.
  Future<Uint8List?> videoThumb(String path, {int width = 320}) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('videoThumb', {'path': path, 'width': width});
    } catch (_) {
      return null;
    }
  }

  /// Decoder availability for one codec (mime type like video/hevc or audio/ac3).
  Future<DecoderCheck?> decoderCheck(String mime, {int width = 0, int height = 0, bool video = true}) async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('decoderCheck', {'mime': mime, 'width': width, 'height': height, 'video': video});
      return r == null ? null : DecoderCheck.fromMap(r);
    } catch (_) {
      return null;
    }
  }

  /// Window brightness 0..1 (value < 0 = give control back to the system).
  Future<bool> setBrightness(double value) => _bool('setBrightness', {'value': value});

  Future<double> getBrightness() async {
    if (!isAndroid) return 0.5;
    try {
      return await _channel.invokeMethod<double>('getBrightness') ?? 0.5;
    } catch (_) {
      return 0.5;
    }
  }

  /// Media volume as 0..1 (null when unknown).
  Future<double?> getVolume() async {
    if (!isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('getVolume');
      if (r == null) return null;
      final cur = (r['cur'] as num?)?.toDouble() ?? 0;
      final max = (r['max'] as num?)?.toDouble() ?? 1;
      _volumeMax = max.toInt();
      return max <= 0 ? null : (cur / max).clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  int? _volumeMax;

  /// Sets the media volume from a 0..1 fraction (no system volume popup).
  Future<bool> setVolume(double fraction) async {
    if (!isAndroid) return false;
    try {
      if (_volumeMax == null) await getVolume();
      final max = _volumeMax ?? 15;
      return await _channel.invokeMethod<bool>('setVolume', {'index': (fraction.clamp(0.0, 1.0) * max).round()}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> keepScreenOn(bool on) => _bool('keepScreenOn', {'on': on});

  Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } catch (_) {
      return false;
    }
  }
}
