import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../files/data/file_ops.dart';
import 'gallery_actions.dart';
import 'gallery_tools.dart';

const _bgColors = <int>[0xFFFFFFFF, 0xFF111111, 0xFFF3E8D8, 0xFFDBEAFE, 0xFFFCE7F3, 0xFFDCFCE7];

/// Collage maker: 2 to 9 pictures, layouts, spacing, background. Saves a JPEG in Pictures/Fyleon Collages.
class CollageScreen extends StatefulWidget {
  const CollageScreen({super.key, required this.paths});

  final List<String> paths;

  @override
  State<CollageScreen> createState() => _CollageScreenState();
}

class _CollageScreenState extends State<CollageScreen> {
  late final List<CollageLayout> _layouts = collageLayoutsFor(widget.paths.length);
  int _layout = 0;
  double _spacing = 12;
  int _bg = _bgColors.first;
  Uint8List? _preview;
  bool _saving = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  Future<void> _render() async {
    final gen = ++_gen;
    final out = await compute(composeCollage, CollageJob(paths: widget.paths, cells: _layouts[_layout].cells, width: 720, height: 720, spacing: (_spacing * 720 / 2048).round(), background: _bg, quality: 80));
    if (!mounted || gen != _gen) return;
    setState(() => _preview = out);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final bytes = await compute(composeCollage, CollageJob(paths: widget.paths, cells: _layouts[_layout].cells, width: 2048, height: 2048, spacing: _spacing.round(), background: _bg, quality: 92));
      if (bytes == null) throw const FileOpException('The collage could not be made.');
      final dir = p.join(picturesRoot(), 'Fyleon Collages');
      await Directory(dir).create(recursive: true);
      final t = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final target = uniquePath(dir, 'collage_${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}.jpg');
      await File(target).writeAsBytes(bytes, flush: true);
      await NativeBridge.instance.scanFiles([target]);
      galleryDirty.value++;
      messenger.showSnackBar(SnackBar(content: Text('Saved: Pictures/Fyleon Collages/${p.basename(target)}')));
      navigator.pop(true);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e).message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Collage'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: (_preview == null || _saving) ? null : _save,
              child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Center(
                child: _preview == null ? const CircularProgressIndicator() : AspectRatio(aspectRatio: 1, child: Image.memory(_preview!, fit: BoxFit.contain, gaplessPlayback: true)),
              ),
            ),
          ),
          BottomSafe(
            child: Container(
              color: scheme.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (var i = 0; i < _layouts.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(_layouts[i].name),
                              selected: _layout == i,
                              onSelected: (_) {
                                setState(() => _layout = i);
                                _render();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      const Text('Space', style: TextStyle(fontSize: 12.5)),
                      Expanded(child: Slider(value: _spacing, min: 0, max: 60, onChanged: (v) => setState(() => _spacing = v), onChangeEnd: (_) => _render())),
                    ],
                  ),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final c in _bgColors)
                          GestureDetector(
                            onTap: () {
                              setState(() => _bg = c);
                              _render();
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                              decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: _bg == c ? scheme.primary : Colors.white30, width: _bg == c ? 3 : 1)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
