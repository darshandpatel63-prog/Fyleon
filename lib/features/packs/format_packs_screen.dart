import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/native/native_bridge.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../formats/format_catalog.dart';
import 'pack_manager.dart';
import 'pack_models.dart';

enum _Filter { all, mine, available, updates, builtIn }

/// Settings > Format Packs (FORMATS_BLUEPRINT.md section 4): every format family, what is built in, and the packs that
/// can be downloaded or deleted. No ads on this page and no ad is ever needed for a pack.
class FormatPacksScreen extends ConsumerStatefulWidget {
  const FormatPacksScreen({super.key, this.initialQuery = ''});

  /// e.g. ".dwg" when opened from the Inspector of a file whose pack is missing.
  final String initialQuery;

  @override
  ConsumerState<FormatPacksScreen> createState() => _FormatPacksScreenState();
}

class _FormatPacksScreenState extends ConsumerState<FormatPacksScreen> {
  late final _search = TextEditingController(text: widget.initialQuery);
  _Filter _filter = _Filter.all;
  FormatCategory? _cat;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(packsProvider.notifier).refresh());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _q => _search.text.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');

  bool _matchFamily(FormatInfo f) {
    if (_cat != null && f.category != _cat) return false;
    final q = _q;
    if (q.isEmpty) return true;
    return f.name.toLowerCase().contains(q) || f.category.label.toLowerCase().contains(q) || f.extensions.any((e) => e.startsWith(q)) || (f.pack?.contains(q) ?? false);
  }

  bool _matchPack(PackEntry e) {
    if (_cat != null && e.category != _cat!.name) return false;
    final q = _q;
    if (q.isEmpty) return true;
    return e.name.toLowerCase().contains(q) || e.id.contains(q) || e.formats.any((x) => x.startsWith(q)) || e.tags.any((t) => t.contains(q));
  }

  Future<void> _download(PackEntry e) async {
    final ctrl = ref.read(packsProvider.notifier);
    final st = ref.read(packsProvider);
    if (st.wifiOnly && !await NativeBridge.instance.isWifi()) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Not on Wi-Fi'),
          content: Text('"${e.name}" is ${packSize(e.sizeBytes)}. Download it with mobile data?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Wait for Wi-Fi')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Download now')),
          ],
        ),
      );
      if (go != true) return;
    }
    final free = await NativeBridge.instance.storageInfo('/data');
    if (free != null && free.free < e.sizeBytes * 3) {
      _snack('Not enough free space for this pack.');
      return;
    }
    try {
      await ctrl.install(e);
      _snack('${e.name} is ready.');
    } on PackCancelled {
      _snack('Paused. Tap Download again to continue.');
    } on FormatException catch (x) {
      _snack(x.message);
    } catch (x) {
      _snack('Download stopped ($x). Tap Download to continue.');
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _confirmDelete(String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text('Only the pack is removed. Your own files stay where they are. You can download it again any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await ref.read(packsProvider.notifier).delete(id);
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(packsProvider);
    final scheme = Theme.of(context).colorScheme;
    final packs = st.index?.packs ?? const <PackEntry>[];
    final families = allFormats.where(_matchFamily).toList();
    final builtIn = families.where((f) => f.level != ReadLevel.inspect).toList();
    final planned = families.where((f) => f.level == ReadLevel.inspect).toList();
    final shownPacks = packs.where(_matchPack).where((e) {
      final s = packStatus(e, st.installed[e.id]);
      return switch (_filter) {
        _Filter.all => true,
        _Filter.mine => s == PackStatus.installed || s == PackStatus.update,
        _Filter.available => s == PackStatus.available,
        _Filter.updates => s == PackStatus.update,
        _Filter.builtIn => false,
      };
    }).toList();
    final showBuiltIn = _filter == _Filter.all || _filter == _Filter.mine || _filter == _Filter.builtIn;
    final showPlanned = _filter == _Filter.all || _filter == _Filter.available;
    final usable = allFormats.where((f) => f.level != ReadLevel.inspect).fold<int>(0, (a, f) => a + f.extensions.length) +
        packs.where((e) => st.installed.containsKey(e.id)).fold<int>(0, (a, e) => a + e.formats.length);
    final more = packs.where((e) => !st.installed.containsKey(e.id)).fold<int>(0, (a, e) => a + e.formats.length);
    final updates = packs.where((e) => packStatus(e, st.installed[e.id]) == PackStatus.update).length;

    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Text(t, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: 0.6)),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Format Packs'),
        actions: [IconButton(tooltip: 'Check again', icon: const Icon(Icons.refresh_rounded), onPressed: () => ref.read(packsProvider.notifier).refresh())],
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: bottomInset(context) + 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded), hintText: 'Format, extension (.dwg), pack...', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: [
                for (final f in _Filter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(switch (f) {
                        _Filter.all => 'All',
                        _Filter.mine => 'My formats',
                        _Filter.available => 'Available',
                        _Filter.updates => updates > 0 ? 'Updates ($updates)' : 'Updates',
                        _Filter.builtIn => 'Built in',
                      }),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: [
                for (final c in FormatCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(label: Text(c.label), selected: _cat == c, onSelected: (v) => setState(() => _cat = v ? c : null)),
                  ),
              ],
            ),
          ),
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.inventory_2_rounded),
                  title: Text('$usable formats usable now${more > 0 ? ', $more more available' : ''}'),
                  subtitle: Text('Storage used by packs: ${packSize(st.usedBytes)}'),
                  trailing: st.installed.isEmpty
                      ? null
                      : TextButton(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Delete all packs?'),
                                content: const Text('Your own files are not touched.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete all')),
                                ],
                              ),
                            );
                            if (ok == true) await ref.read(packsProvider.notifier).deleteAll();
                          },
                          child: const Text('Delete all'),
                        ),
                ),
                SwitchListTile(
                  dense: true,
                  title: const Text('Download only on Wi-Fi'),
                  value: st.wifiOnly,
                  onChanged: (v) => ref.read(packsProvider.notifier).setWifiOnly(v),
                ),
              ],
            ),
          ),
          if (st.loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (st.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(st.error!, style: TextStyle(color: scheme.error)),
            ),
          if (shownPacks.isNotEmpty) header('DOWNLOADABLE PACKS'),
          for (final e in shownPacks) _packTile(e, st),
          if (showBuiltIn && builtIn.isNotEmpty) header('BUILT IN (${builtIn.length})'),
          if (showBuiltIn)
            for (final f in builtIn)
              ListTile(
                leading: const Icon(Icons.lock_rounded, size: 20),
                title: Text(f.name),
                subtitle: Text('${f.extensions.take(14).map((x) => x.toUpperCase()).join(' ')}${f.extensions.length > 14 ? ' ...' : ''}\n${f.level.label}${f.note.isEmpty ? '' : ' - ${f.note}'}',
                    style: const TextStyle(fontSize: 12.5)),
                isThreeLine: true,
                trailing: Text('BUILT IN', style: TextStyle(color: scheme.primary, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
          if (showPlanned && planned.isNotEmpty) header('INSPECT ONLY FOR NOW (${planned.length})'),
          if (showPlanned)
            for (final f in planned)
              ListTile(
                leading: const Icon(Icons.manage_search_rounded, size: 20),
                title: Text(f.name),
                subtitle: Text(
                  '${f.extensions.take(14).map((x) => x.toUpperCase()).join(' ')}${f.extensions.length > 14 ? ' ...' : ''}\n'
                  '${packs.any((e) => e.id == f.pack) ? 'Pack ready above' : (f.pack != null ? 'Pack "${f.pack}" planned' : 'Type, facts, hex, checksums, Open with')}',
                  style: const TextStyle(fontSize: 12.5),
                ),
                isThreeLine: true,
              ),
        ],
      ),
    );
  }

  Widget _packTile(PackEntry e, PacksState st) {
    final scheme = Theme.of(context).colorScheme;
    final inst = st.installed[e.id];
    final status = packStatus(e, inst);
    final prog = st.progress[e.id];
    Widget action;
    if (prog != null) {
      action = Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 26, height: 26, child: CircularProgressIndicator(value: prog > 0 ? prog : null, strokeWidth: 3)),
        IconButton(tooltip: 'Pause', icon: const Icon(Icons.pause_rounded), onPressed: () => ref.read(packsProvider.notifier).cancel(e.id)),
      ]);
    } else {
      action = switch (status) {
        PackStatus.available => FilledButton.tonal(onPressed: () => _download(e), child: const Text('Get')),
        PackStatus.update => FilledButton(onPressed: () => _download(e), child: const Text('Update')),
        PackStatus.installed => OutlinedButton(onPressed: () => _confirmDelete(e.id, e.name), child: const Text('Delete')),
        PackStatus.disabled => Text('Switched off', style: TextStyle(color: scheme.error, fontSize: 12)),
      };
    }
    return ListTile(
      leading: Icon(status == PackStatus.installed ? Icons.check_circle_rounded : Icons.extension_rounded, color: status == PackStatus.installed ? const Color(0xFF1F9D55) : scheme.primary),
      title: Text(e.name),
      subtitle: Text(
        '${e.formats.take(12).map((x) => x.toUpperCase()).join(' ')}${e.formats.length > 12 ? ' ...' : ''}\n'
        '${packSize(e.sizeBytes)} - v${e.version}${inst != null ? ' - installed ${inst.installedAt.toLocal().toString().split(' ').first} (v${inst.version})' : ''}',
        style: const TextStyle(fontSize: 12.5),
      ),
      isThreeLine: true,
      trailing: action,
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                if (e.description.isNotEmpty) Text(e.description),
                const SizedBox(height: 8),
                Text('Formats: ${e.formats.map((x) => '.$x').join('  ')}'),
                Text('Kind: ${e.kind == PackKind.data ? 'data only (no code)' : 'sandboxed module (no files, no network)'}'),
                Text('Size: ${packSize(e.sizeBytes)} - version ${e.version}'),
                if (e.license.isNotEmpty) Text('License: ${e.license}'),
                const SizedBox(height: 8),
                Text('Checked before use: HTTPS, signed list, SHA-256 of the file, allowed file types only.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
