import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/animations.dart';
import '../../files/domain/file_item.dart';
import '../../viewer/text_viewer.dart';
import '../format_scaffold.dart';
import '../parsers/tree_parser.dart';

Future<TreeNode> _load((String, bool) a) async {
  final text = utf8.decode(await File(a.$1).readAsBytes(), allowMalformed: true);
  return a.$2 ? parseXmlTree(text) : parseJsonTree(text);
}

/// JSON / XML as a collapsible tree with search; "Text" opens the code viewer (Edit is there).
class TreeViewerScreen extends StatefulWidget {
  const TreeViewerScreen({super.key, required this.item, required this.xml});

  final FileItem item;
  final bool xml;

  @override
  State<TreeViewerScreen> createState() => _TreeViewerScreenState();
}

class _Row {
  const _Row(this.node, this.depth, this.path);

  final TreeNode node;
  final int depth;
  final String path;
}

class _TreeViewerScreenState extends State<TreeViewerScreen> {
  final Set<String> _open = {'root'};
  String _q = '';
  Set<String> _hits = {};

  List<_Row> _visible(TreeNode root) {
    final out = <_Row>[];
    void walk(TreeNode n, int depth, String path) {
      out.add(_Row(n, depth, path));
      if (n.isLeaf || !_open.contains(path)) return;
      for (var i = 0; i < n.children.length; i++) {
        walk(n.children[i], depth + 1, '$path/${n.children[i].label}#$i');
      }
    }

    walk(root, 0, 'root');
    return out;
  }

  void _search(TreeNode root, String q) {
    _q = q;
    _hits = {};
    if (q.trim().isEmpty) {
      setState(() {});
      return;
    }
    final needle = q.toLowerCase();
    void walk(TreeNode n, String path, List<String> parents) {
      final match = n.label.toLowerCase().contains(needle) || (n.value?.toLowerCase().contains(needle) ?? false);
      if (match) {
        _hits.add(path);
        _open.addAll(parents); // open the way to every match
      }
      for (var i = 0; i < n.children.length && _hits.length < 500; i++) {
        walk(n.children[i], '$path/${n.children[i].label}#$i', [...parents, path]);
      }
    }

    walk(root, 'root', const []);
    setState(() {});
  }

  void _expandAll(TreeNode root, bool open) {
    setState(() {
      _open.clear();
      _open.add('root');
      if (!open) return;
      void walk(TreeNode n, String path, int depth) {
        if (depth > 6) return; // huge files: open six levels
        _open.add(path);
        for (var i = 0; i < n.children.length; i++) {
          walk(n.children[i], '$path/${n.children[i].label}#$i', depth + 1);
        }
      }

      walk(root, 'root', 0);
    });
  }

  Color _color(TreeKind k, ColorScheme s) => switch (k) {
        TreeKind.string || TreeKind.text => const Color(0xFF2E9E5B),
        TreeKind.number => const Color(0xFF2B6CD9),
        TreeKind.boolean || TreeKind.nul => const Color(0xFFD97706),
        TreeKind.attribute => const Color(0xFF9333EA),
        _ => s.onSurfaceVariant,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: widget.item,
      actions: [
        IconButton(
          tooltip: 'Text / edit',
          icon: const Icon(Icons.data_object_rounded),
          onPressed: () => Navigator.of(context).push(fadeSlideRoute(TextViewerScreen(item: widget.item, forceText: true))),
        ),
      ],
      body: FormatLoader<TreeNode>(
        load: () => compute(_load, (widget.item.path, widget.xml)),
        errorText: widget.xml ? 'This XML has an error.' : 'This JSON has an error (it is shown as text with "Text / edit").',
        builder: (context, root) {
          final rows = _visible(root);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded), hintText: 'Search keys and values', border: OutlineInputBorder()),
                        onChanged: (v) => _search(root, v),
                      ),
                    ),
                    IconButton(tooltip: 'Open all', icon: const Icon(Icons.unfold_more_rounded), onPressed: () => _expandAll(root, true)),
                    IconButton(tooltip: 'Close all', icon: const Icon(Icons.unfold_less_rounded), onPressed: () => _expandAll(root, false)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${root.count} items${_q.isEmpty ? '' : ' - ${_hits.length} found'}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final n = r.node;
                    final open = _open.contains(r.path);
                    final hit = _hits.contains(r.path);
                    return InkWell(
                      onTap: n.isLeaf
                          ? null
                          : () => setState(() {
                                if (open) {
                                  _open.remove(r.path);
                                } else {
                                  _open.add(r.path);
                                }
                              }),
                      onLongPress: () {
                        Clipboard.setData(ClipboardData(text: n.value ?? n.label));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied'), duration: Duration(seconds: 1)));
                      },
                      child: Container(
                        color: hit ? scheme.primaryContainer.withValues(alpha: 0.5) : null,
                        padding: EdgeInsets.fromLTRB(8.0 + r.depth * 16, 6, 12, 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 22,
                              child: n.isLeaf ? null : Icon(open ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 20),
                            ),
                            Flexible(
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: n.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  if (n.summary.isNotEmpty) const TextSpan(text: '  '),
                                  TextSpan(text: n.summary, style: TextStyle(color: _color(n.kind, scheme))),
                                ]),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
