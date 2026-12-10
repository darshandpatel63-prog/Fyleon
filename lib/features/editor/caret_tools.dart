/// Pure caret helpers (no Flutter), tested.

const _openers = '([{';
const _closers = ')]}';

/// Index of the bracket that matches the one next to [offset] (the character after the caret, else the one before), or -1.
/// Simple version: brackets inside strings or comments are counted too.
int findMatchingBracket(String t, int offset) {
  if (t.isEmpty) return -1;
  int at = -1;
  if (offset >= 0 && offset < t.length && (_openers.contains(t[offset]) || _closers.contains(t[offset]))) {
    at = offset;
  } else if (offset - 1 >= 0 && offset - 1 < t.length && (_openers.contains(t[offset - 1]) || _closers.contains(t[offset - 1]))) {
    at = offset - 1;
  }
  if (at < 0) return -1;
  final ch = t[at];
  final oi = _openers.indexOf(ch);
  if (oi >= 0) {
    final close = _closers[oi];
    var depth = 0;
    for (var i = at; i < t.length; i++) {
      if (t[i] == ch) depth++;
      if (t[i] == close) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }
  final ci = _closers.indexOf(ch);
  final open = _openers[ci];
  var depth = 0;
  for (var i = at; i >= 0; i--) {
    if (t[i] == ch) depth++;
    if (t[i] == open) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

/// Moves the caret left (-1) or right (+1) by [delta] characters, clamped to the text.
int moveHorizontal(String t, int offset, int delta) => (offset + delta).clamp(0, t.length);

/// Moves the caret up or down by [lines], keeping the column where possible (clamped to the line length).
int moveVertical(String t, int offset, int lines) {
  final off = offset.clamp(0, t.length);
  final lineStart = off == 0 ? 0 : t.lastIndexOf('\n', off - 1) + 1; // lastIndexOf returns -1 when none -> 0
  final col = off - lineStart;
  var start = lineStart;
  var remaining = lines;
  while (remaining > 0) {
    final nl = t.indexOf('\n', start);
    if (nl < 0) break;
    start = nl + 1;
    remaining--;
  }
  while (remaining < 0) {
    if (start == 0) break;
    final prev = start >= 2 ? t.lastIndexOf('\n', start - 2) : -1;
    start = prev + 1;
    remaining++;
  }
  var end = t.indexOf('\n', start);
  if (end < 0) end = t.length;
  final len = end - start;
  return start + (col > len ? len : col);
}
