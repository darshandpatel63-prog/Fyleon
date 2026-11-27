import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart' as loc;
import 'package:path_provider/path_provider.dart';

import '../../core/remote/remote_settings.dart';
import 'gps_constants.dart';
import 'gps_format.dart';
import 'gps_models.dart';

// ====================================================================== location

enum GpsStatus { idle, needPermission, permissionBlocked, serviceOff, acquiring, ready, unavailable }

class GpsLocState {
  const GpsLocState({this.status = GpsStatus.idle, this.fix, this.manual});

  final GpsStatus status;

  /// Last position measured by the phone (live or older).
  final LocationFix? fix;

  /// A position typed in by the user. When set it wins over [fix] and is always labelled "Manual location".
  final LocationFix? manual;

  /// The position the stamp and the photo file use. null = nothing known: nothing is invented.
  LocationFix? get effective => manual ?? fix;

  GpsLocState copyWith({GpsStatus? status, LocationFix? fix, LocationFix? manual, bool clearManual = false}) => GpsLocState(
        status: status ?? this.status,
        fix: fix ?? this.fix,
        manual: clearManual ? null : (manual ?? this.manual),
      );
}

/// Keeps ONE position stream open while the GPS Camera screen is visible. Starts with the phone's last known position
/// (shown as "older", with its age) and replaces it as soon as a live measurement arrives. Nothing leaves the phone.
class GpsLocationController extends Notifier<GpsLocState> {
  StreamSubscription<loc.Position>? _sub;
  Timer? _giveUp;

  @override
  GpsLocState build() {
    ref.onDispose(_stopStream);
    return const GpsLocState();
  }

  void _stopStream() {
    _sub?.cancel();
    _sub = null;
    _giveUp?.cancel();
    _giveUp = null;
  }

  LocationFix _fromPosition(loc.Position p) {
    final DateTime? ts = p.timestamp;
    // the phone reports exactly 0.0 when it did not measure the altitude: that is "unknown", not "sea level"
    final alt = p.altitude == 0.0 ? null : p.altitude;
    final acc = p.accuracy > 0 ? p.accuracy : null;
    return LocationFix(
      lat: p.latitude,
      lon: p.longitude,
      time: ts ?? DateTime.now(),
      accuracy: acc,
      altitude: alt,
      mocked: p.isMocked,
    );
  }

  /// Opens (or re-opens, e.g. after the user came back from the settings) the location stream.
  /// [ask] = true shows the system permission question when it is still undecided.
  Future<void> start({bool ask = true}) async {
    _stopStream();
    try {
      if (!await loc.Geolocator.isLocationServiceEnabled()) {
        state = state.copyWith(status: GpsStatus.serviceOff);
        return;
      }
      var perm = await loc.Geolocator.checkPermission();
      if (perm == loc.LocationPermission.denied && ask) perm = await loc.Geolocator.requestPermission();
      if (perm == loc.LocationPermission.deniedForever) {
        state = state.copyWith(status: GpsStatus.permissionBlocked);
        return;
      }
      if (perm == loc.LocationPermission.denied || perm == loc.LocationPermission.unableToDetermine) {
        state = state.copyWith(status: GpsStatus.needPermission);
        return;
      }
      state = state.copyWith(status: GpsStatus.acquiring);

      // 1) last known position: shown at once, honestly labelled "older" until a live fix comes
      try {
        final last = await loc.Geolocator.getLastKnownPosition();
        if (last != null && state.fix == null) {
          state = state.copyWith(fix: _fromPosition(last));
        }
      } catch (_) {}

      // 2) live stream
      final settings = loc.AndroidSettings(
        accuracy: loc.LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 2),
      );
      _sub = loc.Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) {
          state = state.copyWith(status: GpsStatus.ready, fix: _fromPosition(p));
          _giveUp?.cancel();
        },
        onError: (_) {
          state = state.copyWith(status: GpsStatus.unavailable);
        },
      );
      _giveUp = Timer(const Duration(seconds: 20), () {
        if (state.fix == null || state.status == GpsStatus.acquiring) {
          state = state.copyWith(status: state.fix == null ? GpsStatus.unavailable : GpsStatus.ready);
        }
      });
    } catch (_) {
      state = state.copyWith(status: GpsStatus.unavailable);
    }
  }

  void stop() => _stopStream();

  /// The user typed a position (for indoor / no-GPS situations). Marked as manual on the photo.
  void setManual(double lat, double lon) {
    state = state.copyWith(manual: LocationFix(lat: lat, lon: lon, time: DateTime.now(), manual: true));
  }

  void clearManual() => state = state.copyWith(clearManual: true);

  /// Opens the phone's location switch / this app's permission screen.
  Future<void> openLocationSettings() => loc.Geolocator.openLocationSettings();

  Future<void> openAppSettings() => loc.Geolocator.openAppSettings();
}

