import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/native/native_bridge.dart';
import '../../core/storage/prefs.dart';
import '../../core/utils/list_utils.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/empty_state.dart';
import '../files/domain/file_item.dart';
import 'm3u_logic.dart';
import 'music_logic.dart';
import 'music_player_screen.dart';
import 'music_prefs.dart';
import 'playlist_logic.dart';

/// Session 31: the playlists of the owner (saved on this phone only).
class PlaylistsNotifier extends Notifier<PlaylistStore> {
  static const _key = 'music_playlists_v1';

  @override
  PlaylistStore build() => PlaylistStore.decode(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> _set(PlaylistStore s) {
    state = s;
    return ref.read(sharedPrefsProvider).setString(_key, s.encode());
  }

  Future<String?> create(String name) async {
    final err = state.validateName(name);
    if (err != null) return err;
    await _set(state.create(name, DateTime.now().millisecondsSinceEpoch));
    return null;
  }

  Future<String?> rename(String id, String name) async {
    final err = state.validateName(name, exceptId: id);
    if (err != null) return err;
    await _set(state.rename(id, name));
    return null;
  }

  Future<void> delete(String id) => _set(state.delete(id));

  /// Returns how many songs were new.
  Future<int> add(String id, Iterable<String> paths) async {
    final r = state.addPaths(id, paths);
    if (r.added > 0) await _set(r.store);
    return r.added;
  }

  Future<void> removePath(String id, String path) => _set(state.removePath(id, path));

  Future<void> setPaths(String id, List<String> paths) => _set(state.setPaths(id, paths));
}

final playlistsProvider = NotifierProvider<PlaylistsNotifier, PlaylistStore>(PlaylistsNotifier.new);

/// Asks for a name; returns the typed name or null.
Future<String?> askPlaylistName(BuildContext context, PlaylistStore store, {String initial = '', String? exceptId, String title = 'New playlist', String ok = 'Create'}) {
  final c = TextEditingController(text: initial);
  String? error;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: maxPlaylistNameLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Playlist name', errorText: error),
          onSubmitted: (_) {},
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final e = store.validateName(c.text, exceptId: exceptId);
              if (e != null) {
                setState(() => error = e);
              } else {
                Navigator.pop(ctx, c.text.trim());
              }
            },
            child: Text(ok),
          ),
        ],
      ),
    ),
  );
}

/// Bottom sheet: choose a playlist (or make a new one) and add [paths] to it.
Future<void> showAddToPlaylist(BuildContext context, WidgetRef ref, List<String> paths) async {
  final messenger = ScaffoldMessenger.of(context);
  final notifier = ref.read(playlistsProvider.notifier);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final store = ref.watch(playlistsProvider);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Add ${paths.length} song${paths.length == 1 ? '' : 's'} to', style: Theme.of(ctx).textTheme.titleMedium)),
                ListTile(leading: const Icon(Icons.add_rounded), title: const Text('New playlist...'), onTap: () => Navigator.pop(ctx, '__new__')),
                for (final l in store.lists)
                  ListTile(leading: const Icon(Icons.queue_music_rounded), title: Text(l.name), subtitle: Text(playlistCountLabel(l.paths.length)), onTap: () => Navigator.pop(ctx, l.id)),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  var id = choice;
  if (choice == '__new__') {
    final name = await askPlaylistName(context, ref.read(playlistsProvider), initial: suggestPlaylistName(paths));
    if (name == null) return;
    final err = await notifier.create(name);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    id = ref.read(playlistsProvider).lists.last.id;
  }
  final added = await notifier.add(id, paths);
  final name = ref.read(playlistsProvider).byId(id)?.name ?? 'playlist';
  messenger.showSnackBar(SnackBar(content: Text(added == 0 ? 'Already in "$name".' : 'Added $added to "$name".')));
}

/// The "Playlists" tab of the music library.
class PlaylistsTab extends ConsumerWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(playlistsProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: scheme.primaryContainer, child: Icon(Icons.add_rounded, color: scheme.primary)),
          title: const Text('New playlist', style: TextStyle(fontWeight: FontWeight.w700)),
          onTap: () async {
            final name = await askPlaylistName(context, store);
            if (name == null || !context.mounted) return;
            final err = await ref.read(playlistsProvider.notifier).create(name);
            if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
          },
        ),
        ListTile(
          leading: CircleAvatar(backgroundColor: scheme.secondaryContainer, child: Icon(Icons.file_open_rounded, color: scheme.onSecondaryContainer)),
          title: const Text('Import an M3U playlist file'),
          subtitle: const Text('Songs that are not on this phone are skipped'),
          onTap: () => _import(context, ref),
        ),
        if (store.lists.isEmpty)
          const SizedBox(height: 280, child: EmptyState(icon: Icons.queue_music_rounded, title: 'No playlists yet', message: 'Make one here, or select songs in All and choose "Add to playlist".'))
        else
          for (final l in store.lists)
            ListTile(
              leading: CircleAvatar(backgroundColor: scheme.secondaryContainer, child: Icon(Icons.queue_music_rounded, color: scheme.onSecondaryContainer)),
              title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(playlistCountLabel(l.paths.length)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(fadeSlideRoute(PlaylistScreen(id: l.id))),
            ),
      ],
    );
  }
}

