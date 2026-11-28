import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../gpscamera/gps_format.dart';

/// Camera facts read from the EXIF block of a JPEG. Every field can be null (nothing is invented).
class ExifData {
  const ExifData({
    this.make,
    this.model,
    this.lens,
    this.software,
    this.taken,
    this.exposure,
    this.fNumber,
    this.iso,
    this.focalMm,
    this.width,
    this.height,
    this.orientation,
    this.lat,
    this.lon,
    this.altitude,
  });

  final String? make;
  final String? model;
  final String? lens;
  final String? software;

  /// "2026:11:27 14:03:09" turned into a DateTime (local time as written by the camera).
  final DateTime? taken;

  /// seconds, e.g. 0.008
  final double? exposure;
  final double? fNumber;
  final int? iso;
  final double? focalMm;
  final int? width;
  final int? height;
  final int? orientation;
  final double? lat;
  final double? lon;
  final double? altitude;

  bool get hasGps => lat != null && lon != null;

  bool get isEmpty =>
      make == null && model == null && taken == null && exposure == null && fNumber == null && iso == null && focalMm == null && !hasGps && width == null;

  String? get camera {
    final m = model?.trim();
    final k = make?.trim();
    if (m == null || m.isEmpty) return (k == null || k.isEmpty) ? null : k;
    if (k == null || k.isEmpty || m.toLowerCase().startsWith(k.toLowerCase())) return m;
    return '$k $m';
  }

  /// "1/125 s" style text.
  String? get exposureText {
    final e = exposure;
    if (e == null || e <= 0) return null;
    if (e >= 1) return '${e.toStringAsFixed(e == e.roundToDouble() ? 0 : 1)} s';
    return '1/${(1 / e).round()} s';
  }

  String? get apertureText => fNumber == null ? null : 'f/${fNumber!.toStringAsFixed(fNumber! == fNumber!.roundToDouble() ? 0 : 1)}';

  String? get focalText => focalMm == null ? null : '${focalMm!.toStringAsFixed(focalMm! == focalMm!.roundToDouble() ? 0 : 1)} mm';
}

/// Reads EXIF from the bytes of a JPEG (the first ~256 KB are enough). Never throws.
ExifData parseExif(Uint8List b) {
  try {
    return _parse(b);
  } catch (_) {
    return const ExifData();
  }
}

