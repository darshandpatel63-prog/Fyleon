import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../codestudio/core/project_tree.dart';

/// Pure helpers of Preview Studio (no Flutter). All tested in test/session41_test.dart.

/// Name of the JavaScript channel the page talks to (see [consoleBridgeScript]).
const consoleChannelName = 'FyleonConsole';

/// Path the page polls to know if files changed (live reload). The local server answers it.
const versionPath = '/__fyleon_version';

/// Script put at the top of every HTML page of the preview. It forwards console output, JS errors, failed
/// resource loads and unhandled promise errors to the app, and reloads the page when a project file changed.
const consoleBridgeScript = r'''<script>(function(){if(window.__fyleonBridge)return;window.__fyleonBridge=1;
function send(l,t,s,n){try{FyleonConsole.postMessage(JSON.stringify({l:l,t:String(t).slice(0,2000),s:s||'',n:n||0}))}catch(e){}}
['log','info','warn','error','debug'].forEach(function(k){var o=console[k];console[k]=function(){var a=[].slice.call(arguments).map(function(x){try{return typeof x==='object'?JSON.stringify(x):String(x)}catch(e){return String(x)}}).join(' ');send(k,a);if(o)o.apply(console,arguments)}});
window.addEventListener('error',function(e){if(e.target&&e.target!==window){send('error','Failed to load '+(e.target.src||e.target.href||e.target.tagName))}else{send('error',e.message,e.filename,e.lineno)}},true);
window.addEventListener('unhandledrejection',function(e){send('error','Unhandled promise: '+((e.reason&&e.reason.message)||e.reason))});
var v=null;setInterval(function(){fetch('/__fyleon_version',{cache:'no-store'}).then(function(r){return r.text()}).then(function(t){if(t==='off')return;if(v===null)v=t;else if(t!==v)location.reload()}).catch(function(){})},1200);
})();</script>''';

/// Puts [consoleBridgeScript] as early as possible into an HTML text (after <head>, else after <html>, else at the top).
String injectConsoleBridge(String html) {
  if (html.contains('window.__fyleonBridge')) return html;
  for (final tag in [RegExp(r'<head(\s[^>]*)?>', caseSensitive: false), RegExp(r'<html[^>]*>', caseSensitive: false)]) {
    final m = tag.firstMatch(html);
    if (m != null) return html.replaceRange(m.end, m.end, consoleBridgeScript);
  }
  final doctype = RegExp(r'<!doctype[^>]*>', caseSensitive: false).firstMatch(html);
  if (doctype != null) return html.replaceRange(doctype.end, doctype.end, consoleBridgeScript);
  return consoleBridgeScript + html;
}

enum ConsoleLevel { log, info, warn, error, debug }

class ConsoleEntry {
  const ConsoleEntry(this.level, this.text, {this.source = '', this.line = 0});

  final ConsoleLevel level;
  final String text;
  final String source;
  final int line;

  bool get isError => level == ConsoleLevel.error;
}

/// Parses the JSON the bridge sends. Returns null for anything that is not a valid message.
ConsoleEntry? parseConsoleMessage(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return null;
    final l = '${j['l']}';
    final level = ConsoleLevel.values.where((v) => v.name == l).firstOrNull ?? ConsoleLevel.log;
    final t = j['t'];
    if (t == null) return null;
    final n = j['n'];
    return ConsoleEntry(level, '$t', source: '${j['s'] ?? ''}', line: n is num ? n.toInt() : 0);
  } catch (_) {
    return null;
  }
}

/// Keeps the last [max] console lines (a page in a loop must not eat the phone's memory).
class ConsoleBuffer {
  ConsoleBuffer({this.max = 300});

  final int max;
  final List<ConsoleEntry> entries = [];

  void add(ConsoleEntry e) {
    entries.add(e);
    if (entries.length > max) entries.removeRange(0, entries.length - max);
  }

  void clear() => entries.clear();

  int get errorCount => entries.where((e) => e.isError).length;
  int get warnCount => entries.where((e) => e.level == ConsoleLevel.warn).length;

  String asText() => entries.map((e) => '[${e.level.name}] ${e.text}${e.source.isEmpty ? '' : '  (${e.source}:${e.line})'}').join('\n');
}

/// URL path ("/pages/about.html") of [file] inside the site [root]. Always uses "/" and percent-encodes.
String urlPathOf(String root, String file) {
  final rel = p.relative(file, from: root).split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');
  return '/$rel';
}

/// A request without a file extension (like /about or /users/5) may be a page of a single-page app.
bool isSpaRoute(String urlPath) {
  if (urlPath.startsWith('/__fyleon')) return false;
  final last = urlPath.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
  return !last.contains('.');
}

/// HTML pages of a site (relative paths, "/" separators), index first, then A-Z. Limits keep it fast on a phone.
Future<List<String>> listSitePages(String root, {int maxPages = 200, int maxDepth = 4}) async {
  final out = <String>[];
  Future<void> walk(Directory d, int depth) async {
    if (depth > maxDepth || out.length >= maxPages) return;
    List<FileSystemEntity> items;
    try {
      items = await d.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final e in items) {
      if (out.length >= maxPages) return;
      final name = p.basename(e.path);
      if (isIgnoredName(name)) continue;
      if (e is Directory) {
        await walk(e, depth + 1);
      } else if (e is File) {
        final ext = p.extension(name).toLowerCase();
        if (ext == '.html' || ext == '.htm') out.add(p.relative(e.path, from: root).replaceAll('\\', '/'));
      }
    }
  }

  await walk(Directory(root), 0);
  out.sort((a, b) {
    final ia = a.toLowerCase() == 'index.html' ? 0 : 1;
    final ib = b.toLowerCase() == 'index.html' ? 0 : 1;
    if (ia != ib) return ia - ib;
    return a.toLowerCase().compareTo(b.toLowerCase());
  });
  return out;
}

/// A number that changes when any project file is saved (newest modified time + file count).
/// Scans at most [maxFiles] files and skips big generated folders, so it stays cheap.
Future<String> siteVersion(String root, {int maxFiles = 1500}) async {
  var newest = 0;
  var count = 0;
  Future<void> walk(Directory d) async {
    if (count >= maxFiles) return;
    List<FileSystemEntity> items;
    try {
      items = await d.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final e in items) {
      if (count >= maxFiles) return;
      final name = p.basename(e.path);
      if (isIgnoredName(name)) continue;
      if (e is Directory) {
        await walk(e);
      } else if (e is File) {
        count++;
        try {
          final m = e.lastModifiedSync().millisecondsSinceEpoch;
          if (m > newest) newest = m;
        } catch (_) {}
      }
    }
  }

  await walk(Directory(root));
  return '$newest-$count';
}
