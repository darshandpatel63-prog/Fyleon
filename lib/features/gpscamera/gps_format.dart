import 'dart:math' as math;
import 'dart:typed_data';

/// Pure helpers of the GPS Camera (no Flutter, no plugins): text formatting, Plus Code, JPEG header reader,
/// crop / orientation maths, compass + level maths. Unit tested in test/session20_test.dart.

enum CoordFormat { decimal, dms }

enum DateStyle { dmy, mdy, ymd }

// ---------------------------------------------------------------- coordinates

String hemisphere(double v, {required bool isLat}) => isLat ? (v >= 0 ? 'N' : 'S') : (v >= 0 ? 'E' : 'W');

/// 23.022505 -> `23.022505° N`
String formatDecimalCoord(double v, {required bool isLat, int digits = 6}) =>
    '${v.abs().toStringAsFixed(digits)}° ${hemisphere(v, isLat: isLat)}';

/// 23.022505 -> `23°1'21.02"N`
String formatDmsCoord(double v, {required bool isLat}) {
  final a = v.abs();
  var d = a.floor();
  final mFull = (a - d) * 60;
  var m = mFull.floor();
  var s = double.parse(((mFull - m) * 60).toStringAsFixed(2));
  if (s >= 60) {
    s = 0;
    m += 1;
  }
  if (m >= 60) {
    m = 0;
    d += 1;
  }
  return '$d°$m\'${s.toStringAsFixed(2)}"${hemisphere(v, isLat: isLat)}';
}

/// `Lat 23.022505° N  Long 72.571362° E` (or the DMS form).
String formatCoordinates(double lat, double lon, CoordFormat f) {
  if (f == CoordFormat.dms) {
    return 'Lat ${formatDmsCoord(lat, isLat: true)}  Long ${formatDmsCoord(lon, isLat: false)}';
  }
  return 'Lat ${formatDecimalCoord(lat, isLat: true)}  Long ${formatDecimalCoord(lon, isLat: false)}';
}

/// Reads "23.02", "-72.5", "23.02 N", "72.5W". Returns null when it is not a valid latitude / longitude.
double? parseCoordinate(String input, {required bool isLat}) {
  var s = input.trim().toUpperCase().replaceAll('°', '').replaceAll(',', '.');
  if (s.isEmpty) return null;
  var sign = 1.0;
  final last = s[s.length - 1];
  if (RegExp(r'[NSEW]').hasMatch(last)) {
    final latLetter = last == 'N' || last == 'S';
    if (latLetter != isLat) return null;
    if (last == 'S' || last == 'W') sign = -1.0;
    s = s.substring(0, s.length - 1).trim();
  }
  final v = double.tryParse(s);
  if (v == null || v.isNaN || v.isInfinite) return null;
  final r = v * sign;
  final limit = isLat ? 90.0 : 180.0;
  if (r.abs() > limit) return null;
  return r;
}

// ---------------------------------------------------------------- Plus Code (Open Location Code, 10 digits)

const _olcDigits = '23456789CFGHJMPQRVWX';

/// Open Location Code with 10 digits, e.g. `7JMJ2HFC+2H`. Checked against the official test vectors.
String plusCode(double lat, double lon) {
  var la = lat.clamp(-90.0, 90.0).toDouble();
  var lo = ((lon + 180.0) % 360.0) - 180.0;
  if (la >= 90.0) la -= math.pow(20.0, -3).toDouble();
  var latVal = (((la + 90.0) * 25000000 * 1e6).round() / 1e6).floor();
  var lonVal = (((lo + 180.0) * 8192000 * 1e6).round() / 1e6).floor();
  latVal ~/= 3125; // 5^5
  lonVal ~/= 1024; // 4^5
  final out = List<String>.filled(10, '2');
  for (var i = 0; i < 5; i++) {
    out[9 - 2 * i] = _olcDigits[lonVal % 20];
    out[8 - 2 * i] = _olcDigits[latVal % 20];
    latVal ~/= 20;
    lonVal ~/= 20;
  }
  final s = out.join();
  return '${s.substring(0, 8)}+${s.substring(8)}';
}

// ---------------------------------------------------------------- compass / flag / numbers

String compassName(double degrees) {
  const names = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final d = ((degrees % 360) + 360) % 360;
  return names[((d + 22.5) / 45).floor() % 8];
}

