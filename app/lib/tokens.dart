// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// Design tokens (docs/v3/03). The UI uses only the base widgets library, so it does not
// depend on the Material/Cupertino packages that Flutter is splitting out.
import 'package:flutter/widgets.dart';

class Tokens {
  static const Color navy = Color(0xFF0A1330);
  static const Color navy2 = Color(0xFF14347F);
  static const Color cyan = Color(0xFF29D3FF);
  static const Color blue = Color(0xFF2F7BFF);
  static const Color white = Color(0xFFFFFFFF);
  static const Color soft = Color(0xFFB8C7F0);
  static const Color red = Color(0xFFE5484D);
  static const Color amber = Color(0xFFFFB84D);
  static const Color green = Color(0xFF2FD18B);

  static const TextStyle body = TextStyle(
    color: white,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    decoration: TextDecoration.none,
  );
  static const TextStyle small = TextStyle(
    color: soft,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    decoration: TextDecoration.none,
  );
  static const TextStyle title = TextStyle(
    color: white,
    fontSize: 26,
    fontWeight: FontWeight.w800,
    decoration: TextDecoration.none,
  );
}

/// Keeps a number between 0 and 1.
double unit(double x) {
  if (x < 0) return 0;
  if (x > 1) return 1;
  return x;
}