final gpsLocationProvider = NotifierProvider<GpsLocationController, GpsLocState>(GpsLocationController.new);

// ====================================================================== address (reverse geocoding)

/// Coordinates -> address text with the phone's own geocoder. One result is reused while the phone moved less than 30 m.
/// Offline or no result: returns null and the stamp simply leaves the address out (coordinates still print).
class AddressService {
  double? _lat;
  double? _lon;
  AddressInfo? _info;

  Future<AddressInfo?> lookup(double lat, double lon) async {
    if (_lat != null && _lon != null && _info != null && distanceMeters(_lat!, _lon!, lat, lon) < 30) return _info;
    try {
      final list = await geo.placemarkFromCoordinates(lat, lon).timeout(const Duration(seconds: 6));
      if (list.isEmpty) return null;
      final info = _fromPlacemark(list.first);
      _lat = lat;
      _lon = lon;
      _info = info;
      return info;
    } catch (_) {
      return null;
    }
  }

  static String? _clean(String? s) {
    if (s == null) return null;
    final t = s.trim();
    // a plus code or a bare number is not a place name
    if (t.isEmpty || RegExp(r'^[0-9A-Z]{4,}\+[0-9A-Z]*$').hasMatch(t)) return null;
    return t;
  }

  static AddressInfo _fromPlacemark(geo.Placemark p) {
    final place = _clean(p.subLocality) ?? _clean(p.locality) ?? _clean(p.name);
    final regionParts = <String>[
      for (final v in [_clean(p.locality), _clean(p.administrativeArea), _clean(p.country)])
        if (v != null) v,
    ];
    final seen = <String>{};
    final region = regionParts.where(seen.add).join(', ');
    final streetParts = <String>[
      for (final v in [_clean(p.subThoroughfare), _clean(p.thoroughfare)])
        if (v != null) v,
    ];
    final street = streetParts.isEmpty ? _clean(p.street) : streetParts.join(' ');
    final addrParts = <String>[
      if (street != null) street,
      if (_clean(p.subLocality) != null) _clean(p.subLocality)!,
      if (_clean(p.locality) != null) _clean(p.locality)!,
      if (_clean(p.postalCode) != null) _clean(p.postalCode)!,
      if (_clean(p.administrativeArea) != null) _clean(p.administrativeArea)!,
      if (_clean(p.country) != null) _clean(p.country)!,
    ];
    final seen2 = <String>{};
    final address = addrParts.where(seen2.add).join(', ');
    final iso = p.isoCountryCode;
    return AddressInfo(
      place: place,
      region: region.isEmpty ? null : region,
      address: address.isEmpty ? null : address,
      isoCountry: (iso != null && iso.length == 2) ? iso.toUpperCase() : null,
    );
  }
}

final addressServiceProvider = Provider<AddressService>((ref) => AddressService());

// ====================================================================== weather (optional, off by default)

class WeatherService {
  WeatherInfo? _last;
  double? _lat;
  double? _lon;

  /// Only call when the remote switch `gps.weather` is on AND the stamp shows the weather.
  Future<WeatherInfo?> lookup(double lat, double lon) async {
    final cached = _last;
    if (cached != null && _lat != null && _lon != null && distanceMeters(_lat!, _lon!, lat, lon) < 5000 && cached.freshAt(DateTime.now())) {
      return cached;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse(GpsConfig.weatherUrl).replace(queryParameters: {
        'latitude': lat.toStringAsFixed(4),
        'longitude': lon.toStringAsFixed(4),
        'current': 'temperature_2m,relative_humidity_2m,weather_code,surface_pressure,wind_speed_10m',
        'wind_speed_unit': 'kmh',
        'timezone': 'GMT',
      });
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.headers.set(HttpHeaders.userAgentHeader, GpsConfig.userAgent);
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 6));
      final j = jsonDecode(body);
      final cur = (j is Map ? j['current'] : null);
      if (cur is! Map) return null;
      final t = cur['temperature_2m'];
      final code = cur['weather_code'];
      final time = cur['time'];
      if (t is! num || code is! num || time is! String) return null;
      final observed = DateTime.tryParse(time.endsWith('Z') ? time : '${time}Z');
      if (observed == null) return null;
      double? opt(Object? v) => v is num ? v.toDouble() : null;
      final info = WeatherInfo(
        tempC: t.toDouble(),
        code: code.toInt(),
        windKmh: opt(cur['wind_speed_10m']),
        humidity: opt(cur['relative_humidity_2m']),
        pressureHpa: opt(cur['surface_pressure']),
        observed: observed.toUtc(),
      );
      _last = info;
      _lat = lat;
      _lon = lon;
      return info;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

final weatherServiceProvider = Provider<WeatherService>((ref) => WeatherService());

// ====================================================================== map picture

/// Builds the small map picture of the stamp from OpenStreetMap tiles (a 512 x 512 square around the position).
/// Tiles are cached in memory and on disk for 7 days. Offline with an empty cache: returns null (the stamp leaves the map out).
class MapTileService {
  MapTileService(this._remote);

