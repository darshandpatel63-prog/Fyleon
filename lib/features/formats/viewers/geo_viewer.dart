import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../files/domain/file_item.dart';
import '../format_scaffold.dart';
import '../parsers/geo_parser.dart';

Future<GeoData> _load((String, String) a) async => parseGeo(utf8.decode(await File(a.$1).readAsBytes(), allowMalformed: true), a.$2);

const _trackColors = [Color(0xFF4F46E5), Color(0xFFE5484D), Color(0xFF1F9D55), Color(0xFFF59E0B), Color(0xFF0891B2), Color(0xFFDB2777)];

/// GPX / KML / TCX / GeoJSON: the track drawn to scale (pinch zoom, drag), start / end marks, distance, time,
/// climb, and a list of tracks and places. No map tiles yet (offline, no data sent anywhere).
class GeoScreen extends StatelessWidget {
  const GeoScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: item,
      body: FormatLoader<GeoData>(
        load: () => compute(_load, (item.path, item.ext)),
        builder: (context, g) {
          if (g.isEmpty) return const FormatMessage(icon: Icons.map_outlined, text: 'No tracks or places in this file.');
          String dur(Duration d) => '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
          final tracks = g.tracks.where((t) => t.points.length > 1).toList();
          return Column(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.42,
                child: Container(
                  margin: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
                  clipBehavior: Clip.antiAlias,
                  child: InteractiveViewer(
                    maxScale: 40,
                    child: CustomPaint(painter: _GeoPainter(g, scheme), size: Size.infinite),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (g.name != null) ListTile(title: Text(g.name!, style: const TextStyle(fontWeight: FontWeight.w800))),
                    ListTile(
                      leading: const Icon(Icons.straighten_rounded),
                      title: Text('Total ${formatDistance(g.totalMeters)}'),
                      subtitle: Text('${tracks.length} track(s), ${g.places.length} place(s)'),
                    ),
                    for (var i = 0; i < tracks.length; i++)
                      ListTile(
                        leading: Icon(Icons.timeline_rounded, color: _trackColors[i % _trackColors.length]),
                        title: Text(tracks[i].name),
                        subtitle: Text([
                          formatDistance(tracks[i].lengthMeters),
                          '${tracks[i].points.length} points',
                          if (tracks[i].duration != null) dur(tracks[i].duration!),
                          if (tracks[i].elevation.$1 > 0) 'climb ${tracks[i].elevation.$1.toStringAsFixed(0)} m',
                        ].join('  -  ')),
                      ),
                    for (final pl in g.places)
                      ListTile(
                        leading: const Icon(Icons.place_rounded, color: Color(0xFFE5484D)),
                        title: Text(pl.name),
                        subtitle: Text('${pl.point.lat.toStringAsFixed(5)}, ${pl.point.lon.toStringAsFixed(5)}${pl.description == null ? '' : '\n${pl.description}'}'),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GeoPainter extends CustomPainter {
  _GeoPainter(this.g, this.scheme);

  final GeoData g;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = g.allPoints.toList();
    if (pts.isEmpty) return;
    var minLat = pts.first.lat, maxLat = minLat, minLon = pts.first.lon, maxLon = minLon;
    for (final p in pts) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    // equirectangular projection, longitude shrunk by cos(latitude) so shapes keep their form
    final k = math.cos((minLat + maxLat) / 2 * math.pi / 180);
    final w = math.max((maxLon - minLon) * k, 1e-9);
    final h = math.max(maxLat - minLat, 1e-9);
    const pad = 24.0;
    final scale = math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
    final ox = (size.width - w * scale) / 2;
    final oy = (size.height - h * scale) / 2;
    Offset at(GeoPoint p) => Offset(ox + (p.lon - minLon) * k * scale, oy + (maxLat - p.lat) * scale);

    var i = 0;
    for (final t in g.tracks) {
      if (t.points.length < 2) continue;
      final path = Path()..moveTo(at(t.points.first).dx, at(t.points.first).dy);
      for (final p in t.points.skip(1)) {
        final o = at(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = _trackColors[i % _trackColors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(at(t.points.first), 6, Paint()..color = const Color(0xFF1F9D55));
      canvas.drawCircle(at(t.points.last), 6, Paint()..color = const Color(0xFFE5484D));
      i++;
    }
    for (final pl in g.places) {
      final o = at(pl.point);
      canvas.drawCircle(o, 5, Paint()..color = const Color(0xFFE5484D));
      final tp = TextPainter(text: TextSpan(text: pl.name, style: TextStyle(color: scheme.onSurface, fontSize: 10)), textDirection: TextDirection.ltr)..layout(maxWidth: 120);
      tp.paint(canvas, o + const Offset(7, -6));
    }
  }

  @override
  bool shouldRepaint(covariant _GeoPainter old) => old.g != g;
}
