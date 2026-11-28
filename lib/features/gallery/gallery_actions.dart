import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../files/application/browse_controller.dart';
import '../files/application/collections_providers.dart';
import '../files/data/file_ops.dart';
import 'gallery_logic.dart';
import 'gallery_tools.dart';

/// Where new albums are created: Pictures/ of the first storage.
String picturesRoot() {
  final roots = storageRoots();
  final base = roots.isEmpty ? Directory.systemTemp.path : roots.first.path;
  return p.join(base, 'Pictures');
}

/// Lets the owner pick an existing album or type a name for a new one. Returns the folder path or null.
Future<String?> pickAlbumFolder(BuildContext context, List<PhotoAlbum> albums, {required String title}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _AlbumPicker(albums: albums, title: title),
  );
}

class _AlbumPicker extends StatefulWidget {
  const _AlbumPicker({required this.albums, required this.title});

  final List<PhotoAlbum> albums;
  final String title;

  @override
  State<_AlbumPicker> createState() => _AlbumPickerState();
}

class _AlbumPickerState extends State<_AlbumPicker> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final err = validateName(_name.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, p.join(picturesRoot(), _name.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(alignment: Alignment.centerLeft, child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _name,
                        decoration: InputDecoration(labelText: 'New album name', errorText: _error, isDense: true, border: const OutlineInputBorder()),
                        onSubmitted: (_) => _create(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: _create, child: const Text('Create')),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in widget.albums)
                      ListTile(
                        leading: const Icon(Icons.photo_album_outlined),
                        title: Text(a.name),
                        subtitle: Text('${a.count} photos'),
                        onTap: () => Navigator.pop(context, a.path),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Copy or move [paths] into [destDir] (created when it does not exist). Returns how many worked.
Future<int> copyOrMoveInto(WidgetRef ref, List<String> paths, String destDir, {required bool move}) async {
  await Directory(destDir).create(recursive: true);
  var done = 0;
  final created = <String>[];
  for (final path in paths) {
    try {
      if (move) {
        final target = await moveEntity(path, destDir);
        if (target != null) {
          created.add(target);
          await ref.read(favoritesProvider.notifier).rename(path, target);
          await ref.read(starredProvider.notifier).rename(path, target);
        }
      } else {
        created.add(await copyEntity(path, destDir));
      }
      done++;
    } catch (_) {}
  }
  if (created.isNotEmpty) await NativeBridge.instance.scanFiles(created);
  galleryDirty.value++;
  return done;
}

/// Dialog for "Rename". Returns the pattern or null.
Future<String?> askRenamePattern(BuildContext context, List<String> paths) {
  final controller = TextEditingController(text: paths.length > 1 ? 'Photo {n}' : p.basenameWithoutExtension(paths.first));
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final first = renameWithPattern(controller.text, original: paths.first, index: 0, total: paths.length);
        final second = paths.length > 1 ? renameWithPattern(controller.text, original: paths[1], index: 1, total: paths.length) : null;
        return AlertDialog(
          title: Text(paths.length > 1 ? 'Rename ${paths.length} pictures' : 'Rename'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(controller: controller, autofocus: true, onChanged: (_) => setState(() {})),
              if (paths.length > 1)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('{n} = number, {name} = old name. The file type stays the same.', style: TextStyle(fontSize: 12))),
              const SizedBox(height: 8),
              Text(first == null ? 'This name is not allowed.' : 'Example: $first${second == null ? '' : ',  $second'}', style: const TextStyle(fontSize: 12.5)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: first == null ? null : () => Navigator.pop(ctx, controller.text), child: const Text('Rename')),
          ],
        );
      },
    ),
  );
}

/// Renames all [paths] with [pattern]; keeps Favorites and Stars. Returns how many worked.
Future<int> renameMany(WidgetRef ref, List<String> paths, String pattern) async {
  var done = 0;
  final created = <String>[];
  for (var i = 0; i < paths.length; i++) {
    final name = renameWithPattern(pattern, original: paths[i], index: i, total: paths.length);
    if (name == null) continue;
    try {
      final dir = p.dirname(paths[i]);
      final target = p.equals(p.join(dir, name), paths[i]) ? paths[i] : uniquePath(dir, name);
      if (target == paths[i]) {
        done++;
        continue;
      }
      final newPath = await renameEntity(paths[i], p.basename(target));
      await ref.read(favoritesProvider.notifier).rename(paths[i], newPath);
      await ref.read(starredProvider.notifier).rename(paths[i], newPath);
      created.add(newPath);
      done++;
    } catch (_) {}
  }
  if (created.isNotEmpty) await NativeBridge.instance.scanFiles(created);
  galleryDirty.value++;
  return done;
}