  final RemoteSettings Function() _remote;
  final Map<String, Uint8List> _mem = {};
  Directory? _dir;

  ui.Image? _lastImage;
  double? _lastLat;
  double? _lastLon;

  static const _maxAge = Duration(days: 7);

  String _urlFor(TileRef t) {
    final custom = _remote().gpsTileUrl;
    final tpl = custom.isNotEmpty ? custom : GpsConfig.tileUrl;
    return tpl.replaceAll('{z}', '${t.z}').replaceAll('{x}', '${t.x}').replaceAll('{y}', '${t.y}');
  }

  Future<Directory?> _cacheDir() async {
    if (_dir != null) return _dir;
    try {
      final base = await getTemporaryDirectory();
      final d = Directory('${base.path}/gps_tiles');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _tile(TileRef t) async {
    final key = '${t.z}_${t.x}_${t.y}';
    final m = _mem[key];
    if (m != null) return m;
    final dir = await _cacheDir();
    File? file;
    if (dir != null) {
      file = File('${dir.path}/$key.png');
      try {
        if (await file.exists()) {
          final age = DateTime.now().difference(await file.lastModified());
          if (age < _maxAge) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) {
              _mem[key] = bytes;
              return bytes;
            }
          }
        }
      } catch (_) {}
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(Uri.parse(_urlFor(t))).timeout(const Duration(seconds: 6));
      req.headers.set(HttpHeaders.userAgentHeader, GpsConfig.userAgent);
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 8))) {
        builder.add(chunk);
        if (builder.length > 600 * 1024) return null; // a tile is never this big
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) return null;
      _mem[key] = bytes;
      if (_mem.length > 40) _mem.remove(_mem.keys.first);
      if (file != null) {
        try {
          await file.writeAsBytes(bytes, flush: false);
        } catch (_) {}
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// A 512 x 512 picture centred on the coordinate, or null when the tiles are not available (offline, no cache).
  /// The caller owns the returned image only for the current frame use: this service keeps and disposes it itself,
  /// so never call dispose() on it.
  Future<ui.Image?> snapshot(double lat, double lon) async {
    final last = _lastImage;
    if (last != null && _lastLat != null && _lastLon != null && distanceMeters(_lastLat!, _lastLon!, lat, lon) < 15) return last;
    try {
      final cover = tileCover(lat, lon, GpsConfig.tileZoom, size: 512);
      final fetched = <TileRef, ui.Image>{};
      final results = await Future.wait([for (final t in cover.tiles) _tile(t)]);
      for (var i = 0; i < cover.tiles.length; i++) {
        final bytes = results[i];
        if (bytes == null) continue;
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          codec.dispose();
          fetched[cover.tiles[i]] = frame.image;
        } catch (_) {}
      }
      if (fetched.isEmpty) return null;

      final maxTile = (1 << cover.tiles.first.z) - 1;
      final lastX = ((cover.offsetX + cover.size - 1) / 256).floor() + cover.firstX;
      final lastY = ((cover.offsetY + cover.size - 1) / 256).floor() + cover.firstY;
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawRect(ui.Rect.fromLTWH(0, 0, cover.size.toDouble(), cover.size.toDouble()), ui.Paint()..color = const ui.Color(0xFFE8E6E1));
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
      for (var gy = cover.firstY; gy <= lastY; gy++) {
        if (gy < 0 || gy > maxTile) continue;
        for (var gx = cover.firstX; gx <= lastX; gx++) {
          final wx = ((gx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
          final img = fetched[TileRef(wx, gy, cover.tiles.first.z)];
          if (img == null) continue;
          canvas.drawImage(img, ui.Offset(((gx - cover.firstX) * 256 - cover.offsetX).toDouble(), ((gy - cover.firstY) * 256 - cover.offsetY).toDouble()), paint);
        }
      }
      final pic = rec.endRecording();
      final out = await pic.toImage(cover.size, cover.size);
      pic.dispose();
      for (final i in fetched.values) {
        i.dispose();
      }
      _lastImage?.dispose();
      _lastImage = out;
      _lastLat = lat;
      _lastLon = lon;
      return out;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _lastImage?.dispose();
    _lastImage = null;
    _mem.clear();
  }
}

final mapTileServiceProvider = Provider<MapTileService>((ref) {
  final s = MapTileService(() => ref.read(remoteSettingsProvider));
  ref.onDispose(s.dispose);
  return s;
});
