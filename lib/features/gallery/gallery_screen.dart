import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../viewer/image_viewer.dart';
import 'exif_reader.dart';
import 'gallery_logic.dart';
import 'gallery_prefs.dart';

/// Gallery: timeline (day / month / year), Albums (device folders), Favorites, Screenshots, Camera, GIFs.
/// With [albumPath] it shows one album only.
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key, this.albumPath, this.albumName});

  final String? albumPath;
  final String? albumName;

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  GalleryTab _tab = GalleryTab.all;
  final Set<String> _selected = {};
  final Set<String> _gone = {};

  bool get _isAlbum => widget.albumPath != null;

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

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final scan = ref.watch(storageScanProvider);
    final favs = ref.watch(favoritesProvider);
    final prefs = ref.watch(galleryPrefsProvider);
    final scheme = Theme.of(context).colorScheme;
    final selecting = _selected.isNotEmpty;

    var all = (scan.valueOrNull?.byCategory[FileCategory.images] ?? const <FileItem>[]).where((f) => !_gone.contains(f.path)).toList();
    if (_isAlbum) all = inAlbum(all, widget.albumPath!);
    final tab = _isAlbum ? GalleryTab.all : _tab;
    final visible = tab == GalleryTab.albums ? const <FileItem>[] : filterForTab(all, tab, favs);
    final groups = groupPhotos(visible, prefs.mode);
    final flat = [for (final g in groups) ...g.items];

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) setState(_selected.clear);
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
                title: Text(widget.albumName ?? 'Gallery'),
                actions: [
                  PopupMenuButton<GroupMode>(
                    tooltip: 'Group by',
                    icon: const Icon(Icons.calendar_view_day_rounded),
                    initialValue: prefs.mode,
                    onSelected: (m) => ref.read(galleryPrefsProvider.notifier).setMode(m),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: GroupMode.day, child: Text('Group by day')),
                      PopupMenuItem(value: GroupMode.month, child: Text('Group by month')),
                      PopupMenuItem(value: GroupMode.year, child: Text('Group by year')),
                    ],
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Pictures per row',
                    icon: const Icon(Icons.grid_view_rounded),
                    initialValue: prefs.columns,
                    onSelected: (c) => ref.read(galleryPrefsProvider.notifier).setColumns(c),
                    itemBuilder: (_) => [for (final c in [2, 3, 4, 5, 6]) PopupMenuItem(value: c, child: Text('$c per row'))],
                  ),
                  IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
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
    required this.groups,
    required this.columns,
    required this.favorites,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleGroup,
  });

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
    final cols = width > 700 ? columns + 2 : columns;
    const gap = 2.0;
    final tile = (width - gap * (cols - 1)) / cols;
    final cacheWidth = (tile * dpr).round().clamp(64, 600);
    final scheme = Theme.of(context).colorScheme;
    final selecting = selected.isNotEmpty;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      cacheExtent: 600,
      slivers: [
        for (final g in groups) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 6, 6),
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
