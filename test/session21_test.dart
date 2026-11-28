import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:fyleon/features/files/domain/file_item.dart';
import 'package:fyleon/features/files/domain/file_kind.dart';
import 'package:fyleon/features/gallery/edit_history.dart';
import 'package:fyleon/features/gallery/exif_reader.dart';
import 'package:fyleon/features/gallery/gallery_logic.dart';
import 'package:fyleon/features/viewer/image_editor_screen.dart';

FileItem photo(String path, DateTime t, {int size = 1000}) =>
    FileItem(path: path, name: path.split('/').last, size: size, modified: t, added: t, kind: FileKind.image);

/// Builds a tiny JPEG: SOI + APP1(EXIF, little endian) + SOS marker + data + EOI.
Uint8List jpegWithExif({int orientation = 1, bool gps = true}) {
  final tiff = <int>[];
  void u16(int v) => tiff.addAll([v & 255, (v >> 8) & 255]);
  void u32(int v) => tiff.addAll([v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255]);
  tiff.addAll([0x49, 0x49]);
  u16(42);
  u32(8);
  // IFD0 at 8: 3 entries (orientation, exifPtr, gpsPtr)
  final entries = gps ? 3 : 2;
  u16(entries);
  u16(0x0112); u16(3); u32(1); u16(orientation); u16(0);
  u16(0x8769); u16(4); u32(1); u32(8 + 2 + 12 * entries + 4);
  if (gps) {
    u16(0x8825); u16(4); u32(1); u32(8 + 2 + 12 * entries + 4 + 2 + 12);
  }
  u32(0);
  // Exif IFD: 1 entry: ISO 400
  u16(1);
  u16(0x8827); u16(3); u32(1); u16(400); u16(0);
  if (gps) {
    // GPS IFD at known offset: lat ref N, lat (rational x3 at offset), lon ref E, lon
    final gpsStart = tiff.length;
    u16(4);
    final valuesAt = gpsStart + 2 + 12 * 4 + 4;
    u16(1); u16(2); u32(2); tiff.addAll([0x4E, 0, 0, 0]);
    u16(2); u16(5); u32(3); u32(valuesAt);
    u16(3); u16(2); u32(2); tiff.addAll([0x45, 0, 0, 0]);
    u16(4); u16(5); u32(3); u32(valuesAt + 24);
    u32(0);
    // 22 deg 18 min 0 s ; 73 deg 12 min 36 s
    for (final r in [[22, 1], [18, 1], [0, 1], [73, 1], [12, 1], [36, 1]]) {
      u32(r[0]);
      u32(r[1]);
    }
  }
  final body = <int>[0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
  final len = body.length + 2;
  return Uint8List.fromList([
    0xFF, 0xD8,
    0xFF, 0xE1, (len >> 8) & 255, len & 255, ...body,
    0xFF, 0xDA, 0x00, 0x02, 1, 2, 3, 4,
    0xFF, 0xD9,
  ]);
}

void main() {
  final now = DateTime(2026, 11, 28, 12);

  test('group titles', () {
    expect(groupTitle(DateTime(2026, 11, 28, 9), GroupMode.day, now: now), 'Today');
    expect(groupTitle(DateTime(2026, 11, 27, 9), GroupMode.day, now: now), 'Yesterday');
    expect(groupTitle(DateTime(2026, 11, 20), GroupMode.day, now: now), 'Fri, 20 Nov');
    expect(groupTitle(DateTime(2025, 3, 2), GroupMode.day, now: now), 'Sun, 2 Mar 2025');
    expect(groupTitle(DateTime(2026, 11, 3), GroupMode.month, now: now), 'November 2026');
    expect(groupTitle(DateTime(2024, 1, 1), GroupMode.year, now: now), '2024');
  });

  test('groupPhotos is newest first and groups by mode', () {
    final items = [
      photo('/s/a.jpg', DateTime(2026, 11, 27, 8)),
      photo('/s/b.jpg', DateTime(2026, 11, 28, 8)),
      photo('/s/c.jpg', DateTime(2026, 11, 28, 20)),
      photo('/s/d.jpg', DateTime(2026, 10, 1)),
    ];
    final days = groupPhotos(items, GroupMode.day, now: now);
    expect(days.map((g) => g.title), ['Today', 'Yesterday', 'Thu, 1 Oct']);
    expect(days.first.items.map((f) => f.name), ['c.jpg', 'b.jpg']);
    final months = groupPhotos(items, GroupMode.month, now: now);
    expect(months.map((g) => g.items.length), [3, 1]);
    expect(groupPhotos(items, GroupMode.year, now: now).length, 1);
    expect(groupPhotos(const [], GroupMode.day), isEmpty);
  });

  test('screenshot / camera / gif detection', () {
    expect(isScreenshotPath('/storage/emulated/0/Pictures/Screenshots/x.png'), isTrue);
    expect(isScreenshotPath('/storage/emulated/0/DCIM/Screenshots/x.png'), isTrue);
    expect(isScreenshotPath('/storage/emulated/0/Pictures/MyScreenshotsOld/x.png'), isFalse);
    expect(isCameraPath('/storage/emulated/0/DCIM/Camera/IMG_1.jpg'), isTrue);
    expect(isCameraPath('/storage/emulated/0/Pictures/Fyleon GPS Camera/a.jpg'), isTrue);
    expect(isCameraPath('/storage/emulated/0/DCIM/Other/a.jpg'), isFalse);
    expect(isGif(photo('/s/a.GIF', now)), isTrue);
  });

  test('albums: camera first, then screenshots, then biggest', () {
    final t = DateTime(2026, 11, 1);
    final items = [
      photo('/r/Pictures/WhatsApp/1.jpg', t),
      photo('/r/Pictures/WhatsApp/2.jpg', t.add(const Duration(days: 1))),
      photo('/r/Pictures/WhatsApp/3.jpg', t),
      photo('/r/Pictures/Screenshots/1.png', t),
      photo('/r/DCIM/Camera/1.jpg', t),
    ];
    final albums = groupAlbums(items);
    expect(albums.map((a) => a.name), ['Camera', 'Screenshots', 'WhatsApp']);
    expect(albums.last.count, 3);
    expect(albums.last.cover.name, '2.jpg');
  });

  test('tab filters', () {
    final items = [
      photo('/r/DCIM/Camera/1.jpg', now),
      photo('/r/Pictures/Screenshots/2.png', now),
      photo('/r/x/3.gif', now),
    ];
    expect(filterForTab(items, GalleryTab.camera, {}).length, 1);
    expect(filterForTab(items, GalleryTab.screenshots, {}).length, 1);
    expect(filterForTab(items, GalleryTab.gifs, {}).length, 1);
    expect(filterForTab(items, GalleryTab.favorites, {'/r/x/3.gif'}).single.name, '3.gif');
    expect(filterForTab(items, GalleryTab.all, {}).length, 3);
    expect(inAlbum(items, '/r/x').length, 1);
  });

  test('EXIF: orientation, ISO and GPS are read', () {
    final x = parseExif(jpegWithExif(orientation: 6));
    expect(x.orientation, 6);
    expect(x.iso, 400);
    expect(x.hasGps, isTrue);
    expect(x.lat, closeTo(22.3, 1e-6));
    expect(x.lon, closeTo(73.21, 1e-6));
  });

  test('EXIF: file without GPS and garbage input never throw', () {
    final x = parseExif(jpegWithExif(gps: false));
    expect(x.hasGps, isFalse);
    expect(x.iso, 400);
    expect(parseExif(Uint8List.fromList([1, 2, 3])).isEmpty, isTrue);
    expect(parseExif(Uint8List(0)).isEmpty, isTrue);
  });

  test('exposure / aperture text', () {
    expect(const ExifData(exposure: 0.008).exposureText, '1/125 s');
    expect(const ExifData(exposure: 2).exposureText, '2 s');
    expect(const ExifData(fNumber: 1.8).apertureText, 'f/1.8');
    expect(const ExifData(fNumber: 2.0).apertureText, 'f/2');
    expect(const ExifData(make: 'Google', model: 'Pixel 8').camera, 'Google Pixel 8');
    expect(const ExifData(make: 'Canon', model: 'Canon EOS R5').camera, 'Canon EOS R5');
  });

  test('stripJpegMetadata removes EXIF (GPS) and keeps the picture data', () {
    final src = jpegWithExif();
    final out = stripJpegMetadata(src)!;
    expect(out.length, lessThan(src.length));
    expect(parseExif(out).hasGps, isFalse);
    expect(parseExif(out).iso, isNull);
    // starts with SOI, ends with the original scan + EOI
    expect(out.sublist(0, 2), [0xFF, 0xD8]);
    expect(out.sublist(out.length - 8), [0x00, 0x02, 1, 2, 3, 4, 0xFF, 0xD9]);
    expect(stripJpegMetadata(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
  });

  group('editor part 2', () {
    test('EditHistory: commit, undo, redo', () {
      final h = EditHistory<int>(0);
      h.commit(1);
      h.commit(2);
      expect(h.current, 2);
      expect(h.canUndo, isTrue);
      expect(h.undo(), isTrue);
      expect(h.current, 1);
      expect(h.canRedo, isTrue);
      expect(h.redo(), isTrue);
      expect(h.current, 2);
      expect(h.redo(), isFalse);
      h.undo();
      h.undo();
      expect(h.current, 0);
      expect(h.canUndo, isFalse);
      expect(h.undo(), isFalse);
    });

    test('EditHistory: a slider drag is ONE step, a touch without change is skipped', () {
      final h = EditHistory<int>(0);
      h.checkpoint();
      h.update(1);
      h.update(5);
      h.update(9);
      expect(h.current, 9);
      h.checkpoint(); // touched, not moved
      expect(h.undo(), isTrue);
      expect(h.current, 0);
      expect(h.canUndo, isFalse);
    });

    test('EditHistory: a new change clears redo, limit keeps memory small', () {
      final h = EditHistory<int>(0, limit: 3);
      for (var i = 1; i <= 10; i++) {
        h.commit(i);
      }
      var steps = 0;
      while (h.undo()) {
        steps++;
      }
      expect(steps, 3);
      h.redo();
      h.commit(99);
      expect(h.canRedo, isFalse);
    });

    test('EditParams: equality, identity with the new fields', () {
      expect(const EditParams(), const EditParams());
      expect(const EditParams(warmth: 0.2) == const EditParams(warmth: 0.3), isFalse);
      expect(const EditParams(exposure: 0.5).isIdentity, isFalse);
      expect(const EditParams(sharpen: 0.4).isIdentity, isFalse);
      expect(const EditParams(vignette: 0.4).isIdentity, isFalse);
      expect(const EditParams().copyWith(warmth: 0.5).warmth, 0.5);
    });

    test('applyLight: +1 stop doubles, -1 stop halves, warmth moves red up and blue down', () {
      img.Image make() {
        final im = img.Image(width: 2, height: 1);
        im.setPixelRgb(0, 0, 100, 100, 100);
        im.setPixelRgb(1, 0, 200, 50, 10);
        return im;
      }

      final up = applyLight(make(), exposure: 1);
      expect([up.getPixel(0, 0).r, up.getPixel(0, 0).g, up.getPixel(0, 0).b], [200, 200, 200]);
      expect(up.getPixel(1, 0).r, 255);
      expect(up.getPixel(1, 0).g, 100);
      final down = applyLight(make(), exposure: -1);
      expect(down.getPixel(0, 0).r, 50);
      final warm = applyLight(make(), warmth: 1);
      expect(warm.getPixel(0, 0).r, greaterThan(100));
      expect(warm.getPixel(0, 0).b, lessThan(100));
      final same = make();
      expect(identical(applyLight(same), same), isTrue);
    });

    test('applyEdits runs the new steps and keeps the size', () {
      final im = img.Image(width: 40, height: 30);
      img.fill(im, color: img.ColorRgb8(120, 130, 140));
      final src = Uint8List.fromList(img.encodePng(im));
      final out = applyEdits(EditJob(bytes: src, path: '', params: const EditParams(exposure: 0.5, warmth: 0.4, sharpen: 0.5, vignette: 0.5), png: true));
      expect(out, isNotNull);
      final back = img.decodePng(out!)!;
      expect(back.width, 40);
      expect(back.height, 30);
    });
  });
}