/// `IN` -> flag emoji. null when the code is not two letters.
String? flagEmoji(String? iso2) {
  if (iso2 == null) return null;
  final c = iso2.trim().toUpperCase();
  if (c.length != 2) return null;
  final units = c.codeUnits;
  for (final u in units) {
    if (u < 0x41 || u > 0x5A) return null;
  }
  return String.fromCharCodes(units.map((u) => 0x1F1E6 + u - 0x41));
}

enum AccuracyClass { good, fair, low }

AccuracyClass accuracyClass(double meters) => meters <= 20 ? AccuracyClass.good : (meters <= 100 ? AccuracyClass.fair : AccuracyClass.low);

String formatAccuracy(double meters) => meters >= 1000 ? '±${(meters / 1000).toStringAsFixed(1)} km' : '±${meters.round()} m';

String formatAge(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds < 0 ? 0 : d.inSeconds} s';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h';
  return '${d.inDays} days';
}

// ---------------------------------------------------------------- date / time

String _two(int v) => v.toString().padLeft(2, '0');

String formatDate(DateTime t, DateStyle style) => switch (style) {
      DateStyle.dmy => '${_two(t.day)}/${_two(t.month)}/${t.year}',
      DateStyle.mdy => '${_two(t.month)}/${_two(t.day)}/${t.year}',
      DateStyle.ymd => '${t.year}-${_two(t.month)}-${_two(t.day)}',
    };

String formatClock(DateTime t, {required bool hour24}) {
  if (hour24) return '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '${_two(h12)}:${_two(t.minute)}:${_two(t.second)} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// `GMT +05:30`, `GMT -03:00`, `GMT +00:00`
String formatOffset(Duration offset) {
  final minutes = offset.inMinutes;
  final sign = minutes < 0 ? '-' : '+';
  final a = minutes.abs();
  return 'GMT $sign${_two(a ~/ 60)}:${_two(a % 60)}';
}

// ---------------------------------------------------------------- weather text

String weatherCodeText(int code) {
  switch (code) {
    case 0:
      return 'Clear sky';
    case 1:
      return 'Mainly clear';
    case 2:
      return 'Partly cloudy';
    case 3:
      return 'Overcast';
    case 45:
    case 48:
      return 'Fog';
    case 51:
    case 53:
    case 55:
      return 'Drizzle';
    case 56:
    case 57:
      return 'Freezing drizzle';
    case 61:
    case 63:
    case 65:
      return 'Rain';
    case 66:
    case 67:
      return 'Freezing rain';
    case 71:
    case 73:
    case 75:
    case 77:
      return 'Snow';
    case 80:
    case 81:
    case 82:
      return 'Rain showers';
    case 85:
    case 86:
      return 'Snow showers';
    case 95:
      return 'Thunderstorm';
    case 96:
    case 99:
      return 'Thunderstorm with hail';
    default:
      return 'Weather';
  }
}

// ---------------------------------------------------------------- distance + map tiles

/// Haversine distance in metres.
double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180.0;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
}

