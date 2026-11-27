import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../../core/utils/archive_utils.dart';
import '../../files/domain/file_item.dart';
import '../../video/subtitle_parser.dart';
import '../format_scaffold.dart';
import '../parsers/cert_parser.dart';
import '../parsers/font_parser.dart';

// ------------------------------------------------------------------ fonts

class _FontData {
  const _FontData(this.bytes, this.info);

  final Uint8List bytes;
  final FontInfo info;
}

Future<_FontData> _font(String path) async {
  final b = await File(path).readAsBytes();
  return _FontData(b, parseFont(b));
}

/// TTF / OTF: name, style, version, maker, licence, glyph count, and the font itself in a type-anything preview.
class FontScreen extends StatefulWidget {
  const FontScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<FontScreen> createState() => _FontScreenState();
}

class _FontScreenState extends State<FontScreen> {
  String? _family;
  String _sample = 'The quick brown fox jumps over the lazy dog 0123456789\nક ખ ગ ઘ  अ आ इ ई';
  double _size = 28;

  Future<_FontData> _load() async {
    final d = await compute(_font, widget.item.path);
    // register the font under a unique name so Text can use it
    final family = 'fyleon_preview_${widget.item.path.hashCode}';
    try {
      final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(d.bytes)));
      await loader.load();
      _family = family;
    } catch (_) {}
    return d;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: widget.item,
      body: FormatLoader<_FontData>(
        load: _load,
        errorText: 'This font file could not be read.',
        builder: (context, d) {
          final i = d.info;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(i.fullName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('${i.glyphs} glyphs${i.version == null ? '' : '  -  ${i.version}'}', style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: _sample,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(labelText: 'Type to try the font', border: OutlineInputBorder()),
                onChanged: (v) => setState(() => _sample = v),
              ),
              Slider(value: _size, min: 10, max: 96, label: '${_size.round()}', divisions: 86, onChanged: (v) => setState(() => _size = v)),
              if (_family == null)
                Text('The phone could not load this font for the preview.', style: TextStyle(color: scheme.error))
              else ...[
                for (final s in [_size, 14.0, 20.0, 40.0])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(_sample, style: TextStyle(fontFamily: _family, fontSize: s)),
                  ),
                const SizedBox(height: 8),
                Text('ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz\n0123456789 !@#\$%&*()[]{}?', style: TextStyle(fontFamily: _family, fontSize: 22)),
              ],
              const Divider(height: 32),
              for (final e in fontNameLabels.entries)
                if (i.names[e.key] != null && i.names[e.key]!.isNotEmpty)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.value, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                    subtitle: SelectableText(i.names[e.key]!),
                  ),
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Tables'), subtitle: Text(i.tables.join(' '))),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ certificates

Future<List<CertInfo>> _certs(String path) async => parseCertFile(await File(path).readAsBytes());

class CertScreen extends StatelessWidget {
  const CertScreen({super.key, required this.item});

  final FileItem item;

  String _d(DateTime? d) => d == null ? '-' : d.toLocal().toString().split('.').first;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: item,
      body: FormatLoader<List<CertInfo>>(
        load: () => compute(_certs, item.path),
        builder: (context, certs) {
          if (certs.isEmpty) return const FormatMessage(icon: Icons.verified_user_outlined, text: 'No certificate found in this file.');
          final now = DateTime.now();
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
            children: [
              for (final c in certs)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(c.subject.isEmpty ? Icons.key_rounded : (c.expired(now) ? Icons.gpp_bad_rounded : Icons.verified_rounded),
                                color: c.subject.isEmpty ? scheme.onSurfaceVariant : (c.expired(now) ? scheme.error : const Color(0xFF1F9D55))),
                            const SizedBox(width: 8),
                            Expanded(child: Text(c.kind, style: const TextStyle(fontWeight: FontWeight.w800))),
                          ],
                        ),
                        if (c.subject.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final r in [
                            ('Issued to', c.subject),
                            if (c.issuer.isNotEmpty) ('Issued by', c.selfSigned ? '${c.issuer} (self-signed)' : c.issuer),
                            if (c.notBefore != null) ('Valid from', _d(c.notBefore)),
                            if (c.notAfter != null) ('Valid until', '${_d(c.notAfter)}${c.expired(now) ? '  (EXPIRED)' : ''}'),
                            ('Key', '${c.keyType}${c.keyBits == null ? '' : ' ${c.keyBits} bit'}'),
                            if (c.signature.isNotEmpty) ('Signature', c.signature),
                            if (c.altNames.isNotEmpty) ('Also valid for', c.altNames.join(', ')),
                            if (c.isCa) ('Authority', 'Can sign other certificates (CA)'),
                            if (c.serial.isNotEmpty) ('Serial', c.serial),
                            if (c.sha1Fp.isNotEmpty) ('SHA-1 fingerprint', c.sha1Fp),
                            if (c.sha256Fp.isNotEmpty) ('SHA-256 fingerprint', c.sha256Fp),
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.$1, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                                  SelectableText(r.$2, style: const TextStyle(fontSize: 13.5)),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ subtitles

Future<List<SubCue>> _subs(String path) async {
  final bytes = await File(path).readAsBytes();
  return parseSubtitles(decodeSubtitleBytes(bytes), ext: path.split('.').last.toLowerCase());
}

String _clock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60, ms = d.inMilliseconds % 1000;
  return '${h > 0 ? '$h:' : ''}${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${(ms ~/ 100)}';
}

/// SRT / VTT / ASS: timed list with search; long-press copies a line.
class SubtitleListScreen extends StatefulWidget {
  const SubtitleListScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<SubtitleListScreen> createState() => _SubtitleListScreenState();
}

class _SubtitleListScreenState extends State<SubtitleListScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: widget.item,
      body: FormatLoader<List<SubCue>>(
        load: () => compute(_subs, widget.item.path),
        builder: (context, all) {
          if (all.isEmpty) return const FormatMessage(icon: Icons.subtitles_off_rounded, text: 'No subtitle lines found (MicroDVD .sub, SAMI and TTML are shown with "Text").');
          final list = _q.isEmpty ? all : all.where((c) => c.text.toLowerCase().contains(_q.toLowerCase())).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search_rounded), hintText: 'Search ${all.length} lines - length ${_clock(all.last.end)}', border: const OutlineInputBorder()),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    return ListTile(
                      dense: true,
                      leading: Text(_clock(c.start), style: TextStyle(fontFamily: 'monospace', color: scheme.primary, fontSize: 12.5)),
                      title: Text(c.text),
                      onLongPress: () {
                        Clipboard.setData(ClipboardData(text: c.text));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied'), duration: Duration(seconds: 1)));
                      },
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

// ------------------------------------------------------------------ pictures decoded in Dart (TIFF, TGA, PSD, PNM, EXR...)

Future<Uint8List> _decodeToPng(String path) async {
  final bytes = await File(path).readAsBytes();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('This picture format could not be decoded.');
  var im = decoded;
  // keep memory in check on phones: at most 4096 px on the long side
  final long = im.width > im.height ? im.width : im.height;
  if (long > 4096) im = img.copyResize(im, width: im.width >= im.height ? 4096 : null, height: im.height > im.width ? 4096 : null);
  return Uint8List.fromList(img.encodePng(im, level: 1));
}

class DecodedImageScreen extends StatelessWidget {
  const DecodedImageScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: item,
      banner: false,
      body: FormatLoader<Uint8List>(
        load: () => compute(_decodeToPng, item.path),
        errorText: 'This picture could not be decoded (some PSD / EXR / TIFF variants are not supported yet).',
        builder: (context, png) => ColoredBox(
          color: Colors.black,
          child: InteractiveViewer(maxScale: 12, child: Center(child: Image.memory(png, gaplessPlayback: true))),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ comics (CBZ / CBT)

class _Comic {
  const _Comic(this.pages);

  final List<Uint8List> pages;
}

int _natural(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final y = re.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final nx = int.tryParse(x[i]), ny = int.tryParse(y[i]);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

Future<_Comic> _comic(String path) async {
  final bytes = await File(path).readAsBytes();
  final Archive a = path.toLowerCase().endsWith('.cbt') ? TarDecoder().decodeBytes(bytes) : ZipDecoder().decodeBytes(bytes);
  final files = a.files.where((f) => f.isFile && RegExp(r'\.(jpe?g|png|gif|webp|bmp)$', caseSensitive: false).hasMatch(f.name) && !f.name.contains('__MACOSX')).toList()
    ..sort((x, y) => _natural(x.name, y.name));
  return _Comic([for (final f in files) Uint8List.fromList(archiveFileBytes(f))]);
}

/// Comic book reader: swipe pages, pinch / double-tap zoom, page counter.
class ComicScreen extends StatefulWidget {
  const ComicScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<ComicScreen> createState() => _ComicScreenState();
}

class _ComicScreenState extends State<ComicScreen> {
  int _page = 0;
  bool _zoomed = false;

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: widget.item,
      banner: false,
      body: FormatLoader<_Comic>(
        load: () => compute(_comic, widget.item.path),
        builder: (context, c) {
          if (c.pages.isEmpty) return const FormatMessage(icon: Icons.photo_library_outlined, text: 'No pictures inside this comic.');
          return ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                  itemCount: c.pages.length,
                  onPageChanged: (p) => setState(() => _page = p),
                  itemBuilder: (context, i) => InteractiveViewer(
                    maxScale: 6,
                    onInteractionUpdate: (d) {
                      final z = d.scale > 1.01;
                      if (z != _zoomed) setState(() => _zoomed = z);
                    },
                    onInteractionEnd: (_) => setState(() => _zoomed = false),
                    child: Center(child: Image.memory(c.pages[i], fit: BoxFit.contain, gaplessPlayback: true)),
                  ),
                ),
                Positioned(
                  bottom: 16,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                      child: Text('${_page + 1} / ${c.pages.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
