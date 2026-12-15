/// Pure helpers of the Fyleon terminal (no Flutter, no files). Tested in test/session55_test.dart.

/// Splits a command line into words. Understands 'single' and "double" quotes and a backslash before a space or quote.
/// Pipes, redirects and variables are NOT interpreted (the built-in terminal says so when it sees them).
List<String> splitCommandLine(String line) {
  final out = <String>[];
  final cur = StringBuffer();
  String? quote;
  var any = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else if (ch == '\\' && quote == '"' && i + 1 < line.length && (line[i + 1] == '"' || line[i + 1] == '\\')) {
        cur.write(line[++i]);
      } else {
        cur.write(ch);
      }
    } else if (ch == '"' || ch == "'") {
      quote = ch;
      any = true;
    } else if (ch == '\\' && i + 1 < line.length && (line[i + 1] == ' ' || line[i + 1] == '"' || line[i + 1] == "'" || line[i + 1] == '\\')) {
      cur.write(line[++i]);
      any = true;
    } else if (ch == ' ' || ch == '\t') {
      if (cur.isNotEmpty || any) {
        out.add(cur.toString());
        cur.clear();
        any = false;
      }
    } else {
      cur.write(ch);
    }
  }
  if (quote != null) throw const FormatException('A quote was not closed.');
  if (cur.isNotEmpty || any) out.add(cur.toString());
  return out;
}

/// true when the line uses shell features the built-in terminal does not understand (pipes, redirects, &&, $VAR, backticks).
bool usesShellSyntax(String line) {
  var quote = false;
  var single = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == "'" && !quote) single = !single;
    if (c == '"' && !single) quote = !quote;
    if (quote || single) continue;
    if (c == '|' || c == '>' || c == '<' || c == '`' || c == ';') return true;
    if (c == '&' && i + 1 < line.length && line[i + 1] == '&') return true;
    if (c == '\$') return true;
  }
  return false;
}

/// Simple wildcard match for find: * and ? (case-insensitive).
bool globMatch(String pattern, String name) {
  final re = RegExp('^${pattern.split('').map((c) => c == '*' ? '.*' : (c == '?' ? '.' : RegExp.escape(c))).join()}\$', caseSensitive: false);
  return re.hasMatch(name);
}

final _dangerous = <RegExp>[
  RegExp(r'\brm\s+(-[a-zA-Z]*[rf][a-zA-Z]*\s+)+'),
  RegExp(r'\b(del|erase)\s+.*\/[sq]\b', caseSensitive: false),
  RegExp(r'\brmdir\s+.*\/s\b', caseSensitive: false),
  RegExp(r'\bformat\s+[a-z]:', caseSensitive: false),
  RegExp(r'\bmkfs(\.\w+)?\b'),
  RegExp(r'\bdd\s+.*\bof=', caseSensitive: false),
  RegExp(r'\b(shutdown|reboot|halt|poweroff)\b'),
  RegExp(r':\(\)\s*\{'),
  RegExp(r'>\s*/dev/(sd|nvme|mmcblk)'),
  RegExp(r'\bchmod\s+-R\s+[0-7]{3,4}\s+/'),
  RegExp(r'(curl|wget)\b[^|]*\|\s*(sudo\s+)?(sh|bash|zsh)\b'),
  RegExp(r'\bgit\s+push\b.*(--force|-f\b)'),
  RegExp(r'\bgit\s+reset\s+--hard\b'),
  RegExp(r'\bgit\s+clean\s+-[a-z]*f'),
  RegExp(r'\bsudo\b'),
];

/// Real (system) commands that can destroy data or the computer. They need a confirmation text, never run silently.
bool isDangerousShellCommand(String line) => _dangerous.any((r) => r.hasMatch(line));
