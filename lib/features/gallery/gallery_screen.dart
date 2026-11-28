import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/empty_state.dart';
import '../ads/banner_ad_widget.dart';
import '../dash/dash_screens.dart';
import '../files/application/collections_providers.dart';
import '../files/data/trash_service.dart';
import '../files/domain/file_category.dart';
import '../files/domain/file_item.dart';
import '../files/presentation/trash_screen.dart';
import '../viewer/image_viewer.dart';
import 'collage_screen.dart';
import 'duplicates_screen.dart';
import 'exif_reader.dart';
import 'gallery_actions.dart';
import 'gallery_logic.dart';
import 'gallery_prefs.dart';
import 'gallery_tools.dart';

/// Gallery: timeline (day / month / year), Albums (device folders), Favorites, Screenshots, Camera, GIFs.
/// With [albumPath] it shows one album only.
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key, this.albumPath, this.albumName});

  final String? albumPath;
  final String? albumName;

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> with WidgetsBindingObserver {
  GalleryTab _tab = GalleryTab.all;
  final Set<String> _selected = {};
  final Set<String> _gone = {};
  final ScrollController _scroll = ScrollController();
  final TextEditingController _searchCtl = TextEditingController();
  bool _searching = false;
  String _query = '';
  DateTime _lastScan = DateTime.now();

  bool get _isAlbum => widget.albumPath != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    galleryDirty.addListener(_onDirty);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    galleryDirty.removeListener(_onDirty);
    _scroll.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  /// Back from the phone's camera / another app: look for new pictures (at most once per 45 seconds).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && DateTime.now().difference(_lastScan) > const Duration(seconds: 45)) {
      _refresh();
    }
  }

  /// The editor, markup, collage or batch tools saved something.
  void _onDirty() {
    if (mounted) _refresh();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  void _toggle(String path) => setState(() {
        if (!_selected.add(path)) _selected.remove(path);
      });

  Future<void> _refresh() async {
    _lastScan = DateTime.now();
    ref.invalidate(storageScanProvider);
    try {
      await ref.read(storageScanProvider.future);
    } catch (_) {}
  }

  void _open(FileItem f, List<FileItem> flat) {
    Navigator.of(context).push(fadeSlideRoute(ImageViewerScreen(item: f, items: flat)));
  }

  // ------------------------------------------------------------------ actions on the selection

  Future<void> _favorite(Set<String> favs) async {
    final paths = _selected.toList();
    final allFav = paths.every(favs.contains);
    final notifier = ref.read(favoritesProvider.notifier);
    for (final path in paths) {
      if (allFav) {
        await notifier.remove(path);
      } else if (!favs.contains(path)) {
        await notifier.toggle(path);
      }
    }
    _toast(allFav ? 'Removed from Favorites' : 'Added to Favorites');
  }

  Future<void> _share({required bool clean}) async {
    final paths = _selected.toList();
    final out = <String>[];
    var cleaned = 0;
    if (clean) {
      _toast('Preparing clean copies...');
      for (final path in paths) {
        final c = await makePrivacyCopy(path);
        if (c != null) {
          out.add(c);
          cleaned++;
        } else {
          out.add(path);
        }
      }
    } else {
      out.addAll(paths);
    }
    final ok = await NativeBridge.instance.shareFiles(out);
    if (!ok) {
      _toast('Sharing is not available on this device yet.');
    } else if (clean && cleaned < paths.length) {
      _toast('${paths.length - cleaned} file(s) are not JPEG and were shared as they are.');
    }
  }

  Future<void> _trash() async {
    final paths = _selected.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: Text('Move ${paths.length} picture${paths.length == 1 ? '' : 's'} to Trash?'),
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
        moved++;
      } catch (_) {}
    }
    ref.invalidate(storageScanProvider);
    if (!mounted) return;
    setState(_selected.clear);
    _toast(moved == paths.length ? '$moved moved to Trash' : '$moved of ${paths.length} moved to Trash');
  }

  Future<void> _copyMove({required bool move, required List<PhotoAlbum> albums}) async {
    final dir = await pickAlbumFolder(context, albums, title: move ? 'Move to album' : 'Copy to album');
    if (dir == null || !mounted) return;
    final paths = _selected.toList();
    final n = await copyOrMoveInto(ref, paths, dir, move: move);
    if (!mounted) return;
    if (move && n > 0) _gone.addAll(paths);
    setState(_selected.clear);
    _toast('$n ${move ? 'moved' : 'copied'} to ${p.basename(dir)}');
  }

  Future<void> _rename() async {
    final paths = _selected.toList();
    final pattern = await askRenamePattern(context, paths);
    if (pattern == null || !mounted) return;
    final n = await renameMany(ref, paths, pattern);
    if (!mounted) return;
    setState(_selected.clear);
    _toast('$n renamed');
  }

  Future<void> _toSafe() async {
    final paths = _selected.toList();
    try {
      final n = await moveToSafe(ref, paths);
      if (!mounted) return;
      _gone.addAll(paths);
      setState(_selected.clear);
      _toast('$n moved to the Safe folder');
    } catch (e) {
      _toast('Could not open the Safe folder');
    }
  }

  Future<void> _jumpToDate(List<PhotoGroup> groups, int cols, double tile) async {
    if (groups.isEmpty || !_scroll.hasClients) return;
    final newest = photoTime(groups.first.items.first);
    final oldest = photoTime(groups.last.items.last);
    final last = DateTime(newest.year, newest.month, newest.day);
    final first = DateTime(oldest.year, oldest.month, oldest.day);
    final picked = await showDatePicker(context: context, initialDate: last, firstDate: first, lastDate: last, helpText: 'Jump to date');
    if (picked == null || !mounted || !_scroll.hasClients) return;
    final offsets = groupOffsets(groups, cols: cols, tile: tile);
    final target = offsets[groupIndexForDate(groups, picked)].clamp(0.0, _scroll.position.maxScrollExtent);
    await _scroll.animateTo(target, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final scan = ref.watch(storageScanProvider);
    final favs = ref.watch(favoritesProvider);
    final prefs = ref.watch(galleryPrefsProvider);
    final scheme = Theme.of(context).colorScheme;
    final selecting = _selected.isNotEmpty;

    final everything = (scan.valueOrNull?.byCategory[FileCategory.images] ?? const <FileItem>[]).where((f) => !_gone.contains(f.path)).toList();
    var all = everything;
    if (_isAlbum) all = inAlbum(all, widget.albumPath!);
    if (_query.trim().isNotEmpty) all = [for (final f in all) if (matchesQuery(f, _query)) f];
    final tab = _isAlbum ? GalleryTab.all : _tab;
    final visible = tab == GalleryTab.albums ? const <FileItem>[] : filterForTab(all, tab, favs);
    final groups = groupPhotos(visible, prefs.mode);
    final flat = [for (final g in groups) ...g.items];
    final metrics = timelineMetrics(MediaQuery.sizeOf(context).width, prefs.columns);

    return PopScope(
      canPop: !selecting && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selecting) {
          setState(_selected.clear);
        } else if (_searching) {
          setState(() {
            _searching = false;
            _query = '';
            _searchCtl.clear();
          });
        }
      },
      child: Scaffold(
        appBar: selecting
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_selected.clear)),
                title: Text('${_selected.length} selected'),
                actions: [
                  IconButton(
                    tooltip: 'Select all',
                    icon: const Icon(Icons.select_all_rounded),
                    onPressed: () => setState(() => _selected.addAll(flat.map((f) => f.path))),
                  ),
                ],
              )
            : AppBar(
                leading: _searching
                    ? IconButton(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => setState(() {
                          _searching = false;
                          _query = '';
                          _searchCtl.clear();
                        }),
                      )
                    : null,
                title: _searching
                    ? TextField(
                        controller: _searchCtl,
                        autofocus: true,
                        decoration: const InputDecoration(hintText: 'Search name or folder', border: InputBorder.none),
                        onChanged: (v) => setState(() => _query = v),
                      )
                    : Text(widget.albumName ?? 'Gallery'),
                actions: [
                  if (!_searching) IconButton(tooltip: 'Search', icon: const Icon(Icons.search_rounded), onPressed: () => setState(() => _searching = true)),
                  if (_searching && _query.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() {
                        _query = '';
                        _searchCtl.clear();
                      }),
                    ),
                  if (!_searching && tab != GalleryTab.albums && groups.isNotEmpty)
                    IconButton(tooltip: 'Jump to date', icon: const Icon(Icons.event_rounded), onPressed: () => _jumpToDate(groups, metrics.cols, metrics.tile)),
                  PopupMenuButton<String>(
                    tooltip: 'View',
                    icon: const Icon(Icons.tune_rounded),
                    onSelected: (v) {
                      final n = int.parse(v.substring(1));
                      if (v.startsWith('g')) {
                        ref.read(galleryPrefsProvider.notifier).setMode(GroupMode.values[n]);
                      } else {
                        ref.read(galleryPrefsProvider.notifier).setColumns(n);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem<String>(enabled: false, height: 32, child: Text('Group by')),
                      for (final m in GroupMode.values)
                        CheckedPopupMenuItem<String>(value: 'g${m.index}', checked: prefs.mode == m, child: Text(switch (m) { GroupMode.day => 'Day', GroupMode.month => 'Month', GroupMode.year => 'Year' })),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(enabled: false, height: 32, child: Text('Pictures per row')),
                      for (final c in [2, 3, 4, 5, 6]) CheckedPopupMenuItem<String>(value: 'c$c', checked: prefs.columns == c, child: Text('$c')),
                    ],
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (v) {
                      switch (v) {
                        case 'refresh':
                          _refresh();
                        case 'dups':
                          Navigator.of(context).push(fadeSlideRoute(DuplicatesScreen(items: everything)));
                        case 'trash':
                          Navigator.of(context).push(fadeSlideRoute(const TrashScreen()));
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'refresh', child: ListTile(leading: Icon(Icons.refresh_rounded), title: Text('Refresh'), contentPadding: EdgeInsets.zero)),
                      PopupMenuItem(value: 'dups', child: ListTile(leading: Icon(Icons.difference_outlined), title: Text('Find duplicates'), contentPadding: EdgeInsets.zero)),
                      PopupMenuItem(value: 'trash', child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Recently deleted'), contentPadding: EdgeInsets.zero)),
                    ],
                  ),
                ],
              ),
        body: Column(
          children: [
            if (!_isAlbum)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  children: [
                    for (final t in GalleryTab.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(t.label),
                          selected: _tab == t,
                          onSelected: (_) => setState(() {
                            _tab = t;
                            _selected.clear();
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: scan.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                loading: () => const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [CircularProgressIndicator(), SizedBox(height: 14), Text('Looking for pictures...')],
                  ),
                ),
                error: (e, _) => EmptyState(icon: Icons.error_outline_rounded, title: 'Could not read the pictures', message: '$e', actionLabel: 'Try again', onAction: _refresh),
                data: (_) {
                  if (tab == GalleryTab.albums) {
                    final albums = groupAlbums(all);
                    if (albums.isEmpty) return _empty(tab);
                    return RefreshIndicator(onRefresh: _refresh, child: _AlbumGrid(albums: albums, onOpen: _openAlbum));
                  }
                  if (groups.isEmpty) return _empty(tab);
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: _Timeline(
                      controller: _scroll,
                      groups: groups,
                      columns: prefs.columns,
                      favorites: favs,
                      selected: _selected,
                      onTap: (f) => _selected.isNotEmpty ? _toggle(f.path) : _open(f, flat),
                      onLongPress: (f) => _toggle(f.path),
                      onToggleGroup: (g) => setState(() {
                        final paths = g.items.map((f) => f.path);
                        if (paths.every(_selected.contains)) {
                          _selected.removeAll(paths);
                        } else {
                          _selected.addAll(paths);
                        }
                      }),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selecting)
                Material(
                  color: scheme.surfaceContainerHigh,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      IconButton(
                        tooltip: 'Favorite',
                        icon: Icon(_selected.every(favs.contains) ? Icons.favorite_rounded : Icons.favorite_border_rounded),
                        onPressed: () => _favorite(favs),
                      ),
                      IconButton(tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: () => _share(clean: false)),
                      IconButton(tooltip: 'Share without location', icon: const Icon(Icons.location_off_rounded), onPressed: () => _share(clean: true)),
                      IconButton(
                        tooltip: 'Send with Dash',
                        icon: const Icon(Icons.bolt_rounded),
                        onPressed: () {
                          final paths = _selected.toList();
                          setState(_selected.clear);
                          sendWithDash(context, paths);
                        },
                      ),
                      IconButton(tooltip: 'Move to Trash', icon: Icon(Icons.delete_outline_rounded, color: scheme.error), onPressed: _trash),
                      PopupMenuButton<String>(
                        tooltip: 'More',
                        icon: const Icon(Icons.more_vert_rounded),
                        onSelected: (v) {
                          switch (v) {
                            case 'copy':
                              _copyMove(move: false, albums: groupAlbums(everything));
                            case 'move':
                              _copyMove(move: true, albums: groupAlbums(everything));
                            case 'rename':
                              _rename();
                            case 'collage':
                              Navigator.of(context).push(fadeSlideRoute(CollageScreen(paths: _selected.toList())));
                            case 'resize':
                              showBatchSheet(context, _selected.toList());
                            case 'safe':
                              _toSafe();
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'copy', child: ListTile(leading: Icon(Icons.copy_rounded), title: Text('Copy to album'), contentPadding: EdgeInsets.zero)),
                          const PopupMenuItem(value: 'move', child: ListTile(leading: Icon(Icons.drive_file_move_outline), title: Text('Move to album'), contentPadding: EdgeInsets.zero)),
                          const PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.drive_file_rename_outline), title: Text('Rename'), contentPadding: EdgeInsets.zero)),
                          PopupMenuItem(
                            value: 'collage',
                            enabled: _selected.length >= 2 && _selected.length <= 9,
                            child: const ListTile(leading: Icon(Icons.dashboard_customize_outlined), title: Text('Collage (2 to 9)'), contentPadding: EdgeInsets.zero),
                          ),
                          const PopupMenuItem(value: 'resize', child: ListTile(leading: Icon(Icons.photo_size_select_large_rounded), title: Text('Resize / convert'), contentPadding: EdgeInsets.zero)),
                          const PopupMenuItem(value: 'safe', child: ListTile(leading: Icon(Icons.lock_outline_rounded), title: Text('Move to Safe folder'), contentPadding: EdgeInsets.zero)),
                        ],
                      ),
                    ],
                  ),
                ),
              const BannerAdWidget(),
            ],
          ),
        ),
      ),
    );
  }

  void _openAlbum(PhotoAlbum a) {
    Navigator.of(context).push(fadeSlideRoute(GalleryScreen(albumPath: a.path, albumName: a.name)));
  }

  Widget _empty(GalleryTab tab) {
    final (IconData icon, String title, String? msg) = switch (tab) {
      GalleryTab.favorites => (Icons.favorite_border_rounded, 'No favorite pictures yet', 'Long-press a picture, then tap the heart.'),
      GalleryTab.screenshots => (Icons.screenshot_rounded, 'No screenshots found', 'Screenshots are found in folders called "Screenshots".'),
      GalleryTab.camera => (Icons.photo_camera_outlined, 'No camera pictures found', 'Pictures from DCIM/Camera and Fyleon GPS Camera show here.'),
      GalleryTab.gifs => (Icons.gif_box_outlined, 'No GIFs found', null),
      _ => (Icons.photo_library_outlined, 'No pictures found', 'If your pictures are missing, allow "All files access" for Fyleon in the Files tab, then pull down to refresh.'),
    };
    return EmptyState(icon: icon, title: title, message: msg, actionLabel: 'Refresh', onAction: _refresh);
  }
}

