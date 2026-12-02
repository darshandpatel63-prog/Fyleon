// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// Animated start screen: pulse rings, seven device chips fly in and orbit the logo, then the name,
// the tagline and "Powered by D.D. Tech Labs" fade in. Shorter when "reduce motion" is on.
import 'dart:math' as math;
import 'dart:ui' show Canvas, Offset, Paint, PaintingStyle, RRect, Radius, Rect, Size;

import 'package:flutter/animation.dart';
import 'package:flutter/widgets.dart';

import 'tokens.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _controller.duration = const Duration(milliseconds: 700);
    }
    _controller.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Tokens.navy,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final logoIn = unit((t - 0.10) / 0.35);
          final logoScale = 0.80 + 0.20 * Curves.easeOutBack.transform(unit((t - 0.10) / 0.45));
          final textIn = Curves.easeIn.transform(unit((t - 0.55) / 0.30));
          return Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _OrbitPainter(t))),
              Align(
                alignment: const Alignment(0, -0.08),
                child: Opacity(
                  opacity: Curves.easeOut.transform(logoIn),
                  child: Transform.scale(
                    scale: logoScale,
                    child: Image.asset('assets/brand/logo-mark.png', width: 140, height: 140),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 48,
                child: Opacity(
                  opacity: textIn,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('RemoteLinkDesk', style: Tokens.title.copyWith(fontSize: 28)),
                      const SizedBox(height: 6),
                      const Text('Connect \u00b7 Control \u00b7 Anywhere', style: Tokens.small),
                      const SizedBox(height: 22),
                      Text('Powered by D.D. Tech Labs',
                          style: Tokens.small.copyWith(color: Tokens.cyan, letterSpacing: 0.6)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.t);

  final double t;

  // width, height of the seven chips: phone, laptop, tablet, TV, watch, laptop, game pad
  static const List<double> _w = [22, 46, 36, 52, 24, 46, 40];
  static const List<double> _h = [38, 30, 30, 32, 24, 30, 26];
  static const List<Color> _colors = [
    Tokens.green,
    Tokens.blue,
    Tokens.amber,
    Color(0xFFC060FF),
    Tokens.cyan,
    Color(0xFF7C8CFF),
    Color(0xFFFF6FA5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.46;
    final base = math.min(size.width, size.height);
    final radius = base * 0.34;

    for (var i = 0; i < 3; i++) {
      final p = unit(t * 1.3 - i * 0.22);
      if (p <= 0 || p >= 1) continue;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Tokens.cyan.withAlpha((90 * (1 - p)).round());
      canvas.drawCircle(Offset(cx, cy), radius * (0.35 + 0.9 * p), ring);
    }

    final appear = unit((t - 0.15) / 0.45);
    const count = 7;
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + i * 2 * math.pi / count + t * math.pi * 0.9;
      final r = radius * (0.4 + 0.6 * appear);
      final pos = Offset(cx + r * math.cos(angle), cy + r * math.sin(angle));
      final link = Paint()
        ..strokeWidth = 1.5
        ..color = Tokens.soft.withAlpha((70 * appear).round());
      canvas.drawLine(Offset(cx, cy), pos, link);
      final chip = RRect.fromRectAndRadius(
        Rect.fromCenter(center: pos, width: _w[i], height: _h[i]),
        const Radius.circular(8),
      );
      canvas.drawRRect(chip, Paint()..color = _colors[i].withAlpha((235 * appear).round()));
      final screen = RRect.fromRectAndRadius(
        Rect.fromCenter(center: pos, width: _w[i] * 0.62, height: _h[i] * 0.55),
        const Radius.circular(4),
      );
      canvas.drawRRect(screen, Paint()..color = Tokens.white.withAlpha((120 * appear).round()));
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) => oldDelegate.t != t;
}