/// Picks an .m3u / .m3u8 file and makes a playlist of the songs that exist on this phone.
Future<void> _import(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  PlatformFile? picked;
  try {
    picked = await FilePicker.pickFile();
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not open the file picker.')));
    return;
  }
  final path = picked?.path;
  if (path == null) return;
  final ext = p.extension(path).toLowerCase();
  if (ext != '.m3u' && ext != '.m3u8') {
    messenger.showSnackBar(const SnackBar(content: Text('Choose a playlist file ending in .m3u or .m3u8')));
    return;
  }
  try {
    final text = const Utf8Decoder(allowMalformed: true).convert(File(path).readAsBytesSync());
    final r = parseM3u(text, p.dirname(path));
    final existing = [for (final x in r.paths) if (songExists(x)) x];
    final missing = r.paths.length - existing.length + r.skipped;
    if (existing.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('None of the songs in this file were found on this phone.')));
      return;
    }
    final store = ref.read(playlistsProvider);
    final name = uniquePlaylistName(r.name ?? p.basenameWithoutExtension(path), store);
    final notifier = ref.read(playlistsProvider.notifier);
    final err = await notifier.create(name);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    final id = ref.read(playlistsProvider).lists.last.id;
    final added = await notifier.add(id, existing);
    messenger.showSnackBar(SnackBar(content: Text('Imported "$name": $added song${added == 1 ? '' : 's'}${missing > 0 ? ' ($missing not found)' : ''}.')));
  } catch (e) {
    messenger.showSnackBar(const SnackBar(content: Text('This playlist file could not be read.')));
  }
}

/// Writes the playlist as an .m3u file and opens the share sheet.
Future<void> _export(BuildContext context, Playlist list) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final dir = await getTemporaryDirectory();
    final f = File(p.join(dir.path, '${safeFileName(list.name)}.m3u'));
    await f.writeAsString(buildM3u(list.name, [for (final x in list.paths) if (songExists(x)) x]), flush: true);
    final ok = await NativeBridge.instance.shareFiles([f.path]);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Sharing is not available here.')));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not write the playlist file.')));
  }
}

/// One playlist: play, shuffle, reorder, remove songs, rename, delete.
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.id});

  final String id;

  void _play(BuildContext context, List<FileItem> items, int index, {bool shuffle = false}) {
    if (items.isEmpty) return;
    Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: items, index: index, shuffle: shuffle)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(playlistsProvider);
    final list = store.byId(id);
    final scheme = Theme.of(context).colorScheme;
    if (list == null) return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.queue_music_rounded, title: 'This playlist is gone'));
    final notifier = ref.read(playlistsProvider.notifier);
    // only songs whose file still exists can be played; missing ones are shown greyed so the owner can remove them
    final entries = [for (final path in list.paths) (path: path, item: FileItem.tryFromPath(path))];
    final playable = [for (final e in entries) if (e.item != null) e.item!];
    return Scaffold(
      appBar: AppBar(
        title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Shuffle', icon: const Icon(Icons.shuffle_rounded), onPressed: playable.isEmpty ? null : () => _play(context, playable, 0, shuffle: true)),
          PopupMenuButton<int>(
            onSelected: (v) async {
              if (v == 0) {
                final name = await askPlaylistName(context, store, initial: list.name, exceptId: id, title: 'Rename playlist', ok: 'Rename');
                if (name != null) await notifier.rename(id, name);
              } else if (v == 2) {
                await _export(context, list);
              } else if (v == 1) {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete this playlist?'),
                    content: const Text('Only the playlist is deleted. The songs stay on your phone.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                    ],
                  ),
                );
                if (ok == true) {
                  await notifier.delete(id);
                  if (context.mounted) Navigator.of(context).pop();
                }
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('Rename')), PopupMenuItem(value: 2, child: Text('Share as M3U file')), PopupMenuItem(value: 1, child: Text('Delete playlist'))],
          ),
        ],
      ),
      body: entries.isEmpty
          ? const EmptyState(icon: Icons.queue_music_rounded, title: 'Empty playlist', message: 'In the library, select songs and choose "Add to playlist".')
          : ReorderableListView.builder(
              itemCount: entries.length,
              onReorder: (a, b) => notifier.setPaths(id, reordered(list.paths, a, b)),
              itemBuilder: (context, i) {
                final e = entries[i];
                final item = e.item;
                return Dismissible(
                  key: ValueKey('${e.path}#$i'),
                  direction: DismissDirection.endToStart,
                  background: Container(color: scheme.errorContainer, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: Icon(Icons.delete_outline_rounded, color: scheme.onErrorContainer)),
                  onDismissed: (_) => notifier.removePath(id, e.path),
                  child: ListTile(
                    leading: CircleAvatar(radius: 16, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                    title: Text(titleFromFileName(p.basename(e.path)), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: item == null ? scheme.onSurfaceVariant : null)),
                    subtitle: Text(item == null ? 'File not found - swipe to remove' : p.basename(p.dirname(e.path))),
                    trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                    onTap: item == null ? null : () => _play(context, playable, playable.indexWhere((x) => x.path == item.path)),
                  ),
                );
              },
            ),
    );
  }
}
