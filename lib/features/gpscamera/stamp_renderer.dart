import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'gps_constants.dart';
import 'gps_models.dart';

/// Draws the information stamp. ONE renderer for the live preview and for the saved photo, so what you see is what you get.
/// Everything is laid out in "design units" (stamp width = 360) and then scaled to the real stamp width.
class StampPainter {
  StampPainter({required this.content, required this.settings, this.map, this.logo}) {
    _layout();
  }

  static const designWidth = 360.0;

  final StampContent content;
  final StampSettings settings;

  /// Map picture (square, any size) or null.
  final ui.Image? map;

  /// Small Fyleon logo or null (null = nothing is drawn, also not the empty space).
  final ui.Image? logo;

  double _height = 0;
  final List<_Placed> _texts = [];
  Rect? _mapRect;
  Rect? _logoRect;

  Size get designSize => Size(designWidth, _height);

  /// Nothing to draw (no map, no text).
  bool get isEmpty => _texts.isEmpty && _mapRect == null;

  double get _pad => switch (settings.density) {
        StampDensity.compact => 7,
        StampDensity.normal => 10,
        StampDensity.relaxed => 13,
      };

  double get _lineGap => switch (settings.density) {
        StampDensity.compact => 1.5,
        StampDensity.normal => 2.5,
        StampDensity.relaxed => 4.0,
      } *
      settings.lineSpacing;

  TextPainter _tp(String text, double size, FontWeight weight, Color color, double width, int maxLines, {double letterSpacing = 0}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.18,
          letterSpacing: letterSpacing,
          shadows: settings.shadow ? const [Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 0.8))] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '…',
    );
    tp.layout(maxWidth: math.max(20, width));
    return tp;
  }

  void _layout() {
    final s = settings;
    final c = content;
    final pad = _pad;
    const gap = 10.0;
    final hasMap = s.showMap && map != null;
    var mapSize = hasMap ? (92 * s.mapScale).clamp(60.0, 150.0).toDouble() : 0.0;
    if (hasMap) mapSize = math.min(mapSize, designWidth - 2 * pad - gap - 140);
    final textW = designWidth - 2 * pad - (hasMap ? mapSize + gap : 0);
    final mapLeft = hasMap && s.mapSide == MapSide.left;
    final textX = pad + (mapLeft ? mapSize + gap : 0);
    if (hasMap) {
      final mx = mapLeft ? pad : designWidth - pad - mapSize;
      _mapRect = Rect.fromLTWH(mx, pad, mapSize, mapSize);
    }

    final text = Color(s.textColor);
    final accent = Color(s.accentColor);
    var y = pad;

    // header: small logo + title
    if (c.hasHeader) {
      final showLogo = c.showLogo && logo != null;
      final logoSize = 15.0 * s.titleScale.clamp(0.8, 1.3);
      final x0 = showLogo ? logoSize + 5 : 0.0;
      TextPainter? tp;
      final title = c.headerTitle;
      if (title != null && title.isNotEmpty) {
        tp = _tp(title, 10.5 * s.titleScale, FontWeight.w700, accent, textW - x0, 1, letterSpacing: 0.3);
      }
      final rowH = math.max(showLogo ? logoSize : 0.0, tp?.height ?? 0.0);
      if (showLogo) _logoRect = Rect.fromLTWH(textX, y + (rowH - logoSize) / 2, logoSize, logoSize);
      if (tp != null) _texts.add(_Placed(tp, Offset(textX + x0, y + (rowH - tp.height) / 2)));
      y += rowH + _lineGap + 1;
    }

    // place (big) with flag
    final place = c.place;
    if (place != null && place.isNotEmpty) {
      final label = (c.flag != null && c.flag!.isNotEmpty) ? '${c.flag} $place' : place;
      final tp = _tp(label, 16.5 * s.titleScale, FontWeight.w800, text, textW, 2);
      _texts.add(_Placed(tp, Offset(textX, y)));
      y += tp.height + _lineGap + 0.5;
    }

    // detail lines
    for (final line in c.lines) {
      final tp = _tp(line.text, 11.2 * s.detailScale, FontWeight.w500, text, textW, line.maxLines);
      _texts.add(_Placed(tp, Offset(textX, y)));
      y += tp.height + _lineGap;
    }

    // honest status note
    final st = c.status;
    if (st != null && st.isNotEmpty) {
      final tp = _tp(st, 9.5 * s.detailScale, FontWeight.w700, c.statusWarning ? const Color(0xFFFFB74D) : accent, textW, 2);
      _texts.add(_Placed(tp, Offset(textX, y + 1)));
      y += tp.height + _lineGap + 1;
    }

    final textBottom = _texts.isEmpty ? pad : y - _lineGap;
    final contentH = math.max(textBottom - pad, hasMap ? mapSize : 0.0);
    _height = isEmpty ? 0 : contentH + 2 * pad;
  }

  /// Draws the stamp into [target] (its width decides the scale; the height follows from the design).
  void paint(Canvas canvas, Rect target) {
    if (isEmpty) return;
    final s = settings;
    canvas.save();
    canvas.translate(target.left, target.top);
    final k = target.width / designWidth;
    canvas.scale(k);

    final rect = Rect.fromLTWH(0, 0, designWidth, _height);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(s.radius));

    if (s.shadow) {
      // soft shadow OUTSIDE the box only (so it does not darken the inside of a see-through box)
      canvas.save();
      final outside = Path.combine(ui.PathOperation.difference, Path()..addRect(rect.inflate(40)), Path()..addRRect(rr));
      canvas.clipPath(outside);
      canvas.drawRRect(rr.shift(const Offset(0, 2)), Paint()..color = const Color(0x66000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.restore();
    }

    canvas.drawRRect(rr, Paint()..color = Color(s.bgColor).withValues(alpha: s.bgOpacity));
    if (s.borderWidth > 0) {
      canvas.drawRRect(
        rr.deflate(s.borderWidth / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.borderWidth
          ..color = Color(s.borderColor),
      );
    }

    final m = _mapRect;
    final mapImg = map;
    if (m != null && mapImg != null) _paintMap(canvas, m, mapImg);

    final lr = _logoRect;
    final logoImg = logo;
    if (lr != null && logoImg != null) {
      canvas.drawImageRect(
        logoImg,
        Rect.fromLTWH(0, 0, logoImg.width.toDouble(), logoImg.height.toDouble()),
        lr,
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    for (final t in _texts) {
      t.tp.paint(canvas, t.at);
    }
    canvas.restore();
  }

  void _paintMap(Canvas canvas, Rect m, ui.Image img) {
    final rr = RRect.fromRectAndRadius(m, Radius.circular(math.min(settings.radius, 10)));
    canvas.save();
    canvas.clipRRect(rr, doAntiAlias: true);
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      m,
      Paint()..filterQuality = FilterQuality.high,
    );
    // pin at the centre = the position of the photo
    final c = m.center;
    final red = Paint()..color = const Color(0xFFE53935);
    canvas.drawPath(Path()..moveTo(c.dx - 4.6, c.dy - 6.5)..lineTo(c.dx + 4.6, c.dy - 6.5)..lineTo(c.dx, c.dy)..close(), red);
    canvas.drawCircle(Offset(c.dx, c.dy - 10), 6.4, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(c.dx, c.dy - 10), 5.2, red);
    canvas.drawCircle(Offset(c.dx, c.dy - 10), 2.0, Paint()..color = Colors.white);
    // attribution (required by the map provider)
    final attr = TextPainter(
      text: const TextSpan(text: GpsConfig.tileAttribution, style: TextStyle(fontSize: 5.6, color: Color(0xFF222222), height: 1.0)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: m.width);
    final box = Rect.fromLTWH(m.right - attr.width - 5, m.bottom - attr.height - 3.5, attr.width + 4, attr.height + 2);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(2)), Paint()..color = const Color(0xCCFFFFFF));
    attr.paint(canvas, Offset(box.left + 2, box.top + 1));
    canvas.restore();
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0x99FFFFFF),
    );
  }
}