/// Position of a coordinate on the world "pixel" map of zoom [z] (256 px tiles, web mercator).
(double, double) worldPixel(double lat, double lon, int z) {
  final n = math.pow(2, z).toDouble() * 256.0;
  final latC = lat.clamp(-85.05112878, 85.05112878).toDouble();
  final x = (lon + 180.0) / 360.0 * n;
  final s = math.sin(latC * math.pi / 180.0);
  final y = (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * n;
  return (x, y);
}

class TileRef {
  const TileRef(this.x, this.y, this.z);
  final int x;
  final int y;
  final int z;

  @override
  bool operator ==(Object other) => other is TileRef && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => '$z/$x/$y';
}

/// The tiles that cover a square of [size] pixels centred on the coordinate, and where the square starts
/// inside the mosaic of those tiles (offsetX / offsetY).
class TileCover {
  const TileCover({required this.tiles, required this.firstX, required this.firstY, required this.offsetX, required this.offsetY, required this.size});

  final List<TileRef> tiles;
  final int firstX;
  final int firstY;
  final double offsetX;
  final double offsetY;
  final int size;
}

TileCover tileCover(double lat, double lon, int z, {int size = 512}) {
  final (px, py) = worldPixel(lat, lon, z);
  final maxTile = math.pow(2, z).toInt() - 1;
  final left = px - size / 2;
  final top = py - size / 2;
  final firstX = (left / 256).floor();
  final firstY = (top / 256).floor();
  final lastX = ((left + size - 1) / 256).floor();
  final lastY = ((top + size - 1) / 256).floor();
  final tiles = <TileRef>[];
  for (var y = firstY; y <= lastY; y++) {
    for (var x = firstX; x <= lastX; x++) {
      if (y < 0 || y > maxTile) continue;
      final wx = ((x % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
      tiles.add(TileRef(wx, y, z));
    }
  }
  return TileCover(tiles: tiles, firstX: firstX, firstY: firstY, offsetX: left - firstX * 256, offsetY: top - firstY * 256, size: size);
}

// ---------------------------------------------------------------- JPEG header (size + EXIF orientation)

class JpegInfo {
  const JpegInfo({this.width, this.height, this.orientation});

  /// Pixel size as stored in the file (before EXIF rotation).
  final int? width;
  final int? height;

  /// EXIF orientation 1..8 (null = none).
  final int? orientation;
}

/// Reads the stored size and the EXIF orientation from the first bytes of a JPEG. Never throws.
JpegInfo parseJpegInfo(Uint8List b) {
  final n = b.length;
  if (n < 4 || b[0] != 0xFF || b[1] != 0xD8) return const JpegInfo();
  var i = 2;
  int? w;
  int? h;
  int? o;
  while (i + 4 <= n) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = b[i + 1];
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) break;
    final segLen = (b[i + 2] << 8) | b[i + 3];
    if (segLen < 2) break;
    final start = i + 4;
    final end = i + 2 + segLen;
    if (end > n) break;
    if (marker == 0xE1 && o == null) {
      o = _exifOrientation(b, start, end);
    } else if (_isSof(marker)) {
      if (end - start >= 5) {
        h = (b[start + 1] << 8) | b[start + 2];
        w = (b[start + 3] << 8) | b[start + 4];
      }
    }
    i = end;
    if (w != null && o != null) break;
  }
  return JpegInfo(width: w, height: h, orientation: o);
}

bool _isSof(int m) => (m >= 0xC0 && m <= 0xC3) || (m >= 0xC5 && m <= 0xC7) || (m >= 0xC9 && m <= 0xCB) || (m >= 0xCD && m <= 0xCF);

int? _exifOrientation(Uint8List b, int start, int end) {
  if (end - start < 14) return null;
  const sig = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]; // "Exif\0\0"
  for (var k = 0; k < 6; k++) {
    if (b[start + k] != sig[k]) return null;
  }
  final t = start + 6;
  final bool le;
  if (b[t] == 0x49 && b[t + 1] == 0x49) {
    le = true;
  } else if (b[t] == 0x4D && b[t + 1] == 0x4D) {
    le = false;
  } else {
    return null;
  }
  int u16(int p) => le ? (b[p] | (b[p + 1] << 8)) : ((b[p] << 8) | b[p + 1]);
  int u32(int p) => le ? (b[p] | (b[p + 1] << 8) | (b[p + 2] << 16) | (b[p + 3] << 24)) : ((b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3]);
  if (u16(t + 2) != 42) return null;
  final ifd = t + u32(t + 4);
  if (ifd + 2 > end) return null;
  final count = u16(ifd);
  for (var k = 0; k < count; k++) {
    final e = ifd + 2 + 12 * k;
    if (e + 12 > end) return null;
    if (u16(e) == 0x0112) {
      final v = u16(e + 8);
      return (v >= 1 && v <= 8) ? v : null;
    }
  }
  return null;
}

/// true when the EXIF orientation turns the picture by 90 degrees (width and height swap).
bool orientationSwaps(int o) => o >= 5 && o <= 8;

/// Which EXIF orientation still has to be applied by us after the Flutter decoder ran.
/// Flutter's decoder normally applies it already (then the decoded size is the SWAPPED stored size) -> 1 (nothing to do).
/// If the decoder left the picture as stored (not swapped although the file says 90 degrees) -> [o].
int manualOrientation(JpegInfo info, int decodedWidth, int decodedHeight) {
  final o = info.orientation;
  final w = info.width;
  final h = info.height;
  if (o == null || o <= 1 || w == null || h == null) return 1;
  if (!orientationSwaps(o) || w == h) return 1;
  final notSwapped = decodedWidth == w && decodedHeight == h;
  return notSwapped ? o : 1;
}

