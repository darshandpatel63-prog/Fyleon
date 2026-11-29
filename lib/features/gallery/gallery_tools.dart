import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../files/domain/file_item.dart';
import 'gallery_logic.dart';

/// Tools for the Gallery that are pure (or run in an isolate): search, jump to date, rename patterns,
/// batch convert, collage, duplicates. Unit tested in test/session23_test.dart.

/// Tells open gallery screens that files changed (editor, markup, batch tools, collage saved something).
final ValueNotifier<int> galleryDirty = ValueNotifier<int>(0);

// ---------------------------------------------------------------- search + jump

bool matchesQuery(FileItem f, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return f.name.toLowerCase().contains(q) || p.dirname(f.path).toLowerCase().contains(q);
}

const double kGroupHeaderHeight = 44;
const double kGridGap = 2;

/// How many pictures per row and how wide one picture is, for a screen of [width] logical pixels.
({int cols, double tile}) timelineMetrics(double width, int columns) {
  final cols = width > 700 ? columns + 2 : columns;
  return (cols: cols, tile: (width - kGridGap * (cols - 1)) / cols);
}

/// Scroll offset of the start of every group (fixed header + grid rows), used by "Jump to date".
List<double> groupOffsets(List<PhotoGroup> groups, {required int cols, required double tile}) {
  final out = <double>[];
  var y = 0.0;
  for (final g in groups) {
    out.add(y);
    final rows = (g.items.length + cols - 1) ~/ cols;
    y += kGroupHeaderHeight + rows * tile + math.max(0, rows - 1) * kGridGap;
  }
  return out;
}

/// Groups are newest first. Returns the first group at or before the end of [day] (or the last group).
int groupIndexForDate(List<PhotoGroup> groups, DateTime day, {DateTime Function(FileItem)? timeOf}) {
  if (groups.isEmpty) return 0;
  final time = timeOf ?? photoTime;
  final end = DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
  for (var i = 0; i < groups.length; i++) {
    if (!time(groups[i].items.first).isAfter(end)) return i;
  }
  return groups.length - 1;
}

// ---------------------------------------------------------------- rename pattern

/// Pattern words: {n} = counter (zero padded to the size of the selection), {name} = old name without extension.
/// The extension is always kept. Returns null when the pattern cannot make a valid name.
String? renameWithPattern(String pattern, {required String original, required int index, required int total}) {
  final trimmed = pattern.trim();
  if (trimmed.isEmpty) return null;
  final digits = total.toString().length;
  final base = p.basenameWithoutExtension(original);
  final ext = p.extension(original);
  var name = trimmed.replaceAll('{n}', (index + 1).toString().padLeft(digits, '0')).replaceAll('{name}', base);
  if (!trimmed.contains('{n}') && !trimmed.contains('{name}') && total > 1) {
    name = '$name ${(index + 1).toString().padLeft(digits, '0')}';
  }
  if (RegExp(r'[\\/:*?"<>|]').hasMatch(name) || name.startsWith('.') || name.length > 120) return null;
  return '$name$ext';
}

// ---------------------------------------------------------------- batch convert

class BatchJob {
  const BatchJob({required this.src, required this.dst, this.maxSide = 0, this.quality = 88, this.format = 0, this.watermark = ''});

  final String src;
  final String dst;

  /// 0 = keep the size
  final int maxSide;
  final int quality;

  /// 0 = keep (PNG stays PNG, everything else JPEG), 1 = JPEG, 2 = PNG
  final int format;
  final String watermark;
}

/// Extension the output will have.
String batchExtension(String srcName, int format) {
  final e = p.extension(srcName).toLowerCase();
  if (format == 1) return '.jpg';
  if (format == 2) return '.png';
  return e == '.png' ? '.png' : '.jpg';
}

/// Only plain letters / digits / punctuation can be drawn by the built-in bitmap font.
String watermarkSafe(String s) => s.runes.where((r) => r >= 32 && r < 127).map(String.fromCharCode).join().trim();

