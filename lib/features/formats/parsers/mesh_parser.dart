import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

// 3D models: STL (binary + ASCII) and OBJ. Pure Dart, tested. Output = vertices (x, y, z) + triangles (3 indexes).

class Mesh {
  Mesh(this.vertices, this.triangles);

  final Float32List vertices;
  final Uint32List triangles;

  int get vertexCount => vertices.length ~/ 3;
  int get triangleCount => triangles.length ~/ 3;

  /// (minX, minY, minZ, maxX, maxY, maxZ)
  List<double> get bounds {
    if (vertices.isEmpty) return const [0, 0, 0, 0, 0, 0];
    var a = [double.infinity, double.infinity, double.infinity];
    var b = [-double.infinity, -double.infinity, -double.infinity];
    for (var i = 0; i < vertices.length; i += 3) {
      for (var k = 0; k < 3; k++) {
        final v = vertices[i + k];
        if (v < a[k]) a[k] = v;
        if (v > b[k]) b[k] = v;
      }
    }
    return [...a, ...b];
  }

  /// Centred at 0 and scaled so the biggest side is 2 (for drawing).
  Mesh normalized() {
    final bb = bounds;
    final cx = (bb[0] + bb[3]) / 2, cy = (bb[1] + bb[4]) / 2, cz = (bb[2] + bb[5]) / 2;
    final size = math.max(bb[3] - bb[0], math.max(bb[4] - bb[1], bb[5] - bb[2]));
    final s = size <= 0 ? 1.0 : 2 / size;
    final v = Float32List(vertices.length);
    for (var i = 0; i < vertices.length; i += 3) {
      v[i] = (vertices[i] - cx) * s;
      v[i + 1] = (vertices[i + 1] - cy) * s;
      v[i + 2] = (vertices[i + 2] - cz) * s;
    }
    return Mesh(v, triangles);
  }
}

bool _looksAsciiStl(Uint8List b) {
  if (b.length < 6) return false;
  final head = latin1.decode(b.sublist(0, b.length < 512 ? b.length : 512)).trimLeft().toLowerCase();
  if (!head.startsWith('solid')) return false;
  // some binary files also start with "solid": check the size formula of binary STL
  if (b.length >= 84) {
    final n = ByteData.sublistView(b).getUint32(80, Endian.little);
    if (84 + n * 50 == b.length) return false;
  }
  return head.contains('facet') || head.contains('endsolid') || b.length < 84;
}

Mesh parseStl(Uint8List b, {int maxTriangles = 3000000}) {
  if (_looksAsciiStl(b)) {
    final verts = <double>[];
    final re = RegExp(r'vertex\s+(\S+)\s+(\S+)\s+(\S+)', caseSensitive: false);
    for (final m in re.allMatches(latin1.decode(b))) {
      verts
        ..add(double.tryParse(m[1]!) ?? 0)
        ..add(double.tryParse(m[2]!) ?? 0)
        ..add(double.tryParse(m[3]!) ?? 0);
      if (verts.length ~/ 9 >= maxTriangles) break;
    }
    final tri = verts.length ~/ 9;
    return Mesh(Float32List.fromList(verts.sublist(0, tri * 9)), Uint32List.fromList(List.generate(tri * 3, (i) => i)));
  }
  if (b.length < 84) throw const FormatException('STL file is too short');
  final bd = ByteData.sublistView(b);
  var n = bd.getUint32(80, Endian.little);
  final fit = (b.length - 84) ~/ 50;
  if (n > fit) n = fit;
  if (n > maxTriangles) n = maxTriangles;
  final v = Float32List(n * 9);
  for (var t = 0; t < n; t++) {
    final o = 84 + t * 50 + 12; // skip the normal
    for (var k = 0; k < 9; k++) {
      v[t * 9 + k] = bd.getFloat32(o + k * 4, Endian.little);
    }
  }
  return Mesh(v, Uint32List.fromList(List.generate(n * 3, (i) => i)));
}

Mesh parseObj(String text, {int maxTriangles = 3000000}) {
  final verts = <double>[];
  final tris = <int>[];
  for (final raw in const LineSplitter().convert(text)) {
    final l = raw.trim();
    if (l.startsWith('v ')) {
      final p = l.substring(2).trim().split(RegExp(r'\s+'));
      if (p.length >= 3) {
        verts
          ..add(double.tryParse(p[0]) ?? 0)
          ..add(double.tryParse(p[1]) ?? 0)
          ..add(double.tryParse(p[2]) ?? 0);
      }
    } else if (l.startsWith('f ')) {
      final count = verts.length ~/ 3;
      final idx = <int>[];
      for (final tok in l.substring(2).trim().split(RegExp(r'\s+'))) {
        final i = int.tryParse(tok.split('/').first);
        if (i == null || i == 0) continue;
        idx.add(i > 0 ? i - 1 : count + i); // negative = relative to the end
      }
      for (var k = 1; k + 1 < idx.length; k++) {
        final a = idx[0], b = idx[k], c = idx[k + 1];
        if (a < 0 || b < 0 || c < 0 || a >= count || b >= count || c >= count) continue;
        tris.addAll([a, b, c]);
      }
      if (tris.length ~/ 3 >= maxTriangles) break;
    }
  }
  return Mesh(Float32List.fromList(verts), Uint32List.fromList(tris));
}
