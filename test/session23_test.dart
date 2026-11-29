import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'dart:ui' show Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/files/domain/file_item.dart';
import 'package:fyleon/features/files/domain/file_kind.dart';
import 'package:fyleon/features/gallery/gallery_logic.dart';
import 'package:fyleon/features/gallery/gallery_tools.dart';
import 'package:fyleon/features/gallery/photo_index.dart';
import 'package:fyleon/features/gallery/markup_screen.dart';
import 'package:fyleon/features/viewer/image_editor_screen.dart';
import 'package:image/image.dart' as img;

FileItem photo(String path, DateTime t, {int size = 1000}) =>
    FileItem(path: path, name: path.split('/').last, size: size, modified: t, added: t, kind: FileKind.image);

Uint8List solidPng(int w, int h, int r, int g, int b) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(im));
}

/// Tiny JPEG with EXIF: orientation 1, ISO 400 and GPS 22 18 0 N / 73 12 36 E.
Uint8List jpegWithGps() {
  final tiff = <int>[];
  void u16(int v) => tiff.addAll([v & 255, (v >> 8) & 255]);
  void u32(int v) => tiff.addAll([v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255]);
  tiff.addAll([0x49, 0x49]);
  u16(42);
  u32(8);
  u16(3);
  u16(0x0112); u16(3); u32(1); u16(1); u16(0);
  u16(0x8769); u16(4); u32(1); u32(8 + 2 + 36 + 4);
  u16(0x8825); u16(4); u32(1); u32(8 + 2 + 36 + 4 + 2 + 12);
  u32(0);
  u16(1);
  u16(0x8827); u16(3); u32(1); u16(400); u16(0);
  final gpsStart = tiff.length;
  u16(4);
  final valuesAt = gpsStart + 2 + 48 + 4;
  u16(1); u16(2); u32(2); tiff.addAll([0x4E, 0, 0, 0]);
  u16(2); u16(5); u32(3); u32(valuesAt);
  u16(3); u16(2); u32(2); tiff.addAll([0x45, 0, 0, 0]);
  u16(4); u16(5); u32(3); u32(valuesAt + 24);
  u32(0);
  for (final r in [[22, 1], [18, 1], [0, 1], [73, 1], [12, 1], [36, 1]]) {
    u32(r[0]);
    u32(r[1]);
  }
  final body = <int>[0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
  final len = body.length + 2;
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, (len >> 8) & 255, len & 255, ...body, 0xFF, 0xDA, 0x00, 0x02, 1, 2, 3, 4, 0xFF, 0xD9]);
}

