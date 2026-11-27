import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../../core/utils/archive_utils.dart';

// OpenDocument (ODT / ODS / ODP, also flat FODT / FODS / FODP), RTF, FictionBook (FB2), Jupyter (IPYNB). Pure, tested.

// ------------------------------------------------------------------ common blocks

enum BlockKind { heading, paragraph, listItem, table, image, quote, code }

class DocBlock {
  const DocBlock(this.kind, {this.text = '', this.level = 0, this.rows = const [], this.image});

  final BlockKind kind;
  final String text;
  final int level;
  final List<List<String>> rows;
  final Uint8List? image;
}

class DocText {
  DocText(this.title, this.blocks, {this.author, this.cover});

  final String title;
  final List<DocBlock> blocks;
  final String? author;
  final Uint8List? cover;

  int get words => blocks.fold(0, (a, b) => a + b.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length);
}

// ------------------------------------------------------------------ OpenDocument

const _textNs = 'urn:oasis:names:tc:opendocument:xmlns:text:1.0';
const _tableNs = 'urn:oasis:names:tc:opendocument:xmlns:table:1.0';

/// content.xml from a zipped ODF file, or the whole flat (F*) file.
String odfContentXml(Uint8List bytes) {
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    final z = ZipDecoder().decodeBytes(bytes);
    for (final f in z.files) {
      if (f.name == 'content.xml') return utf8.decode(archiveFileBytes(f), allowMalformed: true);
    }
    throw const FormatException('content.xml missing');
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// Text of an ODF element: spans, line breaks, tabs, spaces (text:s c="3").
String odfInlineText(XmlElement e) {
  final b = StringBuffer();
  void walk(XmlNode n) {
    if (n is XmlText) {
      b.write(n.value);
    } else if (n is XmlElement) {
      final l = n.name.local;
      if (l == 'line-break') {
        b.write('\n');
      } else if (l == 'tab') {
        b.write('\t');
      } else if (l == 's') {
        b.write(' ' * (int.tryParse(n.getAttribute('c', namespace: _textNs) ?? n.getAttribute('text:c') ?? '1') ?? 1));
      } else if (l == 'note' || l == 'annotation') {
        // footnotes / comments: skipped in the running text
      } else {
        for (final c in n.children) {
          walk(c);
        }
      }
    }
  }

  for (final c in e.children) {
    walk(c);
  }
  return b.toString();
}

List<List<String>> _odfTableRows(XmlElement table, {int maxRows = 5000, int maxCols = 200}) {
  final rows = <List<String>>[];
  for (final r in table.descendants.whereType<XmlElement>().where((x) => x.name.local == 'table-row')) {
    final repeatRow = int.tryParse(r.getAttribute('number-rows-repeated', namespace: _tableNs) ?? r.getAttribute('table:number-rows-repeated') ?? '1') ?? 1;
    final cells = <String>[];
    for (final c in r.childElements.where((x) => x.name.local == 'table-cell' || x.name.local == 'covered-table-cell')) {
      final rep = int.tryParse(c.getAttribute('number-columns-repeated', namespace: _tableNs) ?? c.getAttribute('table:number-columns-repeated') ?? '1') ?? 1;
      final text = c.childElements.where((p) => p.name.local == 'p').map(odfInlineText).join('\n');
      for (var k = 0; k < rep && cells.length < maxCols; k++) {
        cells.add(text);
      }
    }
    // trailing empty cells are padding (ODF repeats empty cells up to column 1024)
    while (cells.isNotEmpty && cells.last.isEmpty) {
      cells.removeLast();
    }
    for (var k = 0; k < repeatRow && rows.length < maxRows; k++) {
      rows.add(cells);
      if (cells.isEmpty) break; // a huge block of empty rows counts once
    }
  }
  while (rows.isNotEmpty && rows.last.isEmpty) {
    rows.removeLast();
  }
  return rows;
}

DocText parseOdt(Uint8List bytes, String title) {
  final doc = XmlDocument.parse(odfContentXml(bytes));
  final body = doc.descendants.whereType<XmlElement>().firstWhere((e) => e.name.local == 'text' && e.parentElement?.name.local == 'body',
      orElse: () => doc.rootElement);
  final blocks = <DocBlock>[];
  void walk(XmlElement e, int listLevel) {
    for (final c in e.childElements) {
      switch (c.name.local) {
        case 'h':
          final lvl = int.tryParse(c.getAttribute('outline-level', namespace: _textNs) ?? c.getAttribute('text:outline-level') ?? '1') ?? 1;
          blocks.add(DocBlock(BlockKind.heading, text: odfInlineText(c), level: lvl));
        case 'p':
          final t = odfInlineText(c);
          blocks.add(DocBlock(listLevel > 0 ? BlockKind.listItem : BlockKind.paragraph, text: t, level: listLevel));
        case 'list':
          for (final item in c.childElements) {
            walk(item, listLevel + 1);
          }
        case 'list-item' || 'section' || 'index-body' || 'table-of-content':
          walk(c, listLevel);
        case 'table':
          blocks.add(DocBlock(BlockKind.table, rows: _odfTableRows(c)));
      }
    }
  }

  walk(body, 0);
  return DocText(title, blocks);
}

class SheetData {
  const SheetData(this.name, this.rows);

  final String name;
  final List<List<String>> rows;
}

List<SheetData> parseOds(Uint8List bytes) {
  final doc = XmlDocument.parse(odfContentXml(bytes));
  return [
    for (final t in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'table' && e.name.namespaceUri == _tableNs || e.name.qualified == 'table:table'))
      SheetData(t.getAttribute('name', namespace: _tableNs) ?? t.getAttribute('table:name') ?? 'Sheet', _odfTableRows(t)),
  ];
}

