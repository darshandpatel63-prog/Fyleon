import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../../shared/widgets/empty_state.dart';
import '../ads/banner_ad_widget.dart';
import '../ads/native_ad_tile.dart';
import '../files/application/collections_providers.dart';
import '../files/data/trash_service.dart';
import '../files/domain/file_category.dart';
import '../files/domain/file_item.dart';
import '../editor/audio_editor_screen.dart';
import '../editor/merge_screen.dart';
import '../recorder/recorder_screen.dart';
import '../viewer/audio_engine.dart';
import 'browse_logic.dart';
import 'browse_ui.dart';
import 'music_logic.dart';
import 'music_player_screen.dart';
import 'playlist_ui.dart';
import 'music_prefs.dart';

/// One row of the library list.
sealed class _Row {}

class _Header extends _Row {
  _Header(this.label, this.count);

  final String label;
  final int count;
}

class _SongRow extends _Row {
  _SongRow(this.song, this.queueIndex);

  final Song song;
  final int queueIndex;
}

class _AdRow extends _Row {}

/// Session 25: the music library. Tabs All / Folders / Recently played / Favorites, search, sort, Today / Yesterday /
/// exact-date groups with the time, multi-select (favorite, share, trash), a mini player and a banner.
/// Songs keep playing when the player screen is closed.
class MusicLibraryScreen extends ConsumerStatefulWidget {
  const MusicLibraryScreen({super.key});

  @override
  ConsumerState<MusicLibraryScreen> createState() => _MusicLibraryScreenState();
}

/// What the Browse tab shows.
enum _Browse { folders, albums, artists }

