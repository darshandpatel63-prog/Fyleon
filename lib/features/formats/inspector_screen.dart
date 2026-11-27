import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/native/native_bridge.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../files/domain/file_item.dart';
import '../packs/format_packs_screen.dart';
import 'format_catalog.dart';
import 'format_details.dart';
import 'format_router.dart';
import 'format_scaffold.dart';
import 'magic.dart';

class _Head {
  const _Head(this.bytes, this.magic, this.facts, this.strings);

  final Uint8List bytes;
  final MagicResult? magic;
  final List<Fact> facts;
  final List<String> strings;
}

/// Top-level (runs in an isolate): reads the first MB and analyses it.
_Head _readHead(String path) {
  final f = File(path);
  final raf = f.openSync();
  try {
    final len = raf.lengthSync();
    final head = raf.readSync(len < 1024 * 1024 ? len : 1024 * 1024);
    final magic = detectMagic(head);
    final facts = formatFacts(head);
    final strings = extractStrings(head.length > 256 * 1024 ? Uint8List.sublistView(head, 0, 256 * 1024) : head, max: 400);
    return _Head(head, magic, facts, strings);
  } finally {
    raf.closeSync();
  }
}

Future<List<String>> _hashes(String path) async {
  final f = File(path);
  final r = await Future.wait([md5.bind(f.openRead()).first, sha1.bind(f.openRead()).first, sha256.bind(f.openRead()).first]);
  return r.map((d) => d.toString()).toList();
}

Future<List<String>> _hexPage((String, int) a) async {
  final raf = await File(a.$1).open();
  try {
    await raf.setPosition(a.$2);
    final b = await raf.read(4096);
    return hexLines(b, baseOffset: a.$2);
  } finally {
    await raf.close();
  }
}

/// R0 / R1 for EVERY file (blueprint F0): real type by content, catalog facts, hashes, hex, strings, "Open as",
/// "Open with another app". Replaces the old "cannot preview" screen: never an empty error.
class InspectorScreen extends StatefulWidget {
  const InspectorScreen({super.key, required this.item, this.reason});

  final FileItem item;
  final String? reason;

  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  late final Future<_Head> _head = compute(_readHead, widget.item.path);
  List<String>? _hash;
  bool _hashing = false;
  final List<String> _hex = [];
  int _hexOffset = 0;
  bool _hexLoading = false;
  int _tab = 0;

  FileItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _moreHex();
  }

  Future<void> _moreHex() async {
    if (_hexLoading || _hexOffset >= item.size) return;
    setState(() => _hexLoading = true);
    try {
      final lines = await compute(_hexPage, (item.path, _hexOffset));
      _hex.addAll(lines);
      _hexOffset += 4096;
    } catch (_) {}
    if (mounted) setState(() => _hexLoading = false);
  }

  Future<void> _calcHashes() async {
    setState(() => _hashing = true);
    try {
      final h = await compute(_hashes, item.path);
      if (mounted) setState(() => _hash = h);
    } catch (_) {}
    if (mounted) setState(() => _hashing = false);
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied'), duration: Duration(seconds: 1)));
  }

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: item,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Info')),
              ButtonSegment(value: 1, label: Text('Hex')),
              ButtonSegment(value: 2, label: Text('Text')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
      ),
      body: FutureBuilder<_Head>(
        future: _head,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final h = snap.data;
          if (h == null) return const FormatMessage(icon: Icons.error_outline_rounded, text: 'This file could not be read (no access or it was moved).');
          return switch (_tab) {
            1 => _hexView(),
            2 => _stringsView(h),
            _ => _info(h),
          };
        },
      ),
    );
  }

  Widget _info(_Head h) {
    final scheme = Theme.of(context).colorScheme;
    final cat = formatForName(item.name);
    final detectedViewer = h.magic?.ext == null ? null : formatForExt(h.magic!.ext!);
    final openAs = <(String, String, IconData)>[
      if (detectedViewer != null && detectedViewer.viewer != Viewers.inspect && detectedViewer.viewer != cat?.viewer)
        ('As ${h.magic!.label}', detectedViewer.viewer, Icons.auto_fix_high_rounded),
      ('Text', Viewers.text, Icons.article_rounded),
      ('Picture', Viewers.image, Icons.image_rounded),
      ('Archive', Viewers.archive, Icons.folder_zip_rounded),
      ('Audio / video', Viewers.media, Icons.play_circle_rounded),
    ];
    Widget row(String a, String b) => ListTile(
          dense: true,
          title: Text(a, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
          subtitle: SelectableText(b, style: TextStyle(color: scheme.onSurface, fontSize: 14)),
        );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.magic?.label ?? 'Unknown binary data', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  cat == null
                      ? 'Not in Fyleon\'s format list yet.'
                      : '${cat.name} - ${cat.category.label} - Fyleon: ${cat.level.label} (${cat.level.code})${cat.note.isEmpty ? '' : '\n${cat.note}'}',
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
                ),
                if (widget.reason != null) ...[const SizedBox(height: 8), Text(widget.reason!, style: TextStyle(color: scheme.onSurfaceVariant))],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => NativeBridge.instance.openWith(item.path),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Open with another app'),
                    ),
                    // blueprint 4.2 "open-time prompt": a pack may add a real viewer for this format
                    if (cat?.pack != null)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(fadeSlideRoute(FormatPacksScreen(initialQuery: '.${item.ext}'))),
                        icon: const Icon(Icons.extension_rounded),
                        label: const Text('Format Packs'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text('OPEN AS', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in openAs)
                ActionChip(
                  avatar: Icon(o.$3, size: 18),
                  label: Text(o.$1),
                  onPressed: () => Navigator.of(context).push(fadeSlideRoute(viewerById(o.$2, item))),
                ),
            ],
          ),
        ),
        if (h.facts.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text('INSIDE THE FILE', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 12)),
          ),
          for (final f in h.facts) row(f.$1, f.$2),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text('FILE', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
        row('Size', '${formatSize(item.size)} (${item.size} bytes)'),
        row('Modified', item.modified.toLocal().toString().split('.').first),
        row('Location', item.path),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text('CHECKSUMS', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 12)),
        ),
        if (_hash == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _hashing ? null : _calcHashes,
                icon: _hashing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.fingerprint_rounded),
                label: Text(_hashing ? 'Calculating...' : 'Calculate MD5 / SHA-1 / SHA-256'),
              ),
            ),
          )
        else
          for (final (i, name) in const ['MD5', 'SHA-1', 'SHA-256'].indexed)
            ListTile(
              dense: true,
              title: Text(name, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
              subtitle: Text(_hash![i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
              trailing: IconButton(icon: const Icon(Icons.copy_rounded), onPressed: () => _copy(_hash![i])),
            ),
      ],
    );
  }

  Widget _hexView() {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _moreHex();
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        itemCount: _hex.length + 1,
        itemBuilder: (context, i) {
          if (i == _hex.length) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: Text(_hexOffset >= item.size ? 'End of file' : (_hexLoading ? 'Loading...' : ''), style: const TextStyle(fontSize: 12)),
              ),
            );
          }
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_hex[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4)),
          );
        },
      ),
    );
  }

  Widget _stringsView(_Head h) {
    if (h.strings.isEmpty) return const FormatMessage(icon: Icons.text_fields_rounded, text: 'No readable text found at the start of this file.');
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: h.strings.length,
      itemBuilder: (context, i) => SelectableText(h.strings[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5)),
    );
  }
}
