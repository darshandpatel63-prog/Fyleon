import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../files/application/collections_providers.dart';
import '../files/domain/file_category.dart';
import '../files/domain/file_item.dart';
import 'exif_reader.dart';

/// What the Gallery needs from the EXIF block of a picture: when it was TAKEN and where.
/// [size] and [modMs] belong to the file when it was read, so a changed file is read again.
class PhotoMeta {
  const PhotoMeta({required this.size, required this.modMs, this.takenMs = 0, this.lat, this.lon});

  final int size;
  final int modMs;

  /// 0 = the file has no date taken
  final int takenMs;
  final double? lat;
  final double? lon;

  bool get hasGps => lat != null && lon != null;

  List<Object?> toJson() => [size, modMs, takenMs, lat, lon];

  static PhotoMeta? fromJson(Object? j) {
    if (j is! List || j.length < 5) return null;
    final a = j[0], b = j[1], c = j[2];
    if (a is! num || b is! num || c is! num) return null;
    final la = j[3], lo = j[4];
    return PhotoMeta(size: a.toInt(), modMs: b.toInt(), takenMs: c.toInt(), lat: la is num ? la.toDouble() : null, lon: lo is num ? lo.toDouble() : null);
  }
}

class IndexInput {
  const IndexInput(this.path, this.size, this.modMs);

  final String path;
  final int size;
  final int modMs;
}

bool isExifPicture(String path) {
  final e = p.extension(path).toLowerCase();
  return e == '.jpg' || e == '.jpeg' || e == '.jfif';
}

/// Reads the first 256 KB of every picture (isolate job). Pictures that cannot be read are left out.
Future<Map<String, PhotoMeta>> readPhotoMetas(List<IndexInput> files) async {
  final out = <String, PhotoMeta>{};
  for (final f in files) {
    try {
      final x = await readExifFile(f.path);
      out[f.path] = PhotoMeta(size: f.size, modMs: f.modMs, takenMs: x.taken?.millisecondsSinceEpoch ?? 0, lat: x.lat, lon: x.lon);
    } catch (_) {}
  }
  return out;
}

/// Date a picture was taken, or null when unknown.
DateTime? takenTime(FileItem f, Map<String, PhotoMeta>? index) {
  final m = index?[f.path];
  if (m == null || m.takenMs <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(m.takenMs);
}

// ---------------------------------------------------------------- places

/// Pictures taken close together (one grid cell of [cell] degrees, about 2 km).
class PlaceCluster {
  const PlaceCluster({required this.key, required this.lat, required this.lon, required this.items});

  final String key;
  final double lat;
  final double lon;

  /// newest first
  final List<FileItem> items;

  FileItem get cover => items.first;
}

List<PlaceCluster> clusterPlaces(List<FileItem> items, Map<String, PhotoMeta> index, {double cell = 0.02}) {
  final cells = <String, List<FileItem>>{};
  final sums = <String, List<double>>{};
  for (final f in items) {
    final m = index[f.path];
    if (m == null || !m.hasGps) continue;
    final k = '${(m.lat! / cell).round()}:${(m.lon! / cell).round()}';
    cells.putIfAbsent(k, () => []).add(f);
    final s = sums.putIfAbsent(k, () => [0, 0]);
    s[0] += m.lat!;
    s[1] += m.lon!;
  }
  final out = <PlaceCluster>[];
  cells.forEach((k, list) {
    list.sort((a, b) => b.modified.compareTo(a.modified));
    out.add(PlaceCluster(key: k, lat: sums[k]![0] / list.length, lon: sums[k]![1] / list.length, items: list));
  });
  out.sort((a, b) => b.items.length.compareTo(a.items.length));
  return out;
}

// ---------------------------------------------------------------- cache + provider

Future<File> _cacheFile() async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, 'photo_index_v1.json'));
}

Future<Map<String, PhotoMeta>> _loadCache() async {
  try {
    final f = await _cacheFile();
    if (!await f.exists()) return {};
    final raw = jsonDecode(await f.readAsString());
    if (raw is! Map) return {};
    final out = <String, PhotoMeta>{};
    raw.forEach((k, v) {
      final m = PhotoMeta.fromJson(v);
      if (k is String && m != null) out[k] = m;
    });
    return out;
  } catch (_) {
    return {};
  }
}

Future<void> _saveCache(Map<String, PhotoMeta> map) async {
  try {
    final f = await _cacheFile();
    await f.writeAsString(jsonEncode({for (final e in map.entries) e.key: e.value.toJson()}), flush: true);
  } catch (_) {}
}

/// EXIF date taken + GPS of every JPEG in the gallery. Built only when the owner asks for "date taken" or opens Places,
/// read once per file and kept in a small file (photo_index_v1.json) on the phone. Nothing leaves the phone.
final photoIndexProvider = FutureProvider<Map<String, PhotoMeta>>((ref) async {
  final scan = await ref.watch(storageScanProvider.future);
  final images = scan?.byCategory[FileCategory.images] ?? const <FileItem>[];
  final cache = await _loadCache();
  final out = <String, PhotoMeta>{};
  final todo = <IndexInput>[];
  for (final f in images) {
    if (!isExifPicture(f.path)) continue;
    final c = cache[f.path];
    final mod = f.modified.millisecondsSinceEpoch;
    if (c != null && c.size == f.size && c.modMs == mod) {
      out[f.path] = c;
    } else {
      todo.add(IndexInput(f.path, f.size, mod));
    }
  }
  if (todo.isNotEmpty) {
    out.addAll(await compute(readPhotoMetas, todo));
    await _saveCache(out);
  }
  return out;
});
