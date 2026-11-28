import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/format.dart';
import '../../shared/widgets/empty_state.dart';
import '../files/application/collections_providers.dart';
import '../files/data/trash_service.dart';
import '../files/domain/file_item.dart';
import 'gallery_tools.dart';

/// Finds pictures that are exactly the same file (same size and same SHA-256). Nothing is removed
/// without the owner's tap; "Move to Trash" keeps them restorable for 30 days.
class DuplicatesScreen extends ConsumerStatefulWidget {
  const DuplicatesScreen({super.key, required this.items});

  final List<FileItem> items;

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  List<List<String>>? _groups;
  final Set<String> _marked = {};
  late final Map<String, FileItem> _byPath = {for (final f in widget.items) f.path: f};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _groups = null;
      _marked.clear();
    });
    final groups = await compute(findDuplicateGroups, [for (final f in widget.items) DupInput(f.path, f.size)]);
    if (!mounted) return;
    setState(() => _groups = groups);
  }

  void _suggest() {
    final groups = _groups ?? const [];
    setState(() {
      _marked
        ..clear()
        ..addAll(suggestDuplicatesToRemove(groups, (path) => _byPath[path]?.modified ?? DateTime.now()));
    });
  }

  Future<void> _trash() async {
    final paths = _marked.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: Text('Move ${paths.length} to Trash?'),
        content: const Text('At least one copy of every picture stays. You can restore from the Trash within 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Move to Trash')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    var moved = 0;
    for (final path in paths) {
      try {
        await moveToTrash(path);
        moved++;
      } catch (_) {}
    }
    ref.invalidate(storageScanProvider);
    galleryDirty.value++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$moved moved to Trash')));
    setState(() => _busy = false);
    _scan();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _groups;
    final freed = _marked.fold<int>(0, (sum, path) => sum + (_byPath[path]?.size ?? 0));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Duplicate pictures'),
        actions: [if (groups != null && groups.isNotEmpty) TextButton(onPressed: _suggest, child: const Text('Auto-select'))],
      ),
      body: groups == null
          ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 14), Text('Comparing pictures...')]))
          : groups.isEmpty
              ? const EmptyState(icon: Icons.done_all_rounded, title: 'No duplicates found', message: 'Only pictures that are exactly the same file are shown.')
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: groups.length,
                  itemBuilder: (context, i) {
                    final g = groups[i];
                    return Card(
                      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${g.length} copies - ${formatSize(_byPath[g.first]?.size ?? 0)} each', style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            for (final path in g)
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                value: _marked.contains(path),
                                onChanged: (v) => setState(() => v == true ? _marked.add(path) : _marked.remove(path)),
                                secondary: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(width: 52, height: 52, child: Image.file(File(path), fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (c, e, s) => const Icon(Icons.broken_image_outlined))),
                                ),
                                title: Text(p.basename(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(p.dirname(path), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
      bottomNavigationBar: _marked.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                  onPressed: _busy ? null : _trash,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text('Move ${_marked.length} to Trash (${formatSize(freed)})'),
                ),
              ),
            ),
    );
  }
}