void main() {
  late Directory tmp;
  setUpAll(() => tmp = Directory.systemTemp.createTempSync('fyleon_s23_'));
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('search, metrics, jump to date', () {
    test('matchesQuery looks at the name and the folder, ignores case', () {
      final f = photo('/r/Pictures/Goa Trip/IMG_001.jpg', DateTime(2026, 1, 1));
      expect(matchesQuery(f, ''), isTrue);
      expect(matchesQuery(f, 'img_0'), isTrue);
      expect(matchesQuery(f, 'goa'), isTrue);
      expect(matchesQuery(f, 'paris'), isFalse);
    });

    test('timelineMetrics', () {
      final m = timelineMetrics(400, 4);
      expect(m.cols, 4);
      expect(m.tile, closeTo(98.5, 1e-9));
      expect(timelineMetrics(800, 4).cols, 6);
    });

    test('groupOffsets adds a fixed header and the grid rows of every group', () {
      final t = DateTime(2026, 11, 28, 10);
      final big = [for (var i = 0; i < 5; i++) photo('/a/$i.jpg', t.subtract(Duration(minutes: i)))];
      final small = [photo('/a/old.jpg', DateTime(2026, 10, 1))];
      final groups = groupPhotos([...big, ...small], GroupMode.month, now: t);
      expect(groups.length, 2);
      final offsets = groupOffsets(groups, cols: 4, tile: 100);
      expect(offsets[0], 0);
      // header 44 + 2 rows of 100 + one gap of 2
      expect(offsets[1], closeTo(kGroupHeaderHeight + 200 + kGridGap, 1e-9));
    });

    test('groupIndexForDate picks the group on or before the day', () {
      final items = [
        photo('/a/1.jpg', DateTime(2026, 11, 28, 9)),
        photo('/a/2.jpg', DateTime(2026, 11, 27, 9)),
        photo('/a/3.jpg', DateTime(2026, 10, 1, 9)),
      ];
      final groups = groupPhotos(items, GroupMode.day, now: DateTime(2026, 11, 28, 12));
      expect(groupIndexForDate(groups, DateTime(2026, 11, 27)), 1);
      expect(groupIndexForDate(groups, DateTime(2026, 11, 30)), 0);
      expect(groupIndexForDate(groups, DateTime(2026, 10, 15)), 2);
      expect(groupIndexForDate(groups, DateTime(2026, 9, 1)), 2);
      expect(groupIndexForDate(const [], DateTime(2026, 9, 1)), 0);
    });
  });

  group('rename pattern', () {
    test('counter, old name, extension kept', () {
      expect(renameWithPattern('Holiday {n}', original: '/a/IMG_1.JPG', index: 0, total: 12), 'Holiday 01.JPG');
      expect(renameWithPattern('{name}_x', original: '/a/IMG_1.jpg', index: 0, total: 1), 'IMG_1_x.jpg');
      expect(renameWithPattern('Trip', original: '/a/a.jpg', index: 1, total: 3), 'Trip 2.jpg');
      expect(renameWithPattern('Trip', original: '/a/a.jpg', index: 0, total: 1), 'Trip.jpg');
    });

    test('bad names are refused', () {
      expect(renameWithPattern('', original: '/a/a.jpg', index: 0, total: 1), isNull);
      expect(renameWithPattern('a/b', original: '/a/a.jpg', index: 0, total: 1), isNull);
      expect(renameWithPattern('.hidden', original: '/a/a.jpg', index: 0, total: 1), isNull);
    });
  });

  group('batch convert', () {
    test('extension and watermark helpers', () {
      expect(batchExtension('a.PNG', 0), '.png');
      expect(batchExtension('a.jpeg', 0), '.jpg');
      expect(batchExtension('a.webp', 0), '.jpg');
      expect(batchExtension('a.png', 1), '.jpg');
      expect(batchExtension('a.jpg', 2), '.png');
      expect(watermarkSafe('Darshan \u00a9'), 'Darshan');
      expect(watermarkSafe('  '), '');
    });

    test('resize keeps the shape; unreadable files report false', () async {
      final src = File('${tmp.path}/big.png')..writeAsBytesSync(solidPng(100, 50, 200, 30, 30));
      final dst = '${tmp.path}/small.jpg';
      expect(await batchConvert(BatchJob(src: src.path, dst: dst, maxSide: 50, quality: 80)), isTrue);
      final out = img.decodeJpg(File(dst).readAsBytesSync())!;
      expect(out.width, 50);
      expect(out.height, 25);
      final bad = File('${tmp.path}/bad.png')..writeAsBytesSync([1, 2, 3, 4]);
      expect(await batchConvert(BatchJob(src: bad.path, dst: '${tmp.path}/bad_out.jpg')), isFalse);
    });

    test('watermark and PNG output keep the size when maxSide is 0', () async {
      final src = File('${tmp.path}/wm.png')..writeAsBytesSync(solidPng(120, 60, 20, 120, 200));
      final dst = '${tmp.path}/wm_out.png';
      expect(await batchConvert(BatchJob(src: src.path, dst: dst, watermark: 'Fyleon')), isTrue);
      final out = img.decodePng(File(dst).readAsBytesSync())!;
      expect(out.width, 120);
      expect(out.height, 60);
    });
  });

  group('collage', () {
    test('layouts that fit the number of pictures', () {
      expect(collageLayoutsFor(2).first.name, 'Side by side');
      expect(collageLayoutsFor(3).length, 3);
      expect(collageLayoutsFor(4).length, 2);
      expect(collageLayoutsFor(9).single.name, '3 x 3');
      final seven = collageLayoutsFor(7);
      expect(seven.single.count, 7);
      expect(collageLayoutsFor(5).single.count, 5);
      for (var n = 2; n <= 9; n++) {
        for (final l in collageLayoutsFor(n)) {
          expect(l.count, n);
          for (final c in l.cells) {
            expect(c[0] + c[2], lessThanOrEqualTo(1.0000001));
            expect(c[1] + c[3], lessThanOrEqualTo(1.0000001));
          }
        }
      }
    });

    test('coverCrop fills the cell without stretching', () {
      expect(coverCrop(4000, 3000, 100, 100), [500, 0, 3000, 3000]);
      expect(coverCrop(3000, 4000, 200, 100), [0, 1250, 3000, 1500]);
      expect(coverCrop(100, 100, 100, 100), [0, 0, 100, 100]);
    });

    test('cellPixels leaves space between pictures', () {
      expect(cellPixels([0, 0, 0.5, 1], 1000, 1000, 20), [10, 10, 480, 980]);
      expect(cellPixels([0.5, 0, 0.5, 1], 1000, 1000, 0), [500, 0, 500, 1000]);
    });

    test('composeCollage puts the pictures into their cells', () {
      final a = File('${tmp.path}/red.png')..writeAsBytesSync(solidPng(60, 40, 230, 20, 20));
      final b = File('${tmp.path}/blue.png')..writeAsBytesSync(solidPng(40, 60, 20, 20, 230));
      final bytes = composeCollage(CollageJob(paths: [a.path, b.path], cells: collageLayoutsFor(2).first.cells, width: 200, height: 100));
      expect(bytes, isNotNull);
      final out = img.decodeJpg(bytes!)!;
      expect(out.width, 200);
      expect(out.height, 100);
      final left = out.getPixel(50, 50);
      final right = out.getPixel(150, 50);
      expect(left.r, greaterThan(150));
      expect(left.b, lessThan(100));
      expect(right.b, greaterThan(150));
      expect(right.r, lessThan(100));
      expect(composeCollage(CollageJob(paths: ['/nope.png'], cells: collageLayoutsFor(2).first.cells, width: 50, height: 50)), isNull);
    });
  });

  group('duplicates', () {
    test('same size AND same content only', () async {
      final a = File('${tmp.path}/d1.jpg')..writeAsStringSync('abc');
      final b = File('${tmp.path}/d2.jpg')..writeAsStringSync('abc');
      final c = File('${tmp.path}/d3.jpg')..writeAsStringSync('abd');
      final d = File('${tmp.path}/d4.jpg')..writeAsStringSync('x');
      final groups = await findDuplicateGroups([DupInput(a.path, 3), DupInput(b.path, 3), DupInput(c.path, 3), DupInput(d.path, 1)]);
      expect(groups.length, 1);
      expect(groups.single.toSet(), {a.path, b.path});
    });

    test('suggestion keeps the oldest copy of every group', () {
      final times = {'/a': DateTime(2026, 1, 1), '/b': DateTime(2026, 2, 1), '/c': DateTime(2025, 5, 1), '/d': DateTime(2026, 3, 1)};
      final rm = suggestDuplicatesToRemove([
        ['/a', '/b'],
        ['/d', '/c'],
      ], (p) => times[p]!);
      expect(rm.toSet(), {'/b', '/d'});
    });
  });

  group('editor: straighten, highlights, shadows, tint', () {
    test('straightenCropSize', () {
      expect(straightenCropSize(1000, 500, 0), (w: 1000, h: 500));
      final r = straightenCropSize(1000, 500, 10);
      expect(r.w, lessThan(1000));
      expect(r.h, lessThan(500));
      expect(r.w / r.h, closeTo(2, 0.02));
      expect(straightenCropSize(1000, 500, -10), r);
    });

    test('new fields count for identity / equality', () {
      expect(const EditParams(straighten: 2).isIdentity, isFalse);
      expect(const EditParams(highlights: 0.2).isIdentity, isFalse);
      expect(const EditParams(shadows: -0.2).isIdentity, isFalse);
      expect(const EditParams(tint: 0.1).isIdentity, isFalse);
      expect(const EditParams(tint: 0.1) == const EditParams(tint: 0.2), isFalse);
      expect(const EditParams().copyWith(shadows: 0.5).shadows, 0.5);
    });

    test('highlights darken bright parts, shadows lift dark parts, tint moves green', () {
      img.Image px(int v) {
        final im = img.Image(width: 1, height: 1);
        im.setPixelRgb(0, 0, v, v, v);
        return im;
      }

      final hi = applyLight(px(170), highlights: -1).getPixel(0, 0);
      expect(hi.r, lessThan(170));
      expect(hi.r, greaterThan(100));
      final sh = applyLight(px(85), shadows: 1).getPixel(0, 0);
      expect(sh.r, greaterThan(85));
      final white = applyLight(px(255), highlights: -1, shadows: 1).getPixel(0, 0);
      expect(white.r, 255);
      final black = applyLight(px(0), highlights: 1, shadows: 1).getPixel(0, 0);
      expect(black.r, 0);
      final t = applyLight(px(100), tint: 1).getPixel(0, 0);
      expect(t.g, lessThan(100));
      expect(t.r, greaterThan(100));
    });

    test('applyEdits straighten crops to the biggest clean rectangle', () {
      final src = solidPng(80, 40, 120, 130, 140);
      final out = applyEdits(EditJob(bytes: src, path: '', params: const EditParams(straighten: 5), png: true));
      expect(out, isNotNull);
      final back = img.decodePng(out!)!;
      final size = straightenCropSize(80, 40, 5);
      expect(back.width, size.w);
      expect(back.height, size.h);
    });
  });

  group('markup', () {
    test('arrow head wings sit behind the tip, on both sides', () {
      final w = arrowWings(Offset.zero, const Offset(10, 0), 5);
      expect(w.$1.dx, closeTo(10 - 5 * math.cos(0.5), 1e-6));
      expect(w.$2.dx, closeTo(10 - 5 * math.cos(0.5), 1e-6));
      expect(w.$1.dy, closeTo(-w.$2.dy, 1e-6));
      expect(w.$1.dy.abs(), closeTo(5 * math.sin(0.5), 1e-6));
    });
  });

  group('photo index, date taken, places', () {
    test('PhotoMeta survives the cache file (json)', () {
      const m = PhotoMeta(size: 10, modMs: 20, takenMs: 30, lat: 1.5, lon: -2.5);
      final back = PhotoMeta.fromJson(m.toJson())!;
      expect(back.size, 10);
      expect(back.modMs, 20);
      expect(back.takenMs, 30);
      expect(back.lat, 1.5);
      expect(back.lon, -2.5);
      expect(back.hasGps, isTrue);
      final none = PhotoMeta.fromJson(const PhotoMeta(size: 1, modMs: 2).toJson())!;
      expect(none.hasGps, isFalse);
      expect(PhotoMeta.fromJson('broken'), isNull);
      expect(PhotoMeta.fromJson([1, 2]), isNull);
    });

    test('takenTime is null when unknown', () {
      final f = photo('/a/1.jpg', DateTime(2026, 1, 1));
      expect(takenTime(f, null), isNull);
      expect(takenTime(f, {'/a/1.jpg': const PhotoMeta(size: 1, modMs: 1)}), isNull);
      final t = DateTime(2020, 5, 6, 7, 8, 9);
      expect(takenTime(f, {'/a/1.jpg': PhotoMeta(size: 1, modMs: 1, takenMs: t.millisecondsSinceEpoch)}), t);
    });

    test('timeline can use the date taken instead of the file date', () {
      final a = photo('/a/a.jpg', DateTime(2026, 11, 28)); // copied today, taken in 2019
      final b = photo('/a/b.jpg', DateTime(2026, 11, 27));
      final taken = {'/a/a.jpg': DateTime(2019, 3, 1)};
      DateTime timeOf(FileItem f) => taken[f.path] ?? f.modified;
      final groups = groupPhotos([a, b], GroupMode.year, timeOf: timeOf);
      expect(groups.map((g) => g.title), ['2026', '2019']);
      expect(groups.last.items.single.name, 'a.jpg');
      expect(groupIndexForDate(groups, DateTime(2019, 6, 1), timeOf: timeOf), 1);
    });

    test('places: pictures close together form one place, far ones another', () {
      final t = DateTime(2026, 1, 1);
      final items = [
        photo('/a/1.jpg', t),
        photo('/a/2.jpg', t.add(const Duration(days: 1))),
        photo('/a/3.jpg', t),
        photo('/a/4.jpg', t),
      ];
      final idx = {
        '/a/1.jpg': const PhotoMeta(size: 1, modMs: 1, lat: 22.3000, lon: 73.2000),
        '/a/2.jpg': const PhotoMeta(size: 1, modMs: 1, lat: 22.3050, lon: 73.2040),
        '/a/3.jpg': const PhotoMeta(size: 1, modMs: 1, lat: 28.6, lon: 77.2),
        // /a/4.jpg has no GPS
      };
      final places = clusterPlaces(items, idx);
      expect(places.length, 2);
      expect(places.first.items.length, 2);
      expect(places.first.cover.name, '2.jpg'); // newest first
      expect(places.first.lat, closeTo(22.3025, 1e-6));
      expect(places.last.items.single.name, '3.jpg');
      expect(clusterPlaces(items, {}), isEmpty);
    });

    test('readPhotoMetas reads GPS from a real file and skips unreadable ones', () async {
      final f = File('${tmp.path}/gps.jpg')..writeAsBytesSync(jpegWithGps());
      final plain = File('${tmp.path}/plain.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
      final out = await readPhotoMetas([IndexInput(f.path, 5, 6), IndexInput(plain.path, 4, 7)]);
      expect(out[f.path]!.hasGps, isTrue);
      expect(out[f.path]!.lat, closeTo(22.3, 1e-6));
      expect(out[f.path]!.lon, closeTo(73.21, 1e-6));
      expect(out[f.path]!.size, 5);
      expect(out[plain.path]!.hasGps, isFalse);
      expect(isExifPicture('/x/A.JPG'), isTrue);
      expect(isExifPicture('/x/a.png'), isFalse);
    });

    test('Places chip uses all pictures like Albums', () {
      final items = [photo('/a/1.jpg', DateTime(2026, 1, 1))];
      expect(filterForTab(items, GalleryTab.places, {}).length, 1);
      expect(GalleryTab.places.label, 'Places');
    });
  });
}
