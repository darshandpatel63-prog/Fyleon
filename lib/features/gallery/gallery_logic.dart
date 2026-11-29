import 'package:path/path.dart' as p;

import '../files/domain/file_item.dart';

/// Pure gallery logic (no Flutter widgets, unit tested in test/session21_test.dart).

enum GroupMode { day, month, year }

enum GalleryTab { all, albums, places, favorites, screenshots, camera, gifs }

extension GalleryTabX on GalleryTab {
  String get label => switch (this) {
        GalleryTab.all => 'All',
        GalleryTab.albums => 'Albums',
        GalleryTab.places => 'Places',
        GalleryTab.favorites => 'Favorites',
        GalleryTab.screenshots => 'Screenshots',
        GalleryTab.camera => 'Camera',
        GalleryTab.gifs => 'GIFs',
      };
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _norm(String path) => path.replaceAll('\\', '/').toLowerCase();

/// Screenshots folders of the usual phone brands ("Screenshots", "Screenshot", "Screen Shots", "Screen recordings" are NOT included).
bool isScreenshotPath(String path) {
  final dir = _norm(p.dirname(path));
  final last = dir.split('/').last;
  return last == 'screenshots' || last == 'screenshot' || last == 'screen shots' || last == 'screen_shots';
}

/// Pictures taken by the phone camera app (DCIM/Camera and the Fyleon GPS Camera album).
bool isCameraPath(String path) {
  final dir = _norm(p.dirname(path));
  return dir.endsWith('/dcim/camera') || dir.endsWith('/pictures/fyleon gps camera') || dir.endsWith('/dcim/100andro') || dir.endsWith('/dcim/100media');
}

bool isGif(FileItem f) => f.ext == 'gif';

/// The moment a picture belongs to on the timeline (file time; EXIF time is shown in the info sheet).
DateTime photoTime(FileItem f) => f.modified;

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

class PhotoGroup {
  const PhotoGroup({required this.key, required this.title, required this.items});

  /// Stable key (day: yyyy-mm-dd, month: yyyy-mm, year: yyyy).
  final String key;
  final String title;
  final List<FileItem> items;
}

String _two(int v) => v.toString().padLeft(2, '0');

String groupKey(DateTime t, GroupMode mode) => switch (mode) {
      GroupMode.day => '${t.year}-${_two(t.month)}-${_two(t.day)}',
      GroupMode.month => '${t.year}-${_two(t.month)}',
      GroupMode.year => '${t.year}',
    };

String groupTitle(DateTime t, GroupMode mode, {DateTime? now}) {
  final n = now ?? DateTime.now();
  switch (mode) {
    case GroupMode.year:
      return '${t.year}';
    case GroupMode.month:
      return '${_months[t.month - 1]} ${t.year}';
    case GroupMode.day:
      if (_sameDay(t, n)) return 'Today';
      if (_sameDay(t, n.subtract(const Duration(days: 1)))) return 'Yesterday';
      final base = '${_days[t.weekday - 1]}, ${t.day} ${_monthsShort[t.month - 1]}';
      return t.year == n.year ? base : '$base ${t.year}';
  }
}

/// Newest first, grouped by day / month / year.
List<PhotoGroup> groupPhotos(List<FileItem> items, GroupMode mode, {DateTime? now, DateTime Function(FileItem)? timeOf}) {
  final time = timeOf ?? photoTime;
  final sorted = [...items]..sort((a, b) => time(b).compareTo(time(a)));
  final out = <PhotoGroup>[];
  String? lastKey;
  List<FileItem>? bucket;
  for (final f in sorted) {
    final t = time(f);
    final k = groupKey(t, mode);
    if (k != lastKey) {
      bucket = <FileItem>[];
      out.add(PhotoGroup(key: k, title: groupTitle(t, mode, now: now), items: bucket));
      lastKey = k;
    }
    bucket!.add(f);
  }
  return out;
}

/// A device folder that contains pictures.
class PhotoAlbum {
  const PhotoAlbum({required this.path, required this.name, required this.count, required this.bytes, required this.cover});

  final String path;
  final String name;
  final int count;
  final int bytes;

  /// Newest picture of the folder.
  final FileItem cover;
}

int _albumRank(PhotoAlbum a) {
  if (isCameraPath('${a.path}/x')) return 0;
  if (isScreenshotPath('${a.path}/x')) return 1;
  return 2;
}

/// Albums = folders with pictures. Camera first, then Screenshots, then the biggest folders.
List<PhotoAlbum> groupAlbums(List<FileItem> items) {
  final byDir = <String, List<FileItem>>{};
  for (final f in items) {
    byDir.putIfAbsent(p.dirname(f.path), () => <FileItem>[]).add(f);
  }
  final out = <PhotoAlbum>[];
  byDir.forEach((dir, list) {
    var newest = list.first;
    var bytes = 0;
    for (final f in list) {
      bytes += f.size;
      if (photoTime(f).isAfter(photoTime(newest))) newest = f;
    }
    out.add(PhotoAlbum(path: dir, name: p.basename(dir).isEmpty ? dir : p.basename(dir), count: list.length, bytes: bytes, cover: newest));
  });
  out.sort((a, b) {
    final r = _albumRank(a).compareTo(_albumRank(b));
    if (r != 0) return r;
    final c = b.count.compareTo(a.count);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// The pictures that belong to a chip. [favorites] is the set of favorite paths.
List<FileItem> filterForTab(List<FileItem> all, GalleryTab tab, Set<String> favorites) {
  switch (tab) {
    case GalleryTab.all:
    case GalleryTab.albums:
    case GalleryTab.places:
      return all;
    case GalleryTab.favorites:
      return [for (final f in all) if (favorites.contains(f.path)) f];
    case GalleryTab.screenshots:
      return [for (final f in all) if (isScreenshotPath(f.path)) f];
    case GalleryTab.camera:
      return [for (final f in all) if (isCameraPath(f.path)) f];
    case GalleryTab.gifs:
      return [for (final f in all) if (isGif(f)) f];
  }
}

/// Pictures of one album folder.
List<FileItem> inAlbum(List<FileItem> all, String dir) => [for (final f in all) if (p.dirname(f.path) == dir) f];

/// "12 photos - 3.4 MB" helper for headers.
String countText(int n) => n == 1 ? '1 photo' : '$n photos';