// ---------------------------------------------------------------------- timeline

class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.controller,
    required this.groups,
    required this.columns,
    required this.favorites,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleGroup,
  });

  final ScrollController controller;
  final List<PhotoGroup> groups;
  final int columns;
  final Set<String> favorites;
  final Set<String> selected;
  final ValueChanged<FileItem> onTap;
  final ValueChanged<FileItem> onLongPress;
  final ValueChanged<PhotoGroup> onToggleGroup;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final m = timelineMetrics(width, columns);
    final cols = m.cols;
    final tile = m.tile;
    const gap = kGridGap;
    final cacheWidth = (tile * dpr).round().clamp(64, 600);
    final scheme = Theme.of(context).colorScheme;
    final selecting = selected.isNotEmpty;

    return CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      cacheExtent: 600,
      slivers: [
        for (final g in groups) ...[
          SliverToBoxAdapter(
            child: SizedBox(
              height: kGroupHeaderHeight,
              child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: g.title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        children: [TextSpan(text: '   ${countText(g.items.length)}', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 12, color: scheme.onSurfaceVariant))],
                      ),
                    ),
                  ),
                  if (selecting)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(g.items.every((f) => selected.contains(f.path)) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: scheme.primary),
                      onPressed: () => onToggleGroup(g),
                    ),
                ],
              ),
            ),
            ),
          ),
          SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: gap, crossAxisSpacing: gap),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final f = g.items[i];
                return _PhotoTile(
                  key: ValueKey(f.path),
                  item: f,
                  cacheWidth: cacheWidth,
                  favorite: favorites.contains(f.path),
                  selected: selected.contains(f.path),
                  selecting: selecting,
                  onTap: () => onTap(f),
                  onLongPress: () => onLongPress(f),
                );
              },
              childCount: g.items.length,
              addAutomaticKeepAlives: false,
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.item,
    required this.cacheWidth,
    required this.favorite,
    required this.selected,
    required this.selecting,
    required this.onTap,
    required this.onLongPress,
  });

  final FileItem item;
  final int cacheWidth;
  final bool favorite;
  final bool selected;
  final bool selecting;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedPadding(
            duration: const Duration(milliseconds: 140),
            padding: EdgeInsets.all(selected ? 10 : 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(selected ? 10 : 0),
              child: Image.file(
                File(item.path),
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                filterQuality: FilterQuality.low,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => Container(
                  color: scheme.surfaceContainerHighest,
                  child: Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          if (isGif(item))
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                child: const Text('GIF', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
              ),
            ),
          if (favorite)
            const Positioned(left: 5, bottom: 4, child: Icon(Icons.favorite_rounded, size: 15, color: Colors.white, shadows: [Shadow(blurRadius: 4, color: Colors.black87)])),
          if (selecting)
            Positioned(
              left: 5,
              top: 5,
              child: Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? scheme.primary : Colors.white,
                shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------- albums

class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.albums, required this.onOpen});

  final List<PhotoAlbum> albums;
  final ValueChanged<PhotoAlbum> onOpen;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cols = width > 900 ? 5 : (width > 600 ? 4 : 2);
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.86),
      itemCount: albums.length,
      itemBuilder: (context, i) {
        final a = albums[i];
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onOpen(a),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox.expand(
                    child: Image.file(
                      File(a.cover.path),
                      fit: BoxFit.cover,
                      cacheWidth: ((width / cols) * dpr).round().clamp(120, 700),
                      filterQuality: FilterQuality.low,
                      errorBuilder: (context, error, stack) => Container(color: scheme.surfaceContainerHighest, child: const Icon(Icons.photo_library_outlined)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${a.count} - ${formatSize(a.bytes)}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
        );
      },
    );
  }
}