/// ODP: every slide as (name, texts of its frames).
List<(String, List<String>)> parseOdp(Uint8List bytes) {
  final doc = XmlDocument.parse(odfContentXml(bytes));
  final out = <(String, List<String>)>[];
  for (final page in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'page')) {
    final texts = <String>[];
    for (final p in page.descendants.whereType<XmlElement>().where((e) => e.name.local == 'p' || e.name.local == 'h')) {
      final t = odfInlineText(p).trim();
      if (t.isNotEmpty) texts.add(t);
    }
    out.add((page.getAttribute('draw:name') ?? 'Slide ${out.length + 1}', texts));
  }
  return out;
}

// ------------------------------------------------------------------ RTF

/// RTF to plain paragraphs: groups like fonts / colours / pictures are skipped, \'hh and \uN are decoded.
List<String> parseRtf(String rtf) {
  final out = StringBuffer();
  final skipStack = <bool>[false];
  var ucSkip = 1;
  var pendingSkip = 0;
  const skipDest = {'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'header', 'footer', 'headerl', 'headerr', 'footerl', 'footerr', 'listtable', 'listoverridetable',
    'rsidtbl', 'generator', 'xmlnstbl', 'themedata', 'colorschememapping', 'datastore', 'latentstyles', 'object', 'fldinst', 'bkmkstart', 'bkmkend'};
  final cp = <int>[]; // bytes of \'hh, decoded as Windows-1252-ish latin1
  void flushBytes() {
    if (cp.isEmpty) return;
    out.write(latin1.decode(cp));
    cp.clear();
  }

  var i = 0;
  final n = rtf.length;
  while (i < n) {
    final c = rtf[i];
    final skipping = skipStack.last;
    if (c == '{') {
      flushBytes();
      skipStack.add(skipping);
      i++;
      continue;
    }
    if (c == '}') {
      flushBytes();
      if (skipStack.length > 1) skipStack.removeLast();
      i++;
      continue;
    }
    if (c == '\\') {
      if (i + 1 >= n) break;
      final d = rtf[i + 1];
      if (d == '\\' || d == '{' || d == '}') {
        flushBytes();
        if (!skipping) out.write(d);
        i += 2;
        continue;
      }
      if (d == '*') {
        skipStack[skipStack.length - 1] = true;
        i += 2;
        continue;
      }
      if (d == "'") {
        final h = int.tryParse(rtf.substring(i + 2, i + 4 <= n ? i + 4 : n), radix: 16);
        if (pendingSkip > 0) {
          pendingSkip--;
        } else if (h != null && !skipping) {
          cp.add(h);
        }
        i += 4;
        continue;
      }
      if (d == '~') {
        if (!skipping) out.write(' ');
        i += 2;
        continue;
      }
      if (d == '\n' || d == '\r') {
        if (!skipping) out.write('\n');
        i += 2;
        continue;
      }
      // control word
      var j = i + 1;
      while (j < n && RegExp(r'[a-zA-Z]').hasMatch(rtf[j])) {
        j++;
      }
      final word = rtf.substring(i + 1, j);
      var k = j;
      if (k < n && (rtf[k] == '-' || RegExp(r'\d').hasMatch(rtf[k]))) {
        k++;
        while (k < n && RegExp(r'\d').hasMatch(rtf[k])) {
          k++;
        }
      }
      final param = int.tryParse(rtf.substring(j, k));
      if (k < n && rtf[k] == ' ') k++;
      i = k;
      flushBytes();
      if (skipDest.contains(word)) {
        skipStack[skipStack.length - 1] = true;
        continue;
      }
      if (skipping) continue;
      switch (word) {
        case 'par' || 'line' || 'sect' || 'page' || 'row':
          out.write('\n');
        case 'tab' || 'cell':
          out.write('\t');
        case 'emdash':
          out.write('—');
        case 'endash':
          out.write('–');
        case 'bullet':
          out.write('•');
        case 'lquote':
          out.write('‘');
        case 'rquote':
          out.write('’');
        case 'ldblquote':
          out.write('“');
        case 'rdblquote':
          out.write('”');
        case 'uc':
          ucSkip = param ?? 1;
        case 'u':
          var code = param ?? 0;
          if (code < 0) code += 65536;
          out.writeCharCode(code);
          pendingSkip = ucSkip;
      }
      continue;
    }
    if (c == '\r' || c == '\n') {
      i++;
      continue;
    }
    if (pendingSkip > 0) {
      pendingSkip--;
      i++;
      continue;
    }
    if (!skipping) {
      flushBytes();
      out.write(c);
    }
    i++;
  }
  flushBytes();
  return out.toString().split('\n').map((l) => l.trimRight()).toList();
}