ExifData _parse(Uint8List b) {
  final n = b.length;
  final base = parseJpegInfo(b);
  if (n < 4 || b[0] != 0xFF || b[1] != 0xD8) return const ExifData();
  var i = 2;
  int? tiffStart;
  int? segEnd;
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
    final len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2) break;
    final start = i + 4;
    final end = i + 2 + len;
    if (end > n) break;
    if (marker == 0xE1 && end - start >= 14 && b[start] == 0x45 && b[start + 1] == 0x78 && b[start + 2] == 0x69 && b[start + 3] == 0x66) {
      tiffStart = start + 6;
      segEnd = end;
      break;
    }
    i = end;
  }
  if (tiffStart == null || segEnd == null) {
    return ExifData(width: base.width, height: base.height, orientation: base.orientation);
  }
  final t = tiffStart;
  final end = segEnd;
  final bool le;
  if (b[t] == 0x49 && b[t + 1] == 0x49) {
    le = true;
  } else if (b[t] == 0x4D && b[t + 1] == 0x4D) {
    le = false;
  } else {
    return ExifData(width: base.width, height: base.height, orientation: base.orientation);
  }
  int u16(int q) => le ? (b[q] | (b[q + 1] << 8)) : ((b[q] << 8) | b[q + 1]);
  int u32(int q) => le ? (b[q] | (b[q + 1] << 8) | (b[q + 2] << 16) | (b[q + 3] << 24)) : ((b[q] << 24) | (b[q + 1] << 16) | (b[q + 2] << 8) | b[q + 3]);
  int s32(int q) {
    final v = u32(q);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  if (u16(t + 2) != 42) return ExifData(width: base.width, height: base.height, orientation: base.orientation);

  // one IFD -> tag -> (type, count, absolute position of the value)
  Map<int, _Entry> readIfd(int offset) {
    final out = <int, _Entry>{};
    final ifd = t + offset;
    if (ifd < t || ifd + 2 > end) return out;
    final count = u16(ifd);
    for (var k = 0; k < count; k++) {
      final e = ifd + 2 + 12 * k;
      if (e + 12 > end) break;
      final type = u16(e + 2);
      final cnt = u32(e + 4);
      final size = _typeSize(type) * cnt;
      final pos = size <= 4 ? e + 8 : t + u32(e + 8);
      if (size < 0 || pos < t || pos + size > end) continue;
      out[u16(e)] = _Entry(type, cnt, pos);
    }
    return out;
  }

  String? text(_Entry? e) {
    if (e == null || e.type != 2 || e.count <= 0) return null;
    final bytes = b.sublist(e.pos, e.pos + e.count).where((c) => c != 0).toList();
    final s = String.fromCharCodes(bytes).trim();
    return s.isEmpty ? null : s;
  }

  int? integer(_Entry? e) {
    if (e == null || e.count < 1) return null;
    switch (e.type) {
      case 1:
        return b[e.pos];
      case 3:
        return u16(e.pos);
      case 4:
        return u32(e.pos);
      case 9:
        return s32(e.pos);
    }
    return null;
  }

  double? rational(_Entry? e, [int index = 0]) {
    if (e == null || (e.type != 5 && e.type != 10) || e.count <= index) return null;
    final q = e.pos + 8 * index;
    final top = e.type == 5 ? u32(q) : s32(q);
    final den = u32(q + 4);
    if (den == 0) return null;
    return top / den;
  }

  final ifd0 = readIfd(u32(t + 4));
  final exifPtr = integer(ifd0[0x8769]);
  final gpsPtr = integer(ifd0[0x8825]);
  final exif = exifPtr == null ? <int, _Entry>{} : readIfd(exifPtr);
  final gps = gpsPtr == null ? <int, _Entry>{} : readIfd(gpsPtr);

  DateTime? parseTaken(String? s) {
    if (s == null) return null;
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    if (y < 1990) return null;
    return DateTime(y, int.parse(m.group(2)!), int.parse(m.group(3)!), int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6)!));
  }

  double? dms(_Entry? e) {
    final d = rational(e, 0);
    final m = rational(e, 1);
    final s = rational(e, 2);
    if (d == null || m == null || s == null) return null;
    return d + m / 60 + s / 3600;
  }

  double? lat;
  double? lon;
  final la = dms(gps[2]);
  final lo = dms(gps[4]);
  if (la != null && lo != null) {
    final latRef = text(gps[1]);
    final lonRef = text(gps[3]);
    lat = (latRef == 'S') ? -la : la;
    lon = (lonRef == 'W') ? -lo : lo;
    if (lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) {
      lat = null;
      lon = null;
    }
  }
  double? alt = rational(gps[6]);
  if (alt != null && integer(gps[5]) == 1) alt = -alt;

  return ExifData(
    make: text(ifd0[0x010F]),
    model: text(ifd0[0x0110]),
    lens: text(exif[0xA434]),
    software: text(ifd0[0x0131]),
    taken: parseTaken(text(exif[0x9003]) ?? text(ifd0[0x0132])),
    exposure: rational(exif[0x829A]),
    fNumber: rational(exif[0x829D]),
    iso: integer(exif[0x8827]),
    focalMm: rational(exif[0x920A]),
    width: base.width ?? integer(exif[0xA002]),
    height: base.height ?? integer(exif[0xA003]),
    orientation: base.orientation ?? integer(ifd0[0x0112]),
    lat: lat,
    lon: lon,
    altitude: alt,
  );
}