/// 4x4 column-major matrix (16 numbers) that draws a picture stored as [w] x [h] upright for EXIF orientation [o].
List<double> orientationMatrix(int o, int w, int h) {
  double a = 1, b = 0, c = 0, d = 1, e = 0, f = 0;
  switch (o) {
    case 2:
      a = -1;
      e = w.toDouble();
    case 3:
      a = -1;
      d = -1;
      e = w.toDouble();
      f = h.toDouble();
    case 4:
      d = -1;
      f = h.toDouble();
    case 5:
      a = 0;
      b = 1;
      c = 1;
      d = 0;
    case 6:
      a = 0;
      b = 1;
      c = -1;
      d = 0;
      e = h.toDouble();
    case 7:
      a = 0;
      b = -1;
      c = -1;
      d = 0;
      e = h.toDouble();
      f = w.toDouble();
    case 8:
      a = 0;
      b = -1;
      c = 1;
      d = 0;
      f = w.toDouble();
    default:
      break;
  }
  return [a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1];
}

class IntRect {
  const IntRect(this.x, this.y, this.w, this.h);
  final int x;
  final int y;
  final int w;
  final int h;

  @override
  bool operator ==(Object other) => other is IntRect && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'IntRect($x, $y, $w x $h)';
}

/// Centre crop of a [w] x [h] picture to the ratio long side / short side = [longOverShort]. null = keep all.
IntRect centerCrop(int w, int h, double? longOverShort) {
  if (longOverShort == null || longOverShort < 1.0 || w <= 0 || h <= 0) return IntRect(0, 0, w, h);
  final landscape = w >= h;
  final long = landscape ? w : h;
  final short = landscape ? h : w;
  final cur = long / short;
  var newLong = long;
  var newShort = short;
  if (cur > longOverShort + 1e-6) {
    newLong = (short * longOverShort).floor();
  } else if (cur < longOverShort - 1e-6) {
    newShort = (long / longOverShort).floor();
  } else {
    return IntRect(0, 0, w, h);
  }
  final nw = landscape ? newLong : newShort;
  final nh = landscape ? newShort : newLong;
  return IntRect((w - nw) ~/ 2, (h - nh) ~/ 2, nw, nh);
}

// ---------------------------------------------------------------- compass + level

double _dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

List<double> _cross(List<double> a, List<double> b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

List<double>? _unit(List<double> v) {
  final n = math.sqrt(_dot(v, v));
  if (n < 1e-9) return null;
  return [v[0] / n, v[1] / n, v[2] / n];
}

/// Compass heading (0..360, magnetic north) of the direction the camera looks at.
/// [acc] = accelerometer (x, y, z), [mag] = magnetometer (x, y, z) in the phone's own axes (Android sensor frame).
/// Held upright: the back camera direction (-Z). Lying flat: the top of the phone. Front camera: +Z.
double? headingFromSensors(List<double> acc, List<double> mag, {bool front = false}) {
  final a = _unit(acc);
  if (a == null) return null;
  final hRaw = _cross(mag, a);
  final h = _unit(hRaw);
  if (h == null) return null;
  final m = _cross(a, h);
  double deg;
  if (a[2].abs() > 0.7) {
    deg = math.atan2(h[1], m[1]) * 180 / math.pi;
  } else if (front) {
    deg = math.atan2(h[2], m[2]) * 180 / math.pi;
  } else {
    deg = math.atan2(-h[2], -m[2]) * 180 / math.pi;
  }
  return ((deg % 360) + 360) % 360;
}

/// Tilt of the horizon in degrees from the accelerometer (clockwise = positive), folded to -45..45 so that it
/// works in portrait and landscape.
double tiltDegrees(double ax, double ay) {
  var t = -math.atan2(ax, ay) * 180 / math.pi;
  t = t - 90 * (t / 90).round();
  return t;
}

/// Moves [prev] a fraction [alpha] of the way to [next] along the shortest way around the circle (0..360).
double smoothAngle(double? prev, double next, double alpha) {
  if (prev == null) return ((next % 360) + 360) % 360;
  final delta = (((next - prev + 540) % 360) + 360) % 360 - 180;
  return (((prev + alpha * delta) % 360) + 360) % 360;
}