// ------------------------------------------------------------------ FictionBook

DocText parseFb2(String text, String fallbackTitle) {
  final doc = XmlDocument.parse(text);
  XmlElement? first(XmlNode n, String local) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == local).firstOrNull;
  final titleInfo = first(doc, 'title-info');
  final title = titleInfo == null ? null : first(titleInfo, 'book-title')?.innerText.trim();
  String? author;
  final a = titleInfo == null ? null : first(titleInfo, 'author');
  if (a != null) {
    author = [first(a, 'first-name')?.innerText, first(a, 'middle-name')?.innerText, first(a, 'last-name')?.innerText].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).join(' ');
  }
  // pictures (<binary id="cover.jpg">base64</binary>)
  final binaries = <String, Uint8List>{};
  for (final b in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'binary')) {
    final id = b.getAttribute('id');
    if (id == null) continue;
    try {
      binaries[id] = base64.decode(b.innerText.replaceAll(RegExp(r'\s'), ''));
    } catch (_) {}
  }
  String? href(XmlElement img) {
    for (final at in img.attributes) {
      if (at.name.local == 'href') return at.value.replaceFirst('#', '');
    }
    return null;
  }

  Uint8List? cover;
  final coverEl = titleInfo == null ? null : first(titleInfo, 'coverpage');
  if (coverEl != null) {
    final img = first(coverEl, 'image');
    if (img != null) cover = binaries[href(img)];
  }
  final blocks = <DocBlock>[];
  void section(XmlElement s, int depth) {
    for (final c in s.childElements) {
      switch (c.name.local) {
        case 'title':
          final t = c.childElements.map((p) => p.innerText.trim()).where((x) => x.isNotEmpty).join(' - ');
          if (t.isNotEmpty) blocks.add(DocBlock(BlockKind.heading, text: t, level: depth + 1));
        case 'p':
          blocks.add(DocBlock(BlockKind.paragraph, text: c.innerText.trim()));
        case 'subtitle':
          blocks.add(DocBlock(BlockKind.heading, text: c.innerText.trim(), level: depth + 2));
        case 'epigraph' || 'cite':
          for (final p in c.childElements) {
            blocks.add(DocBlock(BlockKind.quote, text: p.innerText.trim()));
          }
        case 'poem':
          for (final v in c.descendants.whereType<XmlElement>().where((e) => e.name.local == 'v')) {
            blocks.add(DocBlock(BlockKind.quote, text: v.innerText.trim()));
          }
        case 'image':
          final img = binaries[href(c)];
          if (img != null) blocks.add(DocBlock(BlockKind.image, image: img));
        case 'empty-line':
          blocks.add(const DocBlock(BlockKind.paragraph));
        case 'section':
          section(c, depth + 1);
      }
    }
  }

  for (final body in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'body')) {
    if (body.getAttribute('name') == 'notes') {
      blocks.add(const DocBlock(BlockKind.heading, text: 'Notes', level: 1));
    }
    section(body, 0);
  }
  return DocText(title == null || title.isEmpty ? fallbackTitle : title, blocks, author: author, cover: cover);
}