/// Resize / compress / convert / strip metadata (re-encoding removes EXIF, GPS and the camera serial) / watermark.
/// Runs in an isolate. Returns true when the file was written.
Future<bool> batchConvert(BatchJob job) async {
  try {
    var im = img.decodeImage(await File(job.src).readAsBytes());
    if (im == null) return false;
    im = img.bakeOrientation(im);
    if (job.maxSide > 0 && (im.width > job.maxSide || im.height > job.maxSide)) {
      im = im.width >= im.height ? img.copyResize(im, width: job.maxSide) : img.copyResize(im, height: job.maxSide);
    }
    final mark = watermarkSafe(job.watermark);
    if (mark.isNotEmpty) {
      final side = math.max(im.width, im.height);
      final font = side > 2500 ? img.arial48 : (side > 1200 ? img.arial24 : img.arial14);
      final fs = side > 2500 ? 48 : (side > 1200 ? 24 : 14);
      final margin = (fs * 0.8).round();
      final x = math.max(margin, im.width - (mark.length * fs * 0.56).round() - margin);
      final y = math.max(margin, im.height - fs - margin);
      // dark shadow first, then white text, so it can be read on any picture
      img.drawString(im, mark, font: font, x: x + 2, y: y + 2, color: img.ColorRgba8(0, 0, 0, 160));
      img.drawString(im, mark, font: font, x: x, y: y, color: img.ColorRgba8(255, 255, 255, 235));
    }
    final png = p.extension(job.dst).toLowerCase() == '.png';
    final bytes = png ? img.encodePng(im) : img.encodeJpg(im, quality: job.quality.clamp(30, 100));
    await File(job.dst).writeAsBytes(bytes, flush: true);
    return true;
  } catch (_) {
    return false;
  }
}

// ---------------------------------------------------------------- collage

/// A collage layout: cells as fractions [x, y, w, h] of the canvas.
class CollageLayout {
  const CollageLayout(this.name, this.cells);

  final String name;
  final List<List<double>> cells;

  int get count => cells.length;
}

List<List<double>> _grid(int cols, int rows, [int? count]) {
  final out = <List<double>>[];
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      if (count != null && out.length >= count) return out;
      out.add([c / cols, r / rows, 1 / cols, 1 / rows]);
    }
  }
  return out;
}

/// Layouts that fit exactly [n] pictures (2..9), the first is the default.
List<CollageLayout> collageLayoutsFor(int n) {
  final all = <CollageLayout>[
    CollageLayout('Side by side', _grid(2, 1)),
    CollageLayout('Stacked', _grid(1, 2)),
    CollageLayout('3 columns', _grid(3, 1)),
    CollageLayout('3 rows', _grid(1, 3)),
    const CollageLayout('1 big + 2', [
      [0, 0, 0.6, 1],
      [0.6, 0, 0.4, 0.5],
      [0.6, 0.5, 0.4, 0.5],
    ]),
    CollageLayout('2 x 2', _grid(2, 2)),
    const CollageLayout('1 big + 3', [
      [0, 0, 1, 0.66],
      [0, 0.66, 1 / 3, 0.34],
      [1 / 3, 0.66, 1 / 3, 0.34],
      [2 / 3, 0.66, 1 / 3, 0.34],
    ]),
    CollageLayout('2 x 3', _grid(2, 3)),
    CollageLayout('3 x 2', _grid(3, 2)),
    CollageLayout('3 x 3', _grid(3, 3)),
  ];
  final fit = all.where((l) => l.count == n).toList();
  if (fit.isNotEmpty) return fit;
  final cols = math.sqrt(n).ceil();
  final rows = (n / cols).ceil();
  return [CollageLayout('Grid', _grid(cols, rows, n))];
}

