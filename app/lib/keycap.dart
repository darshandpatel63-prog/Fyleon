// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// The raised 3D "keycap" button (docs/v3/03): a face on a darker wall that sinks when pressed.
import 'package:flutter/widgets.dart';

import 'tokens.dart';

class KeycapButton extends StatefulWidget {
  const KeycapButton({
    super.key,
    required this.label,
    this.onTap,
    this.color = Tokens.blue,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Color color;
  final bool compact;

  @override
  State<KeycapButton> createState() => _KeycapButtonState();
}

class _KeycapButtonState extends State<KeycapButton> {
  bool _down = false;

  Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t) ?? a;

  @override
  Widget build(BuildContext context) {
    final face = widget.color;
    final light = _mix(face, const Color(0xFFFFFFFF), 0.28);
    final wall = _mix(face, const Color(0xFF000000), 0.45);
    final lift = _down ? 2.0 : 7.0;
    final pad = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 9)
        : const EdgeInsets.symmetric(horizontal: 20, vertical: 15);
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap?.call();
      },
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 70),
        padding: EdgeInsets.only(bottom: lift),
        decoration: BoxDecoration(
          color: wall,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 6)),
          ],
        ),
        child: Container(
          padding: pad,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [light, face],
            ),
          ),
          child: Text(
            widget.label,
            textAlign: TextAlign.center,
            style: Tokens.body.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
