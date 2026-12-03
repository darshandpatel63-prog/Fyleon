import 'package:path/path.dart' as p;

/// Session 31: lyrics from a ".lrc" file next to the song (pure Dart, unit tested). Nothing is downloaded: the owner puts
/// "Song name.lrc" next to "Song name.mp3". Lines with times [mm:ss.xx] are "synced" (the current line is highlighted);
/// a file without times is shown as plain text.

class LrcLine {
  const LrcLine(this.time, this.text);

  /// null = plain (unsynced) line
  final Duration? time;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines, {required this.synced});

  final List<LrcLine> lines;
  final bool synced;

  bool get isEmpty => lines.isEmpty;
}

/// Where the lyrics file of a song would be: same folder, same name, ".lrc".
String lrcPathFor(String songPath) => p.join(p.dirname(songPath), '${p.basenameWithoutExtension(songPath)}.lrc');

final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _metaTag = RegExp(r'^\[([A-Za-z#]+):([^\]]*)\]\s*$');

/// Parses LRC text. Several time tags on one line repeat the line at each time. [offset:+500] shifts all times (milliseconds,
/// positive = lyrics appear earlier, as in the LRC convention). Metadata tags (ti, ar, al, by ...) are not shown.
Lyrics parseLrc(String text) {
  var offsetMs = 0;
  final timed = <LrcLine>[];
  final plain = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.replaceAll('\uFEFF', '').trimRight();
    if (line.trim().isEmpty) continue;
    final meta = _metaTag.firstMatch(line.trim());
    if (meta != null && !RegExp(r'^\d').hasMatch(meta.group(1)!)) {
      if (meta.group(1)!.toLowerCase() == 'offset') offsetMs = int.tryParse(meta.group(2)!.trim().replaceFirst('+', '')) ?? 0;
      continue;
    }
    final tags = _timeTag.allMatches(line).toList();
    if (tags.isEmpty) {
      plain.add(line.trim());
      continue;
    }
    final body = line.substring(tags.last.end).trim();
    for (final m in tags) {
      final mm = int.parse(m.group(1)!);
      final ss = int.parse(m.group(2)!);
      final frac = m.group(3);
      var ms = 0;
      if (frac != null) {
        // ".5" = 500 ms, ".50" = 500 ms, ".500" = 500 ms
        ms = int.parse(frac.padRight(3, '0').substring(0, 3));
      }
      final total = (mm * 60 + ss) * 1000 + ms - offsetMs;
      timed.add(LrcLine(Duration(milliseconds: total < 0 ? 0 : total), body));
    }
  }
  if (timed.isNotEmpty) {
    // the offset may appear after some lines; times are already shifted by the value found so far, which is the usual place (top)
    timed.sort((a, b) => a.time!.compareTo(b.time!));
    return Lyrics(timed, synced: true);
  }
  return Lyrics([for (final l in plain) LrcLine(null, l)], synced: false);
}

/// Index of the line to highlight at [position] (the last line whose time has come), or -1 before the first line.
int currentLyricIndex(List<LrcLine> lines, Duration position) {
  var lo = 0, hi = lines.length - 1, ans = -1;
  while (lo <= hi) {
    final mid = (lo + hi) ~/ 2;
    final t = lines[mid].time;
    if (t != null && t <= position) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}