class _Placed {
  const _Placed(this.tp, this.at);
  final TextPainter tp;
  final Offset at;
}

/// Where the stamp sits inside a photo (or the preview) of size [photo]. Same function for preview and final photo.
/// The stamp is as wide as `widthFrac`, never taller than 90 % of the photo, with a small margin to the edges.
Rect stampRect({required Size photo, required Size designSize, required StampSettings s}) {
  if (designSize.height <= 0 || photo.width <= 0 || photo.height <= 0) return Rect.zero;
  var w = photo.width * s.widthFrac;
  var k = w / StampPainter.designWidth;
  var h = designSize.height * k;
  final maxH = photo.height * 0.9;
  if (h > maxH) {
    k = maxH / designSize.height;
    w = StampPainter.designWidth * k;
    h = maxH;
  }
  final m = photo.width * 0.02;
  final freeW = math.max(0.0, photo.width - w - 2 * m);
  final freeH = math.max(0.0, photo.height - h - 2 * m);
  return Rect.fromLTWH(m + s.posX.clamp(0.0, 1.0) * freeW, m + s.posY.clamp(0.0, 1.0) * freeH, w, h);
}

/// Live preview of the stamp on top of the camera picture (or the review picture).
class StampPreviewPainter extends CustomPainter {
  StampPreviewPainter(this.painter, this.settings);

  final StampPainter painter;
  final StampSettings settings;

  @override
  void paint(Canvas canvas, Size size) {
    if (painter.isEmpty) return;
    final r = stampRect(photo: size, designSize: painter.designSize, s: settings);
    painter.paint(canvas, r);
  }

  @override
  bool shouldRepaint(covariant StampPreviewPainter old) => true;
}

/// The small Fyleon logo for the stamp header (decoded once).
final fyleonMarkProvider = FutureProvider<ui.Image?>((ref) async {
  try {
    final data = await rootBundle.load('assets/icon/fyleon_mark.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: 128);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } catch (_) {
    return null;
  }
});
