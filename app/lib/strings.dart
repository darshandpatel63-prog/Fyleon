// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// Reads the language files (shared/l10n, copied to assets/l10n at build time).
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class Strings {
  const Strings(this._values);

  final Map<String, String> _values;

  static Future<Strings> load(String lang) async {
    final raw = await rootBundle.loadString('assets/l10n/app_$lang.arb');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final out = <String, String>{};
    decoded.forEach((key, value) {
      if (!key.startsWith('@') && value is String) {
        out[key] = value;
      }
    });
    return Strings(out);
  }

  String t(String key, [Map<String, String> args = const {}]) {
    var text = _values[key] ?? key;
    args.forEach((name, value) {
      text = text.replaceAll('{$name}', value);
    });
    return text;
  }
}
