import 'dart:convert';
import 'dart:math' as math;

import 'package:xml/xml.dart';

// GPS tracks and places: GPX, KML, TCX, GeoJSON. Pure Dart, tested.

class GeoPoint {
  const GeoPoint(this.lat, this.lon, {this.ele, this.time});

  final double lat;
  final double lon;
  final double? ele;
  final DateTime? time;
}

class GeoPlace {
  const GeoPlace(this.name, this.point, {this.description});

  final String name;
  final GeoPoint point;
  final String? description;
}

class GeoTrack {
  GeoTrack(this.name, this.points);

  final String name;
  final List<GeoPoint> points;

  double get lengthMeters {
    var d = 0.0;
    for (var i = 1; i < points.length; i++) {
      d += haversine(points[i - 1], points[i]);
    }
    return d;
  }

  Duration? get duration {
    final a = points.isEmpty ? null : points.first.time;
    final b = points.isEmpty ? null : points.last.time;
    return a == null || b == null ? null : b.difference(a);
  }

  /// (climb, descent) in metres.
  (double, double) get elevation {
    var up = 0.0;
    var down = 0.0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1].ele;
      final b = points[i].ele;
      if (a == null || b == null) continue;
      if (b > a) {
        up += b - a;
      } else {
        down += a - b;
      }
    }
    return (up, down);
  }
}

class GeoData {
  final List<GeoTrack> tracks = [];
  final List<GeoPlace> places = [];
  String? name;

  bool get isEmpty => tracks.every((t) => t.points.isEmpty) && places.isEmpty;

  Iterable<GeoPoint> get allPoints sync* {
    for (final t in tracks) {
      yield* t.points;
    }
    for (final p in places) {
      yield p.point;
    }
  }

  double get totalMeters => tracks.fold(0.0, (a, t) => a + t.lengthMeters);
}

/// Great-circle distance in metres.
double haversine(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(h.toDouble())));
}

String _local(XmlElement e) => e.name.local.toLowerCase();

Iterable<XmlElement> _all(XmlNode n, String local) => n.descendants.whereType<XmlElement>().where((e) => _local(e) == local);

String? _childText(XmlElement e, String local) {
  for (final c in e.childElements) {
    if (_local(c) == local) return c.innerText.trim();
  }
  return null;
}

GeoPoint? _gpxPoint(XmlElement e) {
  final lat = double.tryParse(e.getAttribute('lat') ?? '');
  final lon = double.tryParse(e.getAttribute('lon') ?? '');
  if (lat == null || lon == null) return null;
  return GeoPoint(lat, lon, ele: double.tryParse(_childText(e, 'ele') ?? ''), time: DateTime.tryParse(_childText(e, 'time') ?? ''));
}

GeoData parseGpx(String text) {
  final doc = XmlDocument.parse(text);
  final g = GeoData();
  final meta = _all(doc, 'metadata').firstOrNull;
  g.name = meta == null ? null : _childText(meta, 'name');
  for (final trk in _all(doc, 'trk')) {
    final pts = <GeoPoint>[];
    for (final p in _all(trk, 'trkpt')) {
      final gp = _gpxPoint(p);
      if (gp != null) pts.add(gp);
    }
    g.tracks.add(GeoTrack(_childText(trk, 'name') ?? 'Track ${g.tracks.length + 1}', pts));
  }
  for (final rte in _all(doc, 'rte')) {
    final pts = _all(rte, 'rtept').map(_gpxPoint).whereType<GeoPoint>().toList();
    g.tracks.add(GeoTrack(_childText(rte, 'name') ?? 'Route ${g.tracks.length + 1}', pts));
  }
  for (final w in _all(doc, 'wpt')) {
    final gp = _gpxPoint(w);
    if (gp != null) g.places.add(GeoPlace(_childText(w, 'name') ?? 'Point', gp, description: _childText(w, 'desc')));
  }
  return g;
}

List<GeoPoint> _kmlCoords(String s) {
  final out = <GeoPoint>[];
  for (final t in s.trim().split(RegExp(r'\s+'))) {
    final p = t.split(',');
    if (p.length < 2) continue;
    final lon = double.tryParse(p[0]);
    final lat = double.tryParse(p[1]);
    if (lat == null || lon == null) continue;
    out.add(GeoPoint(lat, lon, ele: p.length > 2 ? double.tryParse(p[2]) : null));
  }
  return out;
}