// ------------------------------------------------------------------ Jupyter

class NbOutput {
  const NbOutput({this.text, this.image, this.isError = false, this.html});

  final String? text;
  final Uint8List? image;
  final String? html;
  final bool isError;
}

class NbCell {
  const NbCell(this.type, this.source, this.outputs, {this.count});

  final String type; // markdown, code, raw
  final String source;
  final List<NbOutput> outputs;
  final int? count;
}

class Notebook {
  const Notebook(this.language, this.cells);

  final String language;
  final List<NbCell> cells;
}

String _joinSrc(Object? s) => s is List ? s.join() : (s?.toString() ?? '');

final _ansi = RegExp(r'\x1B\[[0-9;]*[A-Za-z]');

Notebook parseNotebook(String text) {
  final j = jsonDecode(text);
  if (j is! Map) throw const FormatException('not a notebook');
  final meta = j['metadata'];
  var lang = 'python';
  if (meta is Map) {
    final li = meta['language_info'];
    final ks = meta['kernelspec'];
    if (li is Map && li['name'] is String) {
      lang = li['name'] as String;
    } else if (ks is Map && ks['language'] is String) {
      lang = ks['language'] as String;
    }
  }
  final cells = <NbCell>[];
  final raw = j['cells'] ?? (j['worksheets'] is List && (j['worksheets'] as List).isNotEmpty ? ((j['worksheets'] as List).first as Map)['cells'] : null);
  if (raw is List) {
    for (final c in raw) {
      if (c is! Map) continue;
      final outs = <NbOutput>[];
      final o = c['outputs'];
      if (o is List) {
        for (final x in o) {
          if (x is! Map) continue;
          final t = x['output_type'];
          if (t == 'stream') {
            outs.add(NbOutput(text: _joinSrc(x['text'])));
          } else if (t == 'error') {
            outs.add(NbOutput(text: '${x['ename']}: ${x['evalue']}\n${_joinSrc((x['traceback'] as List?)?.join('\n')).replaceAll(_ansi, '')}', isError: true));
          } else {
            final data = x['data'];
            if (data is Map) {
              final png = data['image/png'] ?? data['image/jpeg'];
              if (png != null) {
                try {
                  outs.add(NbOutput(image: base64.decode(_joinSrc(png).replaceAll(RegExp(r'\s'), ''))));
                  continue;
                } catch (_) {}
              }
              if (data['text/plain'] != null) {
                outs.add(NbOutput(text: _joinSrc(data['text/plain']), html: data['text/html'] == null ? null : _joinSrc(data['text/html'])));
              } else if (data['text/html'] != null) {
                outs.add(NbOutput(html: _joinSrc(data['text/html'])));
              }
            }
          }
        }
      }
      cells.add(NbCell('${c['cell_type'] ?? 'code'}', _joinSrc(c['source'] ?? c['input']), outs, count: c['execution_count'] is int ? c['execution_count'] as int : null));
    }
  }
  return Notebook(lang, cells);
}