/// The part of a [sw] x [sh] picture that fills a [cw] x [ch] cell without stretching: [x, y, w, h].
List<int> coverCrop(int sw, int sh, int cw, int ch) {
  final srcAspect = sw / sh;
  final cellAspect = cw / ch;
  if (srcAspect > cellAspect) {
    final w = (sh * cellAspect).round().clamp(1, sw);
    return [((sw - w) / 2).round(), 0, w, sh];
  }
  final h = (sw / cellAspect).round().clamp(1, sh);
  return [0, ((sh - h) / 2).round(), sw, h];
}

/// Pixel rectangle [x, y, w, h] of a cell, with [spacing] pixels between pictures and around the edge.
List<int> cellPixels(List<double> cell, int width, int height, int spacing) {
  final half = spacing / 2;
  final x = (cell[0] * width + half).round();
  final y = (cell[1] * height + half).round();
  final w = math.max(1, (cell[2] * width - spacing).round());
  final h = math.max(1, (cell[3] * height - spacing).round());
  return [x, y, w, h];
}

class CollageJob {
  const CollageJob({required this.paths, required this.cells, required this.width, required this.height, this.spacing = 0, this.background = 0xFFFFFFFF, this.quality = 90});

  final List<String> paths;
  final List<List<double>> cells;
  final int width;
  final int height;
  final int spacing;
  final int background;
  final int quality;
}

/// Builds the collage and returns JPEG bytes (null when nothing could be read). Runs in an isolate.
Uint8List? composeCollage(CollageJob job) {
  final canvas = img.Image(width: job.width, height: job.height);
  img.fill(canvas, color: img.ColorRgb8((job.background >> 16) & 255, (job.background >> 8) & 255, job.background & 255));
  var drawn = 0;
  for (var i = 0; i < job.cells.length && i < job.paths.length; i++) {
    try {
      var im = img.decodeImage(File(job.paths[i]).readAsBytesSync());
      if (im == null) continue;
      im = img.bakeOrientation(im);
      final r = cellPixels(job.cells[i], job.width, job.height, job.spacing);
      final c = coverCrop(im.width, im.height, r[2], r[3]);
      final part = img.copyCrop(im, x: c[0], y: c[1], width: c[2], height: c[3]);
      final tile = img.copyResize(part, width: r[2], height: r[3], interpolation: img.Interpolation.average);
      img.compositeImage(canvas, tile, dstX: r[0], dstY: r[1]);
      drawn++;
    } catch (_) {}
  }
  if (drawn == 0) return null;
  return Uint8List.fromList(img.encodeJpg(canvas, quality: job.quality));
}

// ---------------------------------------------------------------- duplicates

class DupInput {
  const DupInput(this.path, this.size);

  final String path;
  final int size;
}

/// Exact duplicates only: same size AND same SHA-256. Never deletes anything. Runs in an isolate.
/// Every group has at least two paths.
Future<List<List<String>>> findDuplicateGroups(List<DupInput> files) async {
  final bySize = <int, List<DupInput>>{};
  for (final f in files) {
    if (f.size <= 0) continue;
    bySize.putIfAbsent(f.size, () => []).add(f);
  }
  final out = <List<String>>[];
  for (final same in bySize.values) {
    if (same.length < 2) continue;
    final byHash = <String, List<String>>{};
    for (final f in same) {
      try {
        final digest = await sha256.bind(File(f.path).openRead()).first;
        byHash.putIfAbsent(digest.toString(), () => []).add(f.path);
      } catch (_) {}
    }
    for (final g in byHash.values) {
      if (g.length >= 2) out.add(g);
    }
  }
  out.sort((a, b) => b.length.compareTo(a.length));
  return out;
}

/// In every duplicate group keep the OLDEST file (most likely the original) and return the rest as the suggestion to delete.
List<String> suggestDuplicatesToRemove(List<List<String>> groups, DateTime Function(String path) modified) {
  final out = <String>[];
  for (final g in groups) {
    final sorted = [...g]..sort((a, b) => modified(a).compareTo(modified(b)));
    out.addAll(sorted.skip(1));
  }
  return out;
}