GeoData parseKml(String text) {
  final doc = XmlDocument.parse(text);
  final g = GeoData();
  final d = _all(doc, 'document').firstOrNull;
  g.name = d == null ? null : _childText(d, 'name');
  for (final pm in _all(doc, 'placemark')) {
    final name = _childText(pm, 'name') ?? 'Place';
    final desc = _childText(pm, 'description');
    for (final ls in [..._all(pm, 'linestring'), ..._all(pm, 'linearring')]) {
      final c = _childText(ls, 'coordinates');
      if (c != null) g.tracks.add(GeoTrack(name, _kmlCoords(c)));
    }
    for (final pt in _all(pm, 'point')) {
      final c = _childText(pt, 'coordinates');
      final pts = c == null ? const <GeoPoint>[] : _kmlCoords(c);
      if (pts.isNotEmpty) g.places.add(GeoPlace(name, pts.first, description: desc));
    }
    // Google "gx:Track": <gx:coord>lon lat ele</gx:coord>
    final coords = _all(pm, 'coord').map((e) => e.innerText.trim().split(RegExp(r'\s+'))).where((p) => p.length >= 2).toList();
    if (coords.isNotEmpty) {
      g.tracks.add(GeoTrack(name, [
        for (final p in coords)
          if (double.tryParse(p[0]) != null && double.tryParse(p[1]) != null) GeoPoint(double.parse(p[1]), double.parse(p[0]), ele: p.length > 2 ? double.tryParse(p[2]) : null),
      ]));
    }
  }
  return g;
}

GeoData parseTcx(String text) {
  final doc = XmlDocument.parse(text);
  final g = GeoData();
  for (final trk in _all(doc, 'track')) {
    final pts = <GeoPoint>[];
    for (final tp in _all(trk, 'trackpoint')) {
      final pos = _all(tp, 'position').firstOrNull;
      if (pos == null) continue;
      final lat = double.tryParse(_childText(pos, 'latitudedegrees') ?? '');
      final lon = double.tryParse(_childText(pos, 'longitudedegrees') ?? '');
      if (lat == null || lon == null) continue;
      pts.add(GeoPoint(lat, lon, ele: double.tryParse(_childText(tp, 'altitudemeters') ?? ''), time: DateTime.tryParse(_childText(tp, 'time') ?? '')));
    }
    g.tracks.add(GeoTrack('Activity ${g.tracks.length + 1}', pts));
  }
  return g;
}

GeoData parseGeoJson(String text) {
  final g = GeoData();
  final root = jsonDecode(text);
  GeoPoint? pt(Object? c) {
    if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
      return GeoPoint((c[1] as num).toDouble(), (c[0] as num).toDouble(), ele: c.length > 2 && c[2] is num ? (c[2] as num).toDouble() : null);
    }
    return null;
  }

  List<GeoPoint> line(Object? c) => c is List ? c.map(pt).whereType<GeoPoint>().toList() : const [];

  void geom(Map? geo, String name) {
    if (geo == null) return;
    final c = geo['coordinates'];
    switch (geo['type']) {
      case 'Point':
        final p = pt(c);
        if (p != null) g.places.add(GeoPlace(name, p));
      case 'MultiPoint':
        for (final p in line(c)) {
          g.places.add(GeoPlace(name, p));
        }
      case 'LineString':
        g.tracks.add(GeoTrack(name, line(c)));
      case 'MultiLineString' || 'Polygon':
        if (c is List) {
          for (final l in c) {
            g.tracks.add(GeoTrack(name, line(l)));
          }
        }
      case 'MultiPolygon':
        if (c is List) {
          for (final poly in c) {
            if (poly is List) {
              for (final l in poly) {
                g.tracks.add(GeoTrack(name, line(l)));
              }
            }
          }
        }
      case 'GeometryCollection':
        final gs = geo['geometries'];
        if (gs is List) {
          for (final x in gs) {
            if (x is Map) geom(x, name);
          }
        }
    }
  }

  String nameOf(Map f, int i) {
    final props = f['properties'];
    if (props is Map) {
      for (final k in const ['name', 'title', 'Name', 'NAME', 'label']) {
        if (props[k] != null) return '${props[k]}';
      }
    }
    return 'Feature ${i + 1}';
  }

  if (root is Map && root['type'] == 'FeatureCollection' && root['features'] is List) {
    final fs = root['features'] as List;
    for (var i = 0; i < fs.length; i++) {
      final f = fs[i];
      if (f is Map) geom(f['geometry'] as Map?, nameOf(f, i));
    }
  } else if (root is Map && root['type'] == 'Feature') {
    geom(root['geometry'] as Map?, nameOf(root, 0));
  } else if (root is Map) {
    geom(root, 'Shape');
  }
  return g;
}

GeoData parseGeo(String text, String ext) => switch (ext.toLowerCase()) {
      'gpx' => parseGpx(text),
      'kml' => parseKml(text),
      'tcx' => parseTcx(text),
      _ => parseGeoJson(text),
    };

String formatDistance(double m) => m >= 1000 ? '${(m / 1000).toStringAsFixed(2)} km' : '${m.toStringAsFixed(0)} m';
