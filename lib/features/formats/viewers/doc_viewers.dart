import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/github.dart';

import '../../files/domain/file_item.dart';
import '../format_scaffold.dart';
import '../parsers/doc_parsers.dart';

Future<DocText> _odt((String, String) a) async => parseOdt(await File(a.$1).readAsBytes(), a.$2);

Future<DocText> _fb2((String, String) a) async {
  final bytes = await File(a.$1).readAsBytes();
  var text = utf8.decode(bytes, allowMalformed: true);
  // old Russian books: <?xml encoding="windows-1251"?> -> only latin1 fallback here (letters may look wrong)
  if (text.contains('�')) text = latin1.decode(bytes);
  return parseFb2(text, a.$2);
}

Future<DocText> _rtf((String, String) a) async {
  final lines = parseRtf(latin1.decode(await File(a.$1).readAsBytes()));
  final blocks = <DocBlock>[];
  final para = StringBuffer();
  for (final l in lines) {
    if (l.trim().isEmpty) {
      if (para.isNotEmpty) {
        blocks.add(DocBlock(BlockKind.paragraph, text: para.toString()));
        para.clear();
      }
    } else {
      if (para.isNotEmpty) para.write('\n');
      para.write(l);
    }
  }
  if (para.isNotEmpty) blocks.add(DocBlock(BlockKind.paragraph, text: para.toString()));
  return DocText(a.$2, blocks);
}

Future<DocText> _odp((String, String) a) async {
  final slides = parseOdp(await File(a.$1).readAsBytes());
  final blocks = <DocBlock>[];
  for (var i = 0; i < slides.length; i++) {
    blocks.add(DocBlock(BlockKind.heading, text: 'Slide ${i + 1}', level: 2));
    for (final t in slides[i].$2) {
      blocks.add(DocBlock(BlockKind.paragraph, text: t));
    }
  }
  return DocText(a.$2, blocks);
}

/// Reader for ODT, FB2, RTF, ODP text: comfortable text size (+ / -), headings, lists, tables, pictures, quotes.
class DocTextScreen extends StatefulWidget {
  const DocTextScreen({super.key, required this.item, required this.kind});

  final FileItem item;

  /// 'odt' | 'fb2' | 'rtf' | 'odp'
  final String kind;

  @override
  State<DocTextScreen> createState() => _DocTextScreenState();
}

class _DocTextScreenState extends State<DocTextScreen> {
  double _size = 16;

  Future<DocText> _load() {
    final a = (widget.item.path, widget.item.name);
    return switch (widget.kind) {
      'fb2' => compute(_fb2, a),
      'rtf' => compute(_rtf, a),
      'odp' => compute(_odp, a),
      _ => compute(_odt, a),
    };
  }

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: widget.item,
      actions: [
        IconButton(tooltip: 'Smaller text', icon: const Icon(Icons.text_decrease_rounded), onPressed: () => setState(() => _size = (_size - 1).clamp(11, 30))),
        IconButton(tooltip: 'Bigger text', icon: const Icon(Icons.text_increase_rounded), onPressed: () => setState(() => _size = (_size + 1).clamp(11, 30))),
      ],
      body: FormatLoader<DocText>(load: _load, builder: (context, d) => _DocBody(doc: d, size: _size)),
    );
  }
}

class _DocBody extends StatelessWidget {
  const _DocBody({required this.doc, required this.size});

