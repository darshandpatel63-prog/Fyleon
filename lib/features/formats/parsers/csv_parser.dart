// CSV / TSV reader (RFC 4180: quotes, "" inside quotes, line breaks inside quotes, CRLF). Pure Dart, tested.

/// Picks the separator from the first lines: comma, semicolon, tab or pipe (the one that is most often found
/// outside quotes and gives the same count on the first lines).
String detectDelimiter(String text, {String? ext}) {
  if (ext == 'tsv' || ext == 'tab') return '\t';
  if (ext == 'psv') return '|';
  final lines = text.split('\n').where((l) => l.trim().isNotEmpty).take(5).toList();
  if (lines.isEmpty) return ',';
  var best = ',';
  var bestScore = -1;
  for (final d in const [',', ';', '\t', '|']) {
    final counts = lines.map((l) => _countOutsideQuotes(l, d)).toList();
    final first = counts.first;
    if (first == 0) continue;
    final same = counts.where((c) => c == first).length;
    final score = same * 1000 + first;
    if (score > bestScore) {
      bestScore = score;
      best = d;
    }
  }
  return best;
}

int _countOutsideQuotes(String line, String d) {
  var inQ = false;
  var n = 0;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') inQ = !inQ;
    if (!inQ && c == d) n++;
  }
  return n;
}

/// Rows of cells. [maxRows] keeps huge files usable (the viewer says when it stopped).
List<List<String>> parseDelimited(String text, {String delimiter = ',', int maxRows = 200000}) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  var i = 0;
  final s = text.startsWith('﻿') ? text.substring(1) : text;
  final n = s.length;
  while (i < n) {
    final c = s[i];
    if (inQ) {
      if (c == '"') {
        if (i + 1 < n && s[i + 1] == '"') {
          cell.write('"');
          i += 2;
          continue;
        }
        inQ = false;
        i++;
        continue;
      }
      cell.write(c);
      i++;
      continue;
    }
    if (c == '"' && cell.isEmpty) {
      inQ = true;
      i++;
      continue;
    }
    if (c == delimiter) {
      row.add(cell.toString());
      cell.clear();
      i++;
      continue;
    }
    if (c == '\r' || c == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
      if (rows.length >= maxRows) return rows;
      if (c == '\r' && i + 1 < n && s[i + 1] == '\n') i++;
      i++;
      continue;
    }
    cell.write(c);
    i++;
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

/// Compare for column sorting: numbers as numbers, the rest as text (case-insensitive).
int compareCells(String a, String b) {
  final x = double.tryParse(a.trim().replaceAll(',', ''));
  final y = double.tryParse(b.trim().replaceAll(',', ''));
  if (x != null && y != null) return x.compareTo(y);
  if (x != null) return -1;
  if (y != null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}
