import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../files/domain/file_item.dart';
import '../format_scaffold.dart';
import '../parsers/mesh_parser.dart';

Future<Mesh> _load(String path) async {
  final bytes = await File(path).readAsBytes();
  final mesh = path.toLowerCase().endsWith('.obj') ? parseObj(utf8.decode(bytes, allowMalformed: true)) : parseStl(bytes);
  return mesh.normalized();
}

/// STL / OBJ: drag to turn, pinch to zoom, solid (shaded) or wireframe. Drawn on the GPU with drawVertices.
/// Very big models are thinned for drawing (the triangle count shown is the real one).
class Model3dScreen extends StatefulWidget {
  const Model3dScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<Model3dScreen> createState() => _Model3dScreenState();
}

class _Model3dScreenState extends State<Model3dScreen> {
  double _yaw = 0.6;
  double _pitch = -0.4;
  double _zoom = 1;
  double _startZoom = 1;
  bool _wire = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: widget.item,
      banner: false,
      actions: [
        IconButton(
          tooltip: _wire ? 'Solid' : 'Wireframe',
          icon: Icon(_wire ? Icons.view_in_ar_rounded : Icons.grid_on_rounded),
          onPressed: () => setState(() => _wire = !_wire),
        ),
        IconButton(
          tooltip: 'Reset view',
          icon: const Icon(Icons.restart_alt_rounded),
          onPressed: () => setState(() {
            _yaw = 0.6;
            _pitch = -0.4;
            _zoom = 1;
          }),
        ),
      ],
      body: FormatLoader<Mesh>(
        load: () => compute(_load, widget.item.path),
        errorText: 'This 3D file could not be read.',
        builder: (context, mesh) {
          if (mesh.triangleCount == 0) return const FormatMessage(icon: Icons.view_in_ar_outlined, text: 'No triangles in this model (only points or lines?).');
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onScaleStart: (_) => _startZoom = _zoom,
                  onScaleUpdate: (d) => setState(() {
                    if (d.pointerCount > 1) {
                      _zoom = (_startZoom * d.scale).clamp(0.2, 12.0);
                    } else {
                      _yaw += d.focalPointDelta.dx * 0.01;
                      _pitch = (_pitch + d.focalPointDelta.dy * 0.01).clamp(-1.5, 1.5);
                    }
                  }),
                  child: ColoredBox(
                    color: scheme.surfaceContainerLowest,
                    child: CustomPaint(painter: _MeshPainter(mesh, _yaw, _pitch, _zoom, _wire, scheme.primary)),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                bottom: 12,
                child: Text('${mesh.triangleCount} triangles - ${mesh.vertexCount} points', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.mesh, this.yaw, this.pitch, this.zoom, this.wire, this.color);

  final Mesh mesh;
  final double yaw, pitch, zoom;
  final bool wire;
  final Color color;

  static const _maxDraw = 60000; // triangles drawn at most (smooth on phones)

  @override
  void paint(Canvas canvas, Size size) {
    final v = mesh.vertices;
    final t = mesh.triangles;
    final cy = math.cos(yaw), sy = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
    final n = mesh.vertexCount;
    final px = Float32List(n), py = Float32List(n), pz = Float32List(n);
    final s = math.min(size.width, size.height) * 0.38 * zoom;
    for (var i = 0; i < n; i++) {
      final x = v[i * 3], y = v[i * 3 + 1], z = v[i * 3 + 2];
      // turn around Y (yaw) then X (pitch); models usually have Z up -> treat Z as up
      final x1 = x * cy - y * sy;
      final y1 = x * sy + y * cy;
      final z1 = z;
      final y2 = y1 * cp - z1 * sp;
      final z2 = y1 * sp + z1 * cp;
      px[i] = size.width / 2 + x1 * s;
      py[i] = size.height / 2 - z2 * s;
      pz[i] = y2;
    }
    final triCount = mesh.triangleCount;
    final step = triCount > _maxDraw ? (triCount / _maxDraw).ceil() : 1;
    // painter's algorithm: far triangles first
    final order = <int>[for (var k = 0; k < triCount; k += step) k];
    order.sort((a, b) {
      final da = pz[t[a * 3]] + pz[t[a * 3 + 1]] + pz[t[a * 3 + 2]];
      final db = pz[t[b * 3]] + pz[t[b * 3 + 1]] + pz[t[b * 3 + 2]];
      return db.compareTo(da);
    });
    final pos = Float32List(order.length * 6);
    final cols = Int32List(order.length * 3);
    final light = [0.3, -0.8, 0.5];
    final ll = math.sqrt(light[0] * light[0] + light[1] * light[1] + light[2] * light[2]);
    var o = 0;
    for (final k in order) {
      final a = t[k * 3], b = t[k * 3 + 1], c = t[k * 3 + 2];
      pos[o * 6] = px[a];
      pos[o * 6 + 1] = py[a];
      pos[o * 6 + 2] = px[b];
      pos[o * 6 + 3] = py[b];
      pos[o * 6 + 4] = px[c];
      pos[o * 6 + 5] = py[c];
      // shade by the screen-space normal
      final ux = px[b] - px[a], uy = py[b] - py[a], uz = pz[b] - pz[a];
      final vx = px[c] - px[a], vy = py[c] - py[a], vz = pz[c] - pz[a];
      final nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
      final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
      final dot = nl == 0 ? 0.5 : ((nx * light[0] + ny * light[1] + nz * light[2]) / (nl * ll)).abs();
      final shade = (0.35 + 0.65 * dot).clamp(0.0, 1.0);
      final col = Color.fromARGB(255, (color.r * 255 * shade).round(), (color.g * 255 * shade).round(), (color.b * 255 * shade).round()).toARGB32();
      cols[o * 3] = col;
      cols[o * 3 + 1] = col;
      cols[o * 3 + 2] = col;
      o++;
    }
    if (wire) {
      final p = Paint()
        ..color = color
        ..strokeWidth = 0.6
        ..style = PaintingStyle.stroke;
      final lines = Float32List(order.length * 12);
      for (var i = 0; i < order.length; i++) {
        final b = i * 6;
        final l = i * 12;
        lines.setAll(l, [pos[b], pos[b + 1], pos[b + 2], pos[b + 3], pos[b + 2], pos[b + 3], pos[b + 4], pos[b + 5], pos[b + 4], pos[b + 5], pos[b], pos[b + 1]]);
      }
      canvas.drawRawPoints(ui.PointMode.lines, lines, p);
    } else {
      canvas.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, pos, colors: cols), ui.BlendMode.dst, Paint());
    }
  }

  @override
  bool shouldRepaint(covariant _MeshPainter old) => old.yaw != yaw || old.pitch != pitch || old.zoom != zoom || old.wire != wire || old.mesh != mesh;
}