/// Moves pictures into the PIN-protected Safe folder. Returns how many worked.
Future<int> moveToSafe(WidgetRef ref, List<String> paths) async {
  final safe = await ref.read(safeServiceProvider).directory();
  var done = 0;
  for (final path in paths) {
    try {
      await moveEntity(path, safe.path);
      await ref.read(favoritesProvider.notifier).remove(path);
      await ref.read(starredProvider.notifier).remove(path);
      done++;
    } catch (_) {}
  }
  galleryDirty.value++;
  return done;
}

// ---------------------------------------------------------------- batch convert sheet

/// Resize / compress / convert / watermark many pictures into copies (originals stay).
Future<void> showBatchSheet(BuildContext context, List<String> paths) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _BatchSheet(paths: paths),
  );
}

class _BatchSheet extends StatefulWidget {
  const _BatchSheet({required this.paths});

  final List<String> paths;

  @override
  State<_BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<_BatchSheet> {
  static const _sizes = [(0, 'Original'), (3840, '4K (3840)'), (2560, '2560'), (1920, 'Full HD (1920)'), (1280, '1280'), (1080, '1080'), (720, '720')];
  static const _qualities = [(70, 'Small'), (85, 'Balanced'), (93, 'High')];
  static const _formats = [(0, 'Keep'), (1, 'JPG'), (2, 'PNG')];

  int _size = 1920;
  int _quality = 85;
  int _format = 1;
  final _mark = TextEditingController();
  bool _running = false;
  bool _cancel = false;
  int _done = 0;
  int _failed = 0;

  @override
  void dispose() {
    _mark.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _cancel = false;
      _done = 0;
      _failed = 0;
    });
    final created = <String>[];
    for (final src in widget.paths) {
      if (_cancel || !mounted) break;
      final outDir = p.join(p.dirname(src), 'Fyleon Output');
      try {
        await Directory(outDir).create(recursive: true);
        final ext = batchExtension(p.basename(src), _format);
        final dst = uniquePath(outDir, '${p.basenameWithoutExtension(src)}${_size > 0 ? '_$_size' : ''}$ext');
        final ok = await compute(batchConvert, BatchJob(src: src, dst: dst, maxSide: _size, quality: _quality, format: _format, watermark: _mark.text));
        if (ok) {
          created.add(dst);
          _done++;
        } else {
          _failed++;
        }
      } catch (_) {
        _failed++;
      }
      if (mounted) setState(() {});
    }
    if (created.isNotEmpty) await NativeBridge.instance.scanFiles(created);
    galleryDirty.value++;
    if (!mounted) return;
    final msg = '$_done done${_failed > 0 ? ', $_failed failed' : ''}. Copies are in the "Fyleon Output" folder next to the originals.';
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _chips<T>(String title, List<(T, String)> items, T value, ValueChanged<T> on) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [for (final it in items) ChoiceChip(label: Text(it.$2), selected: value == it.$1, onSelected: _running ? null : (_) => on(it.$1))],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Resize / convert ${widget.paths.length} picture${widget.paths.length == 1 ? '' : 's'}', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Makes copies. Originals are not changed. Location and camera data are removed from the copies.', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 14),
            _chips<int>('Longest side (pixels)', _sizes, _size, (v) => setState(() => _size = v)),
            _chips<int>('Quality (JPG)', _qualities, _quality, (v) => setState(() => _quality = v)),
            _chips<int>('Format', _formats, _format, (v) => setState(() => _format = v)),
            TextField(
              controller: _mark,
              enabled: !_running,
              decoration: const InputDecoration(labelText: 'Watermark text (optional, letters and numbers only)', isDense: true, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 14),
            if (_running) ...[
              LinearProgressIndicator(value: widget.paths.isEmpty ? null : (_done + _failed) / widget.paths.length),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('${_done + _failed} of ${widget.paths.length}')),
                  TextButton(onPressed: () => setState(() => _cancel = true), child: const Text('Stop')),
                ],
              ),
            ] else
              SizedBox(width: double.infinity, child: FilledButton.icon(icon: const Icon(Icons.auto_fix_high_rounded), onPressed: _run, label: const Text('Start'))),
          ],
        ),
      ),
    );
  }
}