class _MusicLibraryScreenState extends ConsumerState<MusicLibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this)..addListener(() => setState(() {}));
  final _search = TextEditingController();
  bool _searching = false;
  MusicSort _sort = MusicSort.recentlyAdded;
  String? _folder;
  _Browse _browse = _Browse.folders;
  final Set<String> _selected = {};
  final Set<String> _gone = {};

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _toggle(String path) => setState(() {
        if (!_selected.add(path)) _selected.remove(path);
      });

  List<Song> _songs(List<FileItem> items, MusicStats stats, Map<String, int> dates) {
    return [
      for (final it in items)
        if (!_gone.contains(it.path))
          () {
            final t = MusicMetaCache.instance.tagsNow(it.path);
            return Song(it, title: t?.title, artist: t?.artist, album: t?.album, record: stats.of(it.path), storeAddedMs: dates[it.path], trackNo: parseTrackNumber(t?.track));
          }(),
    ];
  }

  void _open(List<Song> queue, int index) {
    Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: [for (final s in queue) s.item], index: index)));
  }

  Future<void> _favorite(List<Song> all) async {
    final favs = ref.read(favoritesProvider);
    final chosen = all.where((s) => _selected.contains(s.item.path)).toList();
    final allFav = chosen.isNotEmpty && chosen.every((s) => favs.contains(s.item.path));
    for (final s in chosen) {
      if (allFav == favs.contains(s.item.path)) await ref.read(favoritesProvider.notifier).toggle(s.item.path);
    }
    _toast(allFav ? 'Removed from Favorites' : 'Added to Favorites');
    setState(_selected.clear);
  }

  Future<void> _share() async {
    final ok = await NativeBridge.instance.shareFiles(_selected.toList());
    if (!ok) _toast('Sharing is not available here.');
  }

  Future<void> _delete() async {
    final paths = _selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: Text('Move ${paths.length} song${paths.length == 1 ? '' : 's'} to Trash?'),
        content: const Text('You can restore them from the Trash within 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Move to Trash')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    var moved = 0;
    for (final path in paths) {
      try {
        await moveToTrash(path);
        _gone.add(path);
        MusicMetaCache.instance.forget(path);
        await ref.read(musicStatsProvider.notifier).forget(path);
        moved++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(_selected.clear);
    _toast(moved == 0 ? 'Nothing could be moved.' : 'Moved $moved to Trash');
  }

  /// Merge the selected songs (order = the order in the list; the merge screen lets the owner drag them).
  void _merge(List<Song> all) {
    final items = [for (final s in all) if (_selected.contains(s.item.path)) s.item];
    if (items.length < 2) return;
    setState(_selected.clear);
    Navigator.of(context).push(fadeSlideRoute(MergeScreen(items: items)));
  }

  /// Pick a video and open the audio editor on it (the editor reads the sound track of any file).
  Future<void> _extractFromVideo() async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      _toast('Could not open the file picker.');
      return;
    }
    final path = picked?.path;
    if (path == null) return;
    final item = FileItem.tryFromPath(path);
    if (item == null) {
      _toast('File not found.');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).push(fadeSlideRoute(AudioEditorScreen(item: item)));
  }

  // ------------------------------------------------------------------ rows

  List<_Row> _rows(List<Song> songs, {required bool grouped, required RemoteSettings remote}) {
    final rows = <_Row>[];
    var adsUsed = 0;
    var sinceAd = 0;
    void addSong(Song s, int idx) {
      rows.add(_SongRow(s, idx));
      sinceAd++;
      if (remote.musicListNativeEnabled && remote.nativeEnabled && sinceAd >= remote.nativeEveryNItems && adsUsed < remote.nativeMaxPerList) {
        rows.add(_AdRow());
        adsUsed++;
        sinceAd = 0;
      }
    }

    if (grouped) {
      final now = DateTime.now();
      var i = 0;
      for (final g in groupSongsByDay(songs, now)) {
        rows.add(_Header(g.label, g.songs.length));
        for (final s in g.songs) {
          addSong(s, i++);
        }
      }
    } else {
      for (var i = 0; i < songs.length; i++) {
        addSong(songs[i], i);
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scan = ref.watch(storageScanProvider);
    final stats = ref.watch(musicStatsProvider);
    final favs = ref.watch(favoritesProvider);
    final remote = ref.watch(remoteSettingsProvider);
    ref.watch(tagIndexProvider); // rebuild while the tags of all songs are read in the background (Albums / Artists)
    final dates = ref.watch(mediaDatesProvider).valueOrNull ?? const <String, int>{};
    final all = _songs(scan.valueOrNull?.byCategory[FileCategory.audio] ?? const [], stats, dates);
    final selecting = _selected.isNotEmpty;

    return PopScope(
      canPop: !selecting && !_searching && _folder == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (selecting) {
            _selected.clear();
          } else if (_searching) {
            _searching = false;
            _search.clear();
          } else {
            _folder = null;
          }
        });
      },
      child: Scaffold(
        appBar: AppBar(
          leading: selecting ? IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_selected.clear)) : null,
          title: selecting
              ? Text('${_selected.length} selected')
              : _searching
                  ? TextField(
                      controller: _search,
                      autofocus: true,
                      decoration: const InputDecoration(hintText: 'Title, artist, album, file or folder', border: InputBorder.none),
                      onChanged: (_) => setState(() {}),
                    )
                  : Text(_folder == null ? 'Music' : p.basename(_folder!)),
          actions: [
            if (selecting) ...[
              IconButton(tooltip: 'Favorite', icon: const Icon(Icons.favorite_border_rounded), onPressed: () => _favorite(all)),
              IconButton(
                tooltip: 'Add to playlist',
                icon: const Icon(Icons.playlist_add_rounded),
                onPressed: () async {
                  final chosen = [for (final s in all) if (_selected.contains(s.item.path)) s.item.path];
                  await showAddToPlaylist(context, ref, chosen);
                  if (mounted) setState(_selected.clear);
                },
              ),
              if (_selected.length >= 2)
                IconButton(tooltip: 'Merge into one file', icon: const Icon(Icons.merge_rounded), onPressed: () => _merge(all)),
              IconButton(tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: _share),
              IconButton(tooltip: 'Move to Trash', icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
            ] else ...[
              IconButton(
                tooltip: _searching ? 'Close search' : 'Search',
                icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _search.clear();
                }),
              ),
              PopupMenuButton<MusicSort>(
                tooltip: 'Sort',
                icon: const Icon(Icons.sort_rounded),
                initialValue: _sort,
                onSelected: (s) => setState(() => _sort = s),
                itemBuilder: (_) => [for (final s in MusicSort.values) CheckedPopupMenuItem(value: s, checked: s == _sort, child: Text(musicSortLabel(s)))],
              ),
              IconButton(
                tooltip: 'Voice recorder',
                icon: const Icon(Icons.mic_rounded),
                onPressed: () => Navigator.of(context).push(fadeSlideRoute(const RecorderScreen())),
              ),
              PopupMenuButton<int>(
                tooltip: 'Tools',
                onSelected: (v) {
                  if (v == 0) _extractFromVideo();
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('Extract audio from a video...'))],
              ),
            ],
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [Tab(text: 'All'), Tab(text: 'Browse'), Tab(text: 'Recent'), Tab(text: 'Favorites'), Tab(text: 'Playlists')],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: scan.isLoading && all.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      controller: _tabs,
                      children: [
                        _list(all, scheme, remote, grouped: _sort == MusicSort.recentlyAdded, sorted: true, emptyTitle: 'No music found'),
                        _foldersTab(all, scheme),
                        _list(
                          sortSongs(all.where((s) => s.record?.lastPlayedMs != null), MusicSort.recentlyPlayed, DateTime.now()),
                          scheme,
                          remote,
                          grouped: false,
                          sorted: false,
                          emptyTitle: 'Nothing played yet',
                        ),
                        _list(all.where((s) => favs.contains(s.item.path)).toList(), scheme, remote, grouped: false, sorted: true, emptyTitle: 'No favorites yet'),
                        const PlaylistsTab(),
                      ],
                    ),
            ),
            const _MiniPlayer(),
            if (remote.musicBannerEnabled) const BottomSafe(child: BannerAdWidget()) else const BottomSafe(child: SizedBox.shrink()),
          ],
        ),
      ),
    );
  }

  Widget _foldersTab(List<Song> all, ColorScheme scheme) {
    if (_folder != null) {
      final inFolder = all.where((s) => p.dirname(s.item.path) == _folder).toList();
      return _list(inFolder, scheme, ref.read(remoteSettingsProvider), grouped: false, sorted: true, emptyTitle: 'This folder has no music');
    }
    final tagState = ref.watch(tagIndexProvider);
    final Widget body;
    switch (_browse) {
      case _Browse.folders:
        final folders = songFolders(all);
        body = folders.isEmpty
            ? const EmptyState(icon: Icons.folder_open_rounded, title: 'No folders with music')
            : ListView.builder(
                itemCount: folders.length,
                itemBuilder: (context, i) {
                  final f = folders[i];
                  return ListTile(
                    leading: Icon(Icons.folder_rounded, color: scheme.primary),
                    title: Text(p.basename(f.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${f.count} song${f.count == 1 ? '' : 's'}'),
                    onTap: () => setState(() => _folder = f.path),
                  );
                },
              );
      case _Browse.albums:
        body = SongGroupList(groups: groupByAlbum(all.where((s) => songMatches(s, _search.text))), icon: Icons.album_rounded, emptyTitle: 'No albums');
      case _Browse.artists:
        body = SongGroupList(groups: groupByArtist(all.where((s) => songMatches(s, _search.text))), icon: Icons.person_rounded, emptyTitle: 'No artists');
    }
    final progress = tagProgressLabel(tagState.done, tagState.total);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: SegmentedButton<_Browse>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Browse.folders, label: Text('Folders'), icon: Icon(Icons.folder_rounded)),
              ButtonSegment(value: _Browse.albums, label: Text('Albums'), icon: Icon(Icons.album_rounded)),
              ButtonSegment(value: _Browse.artists, label: Text('Artists'), icon: Icon(Icons.person_rounded)),
            ],
            selected: {_browse},
            onSelectionChanged: (v) {
              setState(() => _browse = v.first);
              if (v.first != _Browse.folders) ref.read(tagIndexProvider.notifier).start([for (final s in all) s.item.path]);
            },
          ),
        ),
        if (progress.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              Expanded(child: Text(progress, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5))),
            ]),
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _list(List<Song> source, ColorScheme scheme, RemoteSettings remote, {required bool grouped, required bool sorted, required String emptyTitle}) {
    var songs = source.where((s) => songMatches(s, _search.text)).toList();
    if (sorted) songs = sortSongs(songs, _sort, DateTime.now());
    if (songs.isEmpty) {
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(storageScanProvider),
        child: ListView(children: [
          SizedBox(
            height: 360,
            child: EmptyState(
              icon: Icons.music_note_rounded,
              title: _search.text.isEmpty ? emptyTitle : 'No match',
              message: _search.text.isEmpty ? 'Pull down to look again.' : null,
            ),
          ),
        ]),
      );
    }
    final rows = _rows(songs, grouped: grouped && sorted && _sort == MusicSort.recentlyAdded, remote: remote);
    // the queue is exactly what the list shows, top to bottom (also inside the day groups)
    final queue = [for (final r in rows) if (r is _SongRow) r.song];
    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(storageScanProvider),
      child: ListView.builder(
        padding: EdgeInsets.only(bottom: 12 + bottomInset(context) * 0),
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final r = rows[i];
          return switch (r) {
            _Header h => Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: Row(children: [
                  Text(h.label, style: TextStyle(fontWeight: FontWeight.w800, color: scheme.primary)),
                  const SizedBox(width: 8),
                  Text('${h.count}', style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              ),
            _AdRow() => const NativeAdTile(),
            _SongRow s => _SongTile(
                key: ValueKey(s.song.item.path),
                song: s.song,
                now: now,
                selected: _selected.contains(s.song.item.path),
                selecting: _selected.isNotEmpty,
                showWhen: grouped && _sort == MusicSort.recentlyAdded ? false : true,
                onTap: () {
                  if (_selected.isNotEmpty) {
                    _toggle(s.song.item.path);
                  } else {
                    _open(queue, queue.indexWhere((q) => q.item.path == s.song.item.path));
                  }
                },
                onLong: () => _toggle(s.song.item.path),
              ),
          };
        },
      ),
    );
  }
}

