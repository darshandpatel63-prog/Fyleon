import 'dart:convert';

import 'package:xml/xml.dart';

// JSON / XML as a tree (collapsible view). Pure Dart, tested.

enum TreeKind { object, array, string, number, boolean, nul, element, attribute, text }

class TreeNode {
  TreeNode(this.label, this.kind, {this.value, List<TreeNode>? children}) : children = children ?? [];

  final String label;
  final TreeKind kind;
  final String? value;
  final List<TreeNode> children;

  bool get isLeaf => children.isEmpty;

  /// Short text after the label: "{3}" "[12]" "\"text\"" "42".
  String get summary => switch (kind) {
        TreeKind.object => '{${children.length}}',
        TreeKind.array => '[${children.length}]',
        TreeKind.element => children.isEmpty ? (value ?? '') : '<${children.length}>',
        _ => value ?? '',
      };

  /// Every node below (for search and counters).
  int get count => 1 + children.fold<int>(0, (a, c) => a + c.count);
}

TreeNode jsonToTree(Object? v, [String label = 'root']) {
  if (v is Map) {
    return TreeNode(label, TreeKind.object, children: [for (final e in v.entries) jsonToTree(e.value, '${e.key}')]);
  }
  if (v is List) {
    return TreeNode(label, TreeKind.array, children: [for (var i = 0; i < v.length; i++) jsonToTree(v[i], '[$i]')]);
  }
  if (v is String) return TreeNode(label, TreeKind.string, value: '"$v"');
  if (v is num) return TreeNode(label, TreeKind.number, value: '$v');
  if (v is bool) return TreeNode(label, TreeKind.boolean, value: '$v');
  return TreeNode(label, TreeKind.nul, value: 'null');
}

/// JSON, or JSON Lines (one value per line) when the whole text is not one value.
TreeNode parseJsonTree(String text) {
  final t = text.startsWith('﻿') ? text.substring(1) : text;
  try {
    return jsonToTree(jsonDecode(t));
  } on FormatException {
    final lines = t.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) rethrow;
    return TreeNode('root', TreeKind.array, children: [for (var i = 0; i < lines.length; i++) jsonToTree(jsonDecode(lines[i]), 'line ${i + 1}')]);
  }
}

TreeNode _xmlNode(XmlElement e) {
  final kids = <TreeNode>[
    for (final a in e.attributes) TreeNode('@${a.name.qualified}', TreeKind.attribute, value: a.value),
  ];
  final texts = <String>[];
  for (final c in e.children) {
    if (c is XmlElement) {
      kids.add(_xmlNode(c));
    } else if (c is XmlText || c is XmlCDATA) {
      final v = c.value?.trim() ?? '';
      if (v.isNotEmpty) texts.add(v);
    }
  }
  final text = texts.join(' ');
  // an element with only text shows the text next to its name
  if (kids.isEmpty) return TreeNode(e.name.qualified, TreeKind.element, value: text);
  if (text.isNotEmpty) kids.insert(0, TreeNode('#text', TreeKind.text, value: text));
  return TreeNode(e.name.qualified, TreeKind.element, children: kids);
}

TreeNode parseXmlTree(String text) {
  final doc = XmlDocument.parse(text.startsWith('﻿') ? text.substring(1) : text);
  return _xmlNode(doc.rootElement);
}

/// Paths of nodes whose label or value contains [q] (case-insensitive), e.g. "root/items/[3]/name".
List<String> searchTree(TreeNode root, String q, {int max = 500}) {
  final out = <String>[];
  final needle = q.toLowerCase();
  void walk(TreeNode n, String path) {
    if (out.length >= max) return;
    final here = path.isEmpty ? n.label : '$path/${n.label}';
    if (n.label.toLowerCase().contains(needle) || (n.value?.toLowerCase().contains(needle) ?? false)) out.add(here);
    for (final c in n.children) {
      walk(c, here);
    }
  }

  walk(root, '');
  return out;
}

/// Pretty JSON text (2 spaces) for the "Format" button.
String prettyJson(String text) => const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