  final DocText doc;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blocks = doc.blocks;
    final hasHead = doc.cover != null || doc.author != null;
    if (blocks.isEmpty && !hasHead) return const FormatMessage(icon: Icons.notes_rounded, text: 'No text found in this file.');
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        itemCount: blocks.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (doc.cover != null)
                  Center(child: Padding(padding: const EdgeInsets.only(bottom: 16), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(doc.cover!, height: 260)))),
                if (doc.author != null) Text(doc.author!, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: size - 2)),
                Text('${doc.words} words', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                const SizedBox(height: 8),
              ],
            );
          }
          final b = blocks[i - 1];
          switch (b.kind) {
            case BlockKind.heading:
              return Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 8),
                child: Text(b.text, style: TextStyle(fontSize: size + (b.level <= 1 ? 8 : (b.level == 2 ? 5 : 2)), fontWeight: FontWeight.w800, height: 1.25)),
              );
            case BlockKind.listItem:
              return Padding(
                padding: EdgeInsets.only(left: 16.0 * b.level, bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('•  ', style: TextStyle(fontSize: size)),
                  Expanded(child: Text(b.text, style: TextStyle(fontSize: size, height: 1.5))),
                ]),
              );
            case BlockKind.quote:
              return Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(border: Border(left: BorderSide(color: scheme.primary, width: 3))),
                child: Text(b.text, style: TextStyle(fontSize: size, fontStyle: FontStyle.italic, height: 1.5)),
              );
            case BlockKind.table:
              final rows = b.rows.length > 300 ? b.rows.sublist(0, 300) : b.rows;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  border: TableBorder.all(color: scheme.outlineVariant),
                  children: [
                    for (final r in rows)
                      TableRow(children: [
                        for (var c = 0; c < rows.fold<int>(0, (a, x) => a > x.length ? a : x.length); c++)
                          Padding(padding: const EdgeInsets.all(6), child: Text(c < r.length ? r[c] : '', style: TextStyle(fontSize: size - 2))),
                      ]),
                  ],
                ),
              );
            case BlockKind.image:
              return Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Image.memory(b.image!));
            case BlockKind.code:
              return Text(b.text, style: TextStyle(fontFamily: 'monospace', fontSize: size - 2));
            case BlockKind.paragraph:
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(b.text, style: TextStyle(fontSize: size, height: 1.55)),
              );
          }
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ Jupyter

/// Only languages the highlighter knows (an unknown one would throw while drawing).
String _hlLang(String l) => switch (l.toLowerCase()) {
      'python' || 'python3' || 'ipython' => 'python',
      'r' => 'r',
      'julia' => 'julia',
      'javascript' || 'typescript' => 'javascript',
      'scala' => 'scala',
      'bash' || 'sh' || 'shell' => 'bash',
      'sql' => 'sql',
      'java' => 'java',
      'kotlin' => 'kotlin',
      'go' => 'go',
      'rust' => 'rust',
      'c++' || 'cpp' => 'cpp',
      _ => 'plaintext',
    };

Future<Notebook> _nb(String path) async => parseNotebook(utf8.decode(await File(path).readAsBytes(), allowMalformed: true));

/// Jupyter notebook: markdown cells as text, code cells with colours, saved outputs (text, pictures, errors). Nothing runs.
class NotebookScreen extends StatelessWidget {
  const NotebookScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FormatScaffold(
      item: item,
      body: FormatLoader<Notebook>(
        load: () => compute(_nb, item.path),
        builder: (context, nb) {
          if (nb.cells.isEmpty) return const FormatMessage(icon: Icons.code_off_rounded, text: 'This notebook has no cells.');
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            itemCount: nb.cells.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text('${nb.cells.length} cells - ${nb.language} - outputs are the saved ones, nothing is run', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                );
              }
              final c = nb.cells[i - 1];
              if (c.type == 'markdown') {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: SelectableText(c.source.replaceAll(RegExp(r'^#+\s*', multiLine: true), ''), style: TextStyle(fontSize: c.source.trimLeft().startsWith('#') ? 18 : 15, height: 1.45)),
                );
              }
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                      child: Text('In [${c.count ?? ' '}]', style: TextStyle(color: scheme.primary, fontSize: 12, fontFamily: 'monospace')),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: HighlightView(
                        c.source,
                        language: c.type == 'code' ? _hlLang(nb.language) : 'plaintext',
                        theme: dark ? atomOneDarkTheme : githubTheme,
                        padding: const EdgeInsets.all(10),
                        textStyle: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                      ),
                    ),
                    for (final o in c.outputs)
                      Container(
                        color: o.isError ? scheme.errorContainer : scheme.surfaceContainerHighest,
                        padding: const EdgeInsets.all(10),
                        child: o.image != null
                            ? Image.memory(o.image!)
                            : SelectableText(
                                (o.text ?? o.html?.replaceAll(RegExp(r'<[^>]+>'), ' ') ?? '').trimRight(),
                                style: TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: o.isError ? scheme.onErrorContainer : null),
                              ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