class _Entry {
  const _Entry(this.type, this.count, this.pos);

  final int type;
  final int count;
  final int pos;
}

int _typeSize(int type) => switch (type) {
      1 || 2 || 6 || 7 => 1,
      3 || 8 => 2,
      4 || 9 || 11 => 4,
      5 || 10 || 12 => 8,
      _ => -1,
    };

// ---------------------------------------------------------------- privacy copy

/// Returns the JPEG without any EXIF / XMP block (so no GPS, no camera serial). Null when [b] is not a JPEG.
/// The picture data itself is NOT touched (no new compression).
Uint8List? stripJpegMetadata(Uint8List b) {
  final n = b.length;
  if (n < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  final out = BytesBuilder(copy: false);
  out.add(const [0xFF, 0xD8]);
  var i = 2;
  while (i + 4 <= n) {
    if (b[i] != 0xFF) {
      // damaged: copy the rest unchanged
      out.add(b.sublist(i));
      return out.toBytes();
    }
    final marker = b[i + 1];
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      out.add(b.sublist(i, i + 2));
      i += 2;
      continue;
    }
    if (marker == 0xD9) {
      out.add(b.sublist(i));
      return out.toBytes();
    }
    if (marker == 0xDA) {
      // start of scan: everything after is picture data
      out.add(b.sublist(i));
      return out.toBytes();
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    final end = i + 2 + len;
    if (len < 2 || end > n) {
      out.add(b.sublist(i));
      return out.toBytes();
    }
    var drop = false;
    if (marker == 0xE1) {
      final probeEnd = (i + 33) < end ? i + 33 : end;
      final s = String.fromCharCodes(b.sublist(i + 4, probeEnd));
      drop = s.startsWith('Exif') || s.startsWith('http://ns.adobe.com/xap');
    }
    if (!drop) out.add(b.sublist(i, end));
    i = end;
  }
  return out.toBytes();
}

/// Top-level so it runs in an isolate. Writes the clean copy and returns its path (null = not possible).
Future<String?> _cleanCopyJob(List<String> args) async {
  final src = args[0];
  final dst = args[1];
  final bytes = await File(src).readAsBytes();
  final info = parseJpegInfo(bytes);
  Uint8List? clean;
  final o = info.orientation ?? 1;
  if (o != 1) {
    // the rotation lives in EXIF: apply it to the pixels first, otherwise the clean copy would look turned
    final decoded = img.decodeJpg(bytes);
    if (decoded == null) return null;
    clean = Uint8List.fromList(img.encodeJpg(img.bakeOrientation(decoded), quality: 95));
  } else {
    clean = stripJpegMetadata(bytes);
  }
  if (clean == null) return null;
  await File(dst).writeAsBytes(clean, flush: true);
  return dst;
}

/// A temporary copy of [path] without location / camera data, ready to share. Null for non-JPEG files.
Future<String?> makePrivacyCopy(String path) async {
  final ext = p.extension(path).toLowerCase();
  if (ext != '.jpg' && ext != '.jpeg' && ext != '.jfif') return null;
  final tmp = await getTemporaryDirectory();
  final dir = Directory(p.join(tmp.path, 'fyleon_share_clean'));
  await dir.create(recursive: true);
  final dst = p.join(dir.path, p.basename(path));
  return compute(_cleanCopyJob, [path, dst]);
}

/// Reads the first 256 KB and parses EXIF (cheap, off the UI isolate).
Future<ExifData> readExifFile(String path) async {
  final ext = p.extension(path).toLowerCase();
  if (ext != '.jpg' && ext != '.jpeg' && ext != '.jfif') return const ExifData();
  try {
    final raf = await File(path).open();
    try {
      final len = await raf.length();
      final bytes = await raf.read(len < 262144 ? len : 262144);
      return parseExif(bytes);
    } finally {
      await raf.close();
    }
  } catch (_) {
    return const ExifData();
  }
}