class _SongTile extends StatefulWidget {
  const _SongTile({super.key, required this.song, required this.now, required this.selected, required this.selecting, required this.showWhen, required this.onTap, required this.onLong});

  final Song song;
  final DateTime now;
  final bool selected;
  final bool selecting;
  final bool showWhen;
  final VoidCallback onTap;
  final VoidCallback onLong;

  @override
  State<_SongTile> createState() => _SongTileState();
}

class _SongTileState extends State<_SongTile> {
  AudioTags? _tags;

  @override
  void initState() {
    super.initState();
    _tags = MusicMetaCache.instance.tagsNow(widget.song.item.path);
    if (_tags == null) {
      MusicMetaCache.instance.tags(widget.song.item.path).then((t) {
        if (mounted && t != null) setState(() => _tags = t);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.song;
    final t = _tags;
    final title = t?.title ?? s.displayTitle;
    final added = addedTimeOf(s.item, s.record, widget.now, storeMs: s.storeAddedMs);
    final when = widget.showWhen ? dateTimeLabel(added.time, widget.now) : (added.time == null ? 'Date unavailable' : timeLabel(added.time!));
    final line2 = [
      if (t?.artist != null) t!.artist!,
      if (t != null && t.durationMs > 0) clock(t.duration),
      formatSize(s.item.size),
    ].join(' · ');
    return ListTile(
      selected: widget.selected,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.5),
      leading: SizedBox(
        width: 46,
        height: 46,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: widget.selected
              ? Container(color: scheme.primary, child: const Icon(Icons.check_rounded, color: Colors.white))
              : const FyleonDefaultArt(small: true),
        ),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('$line2\n$when', maxLines: 2, overflow: TextOverflow.ellipsis),
      isThreeLine: true,
      onTap: widget.onTap,
      onLongPress: widget.onLong,
    );
  }
}

/// Small bar above the banner while a song is loaded: title, play / pause, tap = open the player.
class _MiniPlayer extends ConsumerWidget {
  const _MiniPlayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = AudioEngine.instance;
    final player = engine.player;
    return StreamBuilder<int?>(
      stream: player.currentIndexStream,
      builder: (context, snap) {
        final i = snap.data;
        final paths = engine.queuePaths;
        if (i == null || i < 0 || i >= paths.length || player.audioSource == null || player.processingState == ProcessingState.idle) {
          return const _ResumeBar();
        }
        final path = paths[i];
        final scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.secondaryContainer,
          child: InkWell(
            onTap: () {
              final items = [for (final q in paths) FileItem.tryFromPath(q)].whereType<FileItem>().toList();
              final idx = items.indexWhere((f) => f.path == path);
              if (idx < 0) return;
              Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: items, index: idx)));
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  const SizedBox(width: 38, height: 38, child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(10)), child: FyleonDefaultArt(small: true))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      MusicMetaCache.instance.tagsNow(path)?.title ?? titleFromFileName(p.basename(path)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  StreamBuilder<PlayerState>(
                    stream: player.playerStateStream,
                    builder: (context, st) {
                      final playing = (st.data?.playing ?? false) && st.data?.processingState != ProcessingState.completed;
                      return IconButton(
                        tooltip: playing ? 'Pause' : 'Play',
                        icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        onPressed: () => playing ? player.pause() : player.play(),
                      );
                    },
                  ),
                  IconButton(tooltip: 'Stop', icon: const Icon(Icons.close_rounded), onPressed: () async => engine.stop()),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}


/// "Continue" bar: shown when nothing is loaded but the music stopped somewhere last time (Session 27).
class _ResumeBar extends ConsumerWidget {
  const _ResumeBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedQueueProvider);
    if (saved == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final title = MusicMetaCache.instance.tagsNow(saved.currentPath)?.title ?? titleFromFileName(p.basename(saved.currentPath));
    return Material(
      color: scheme.tertiaryContainer,
      child: InkWell(
        onTap: () {
          final items = [for (final q in saved.paths) FileItem.tryFromPath(q)].whereType<FileItem>().toList();
          final idx = items.indexWhere((f) => f.path == saved.currentPath);
          if (idx < 0) return;
          Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: items, index: idx, startAt: Duration(milliseconds: saved.positionMs))));
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Row(
            children: [
              Icon(Icons.history_rounded, color: scheme.onTertiaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'Continue  ', style: TextStyle(color: scheme.onTertiaryContainer.withValues(alpha: 0.75))),
                    TextSpan(text: title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (saved.positionMs > 1000) TextSpan(text: '  ${clock(Duration(milliseconds: saved.positionMs))}'),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.play_arrow_rounded),
              IconButton(tooltip: 'Forget', icon: const Icon(Icons.close_rounded), onPressed: () => ref.read(savedQueueProvider.notifier).clear()),
            ],
          ),
        ),
      ),
    );
  }
}
