import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/empty_state.dart';
import '../ads/ad_service.dart';
import '../ads/banner_ad_widget.dart';
import '../ads/native_ad_tile.dart';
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
import 'photo_index.dart';

/// Gallery: timeline (day / month / year), Albums (device folders), Favorites, Screenshots, Camera, GIFs.
/// With [albumPath] it shows one album only.
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key, this.albumPath, this.albumName, this.customItems});

  final String? albumPath;
  final String? albumName;

  /// A ready list of pictures (a place). Shown like an album.
  final List<FileItem>? customItems;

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
  final GlobalKey _jumpKey = GlobalKey();
  int _jumpIndex = -1;

  bool get _isAlbum => widget.albumPath != null || widget.customItems != null;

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

  /// The full-screen ad (if one is due by the normal rules: every Nth close + minimum gap) comes AFTER the viewer
  /// is closed, never before a picture opens.
  Future<void> _open(FileItem f, List<FileItem> flat) async {
    await Navigator.of(context).push(fadeSlideRoute(ImageViewerScreen(item: f, items: flat)));
    if (mounted) ref.read(adServiceProvider).onFileClosed();
  }

  Future<void> _openCollage() async {
    await Navigator.of(context).push(fadeSlideRoute(CollageScreen(paths: _selected.toList())));
    if (mounted) ref.read(adServiceProvider).onFileClosed();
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

  Future<void> _jumpToDate(List<PhotoGroup> groups, int cols, double tile, DateTime Function(FileItem) timeOf) async {
    if (groups.isEmpty || !_scroll.hasClients) return;
    final newest = timeOf(groups.first.items.first);
    final oldest = timeOf(groups.last.items.last);
    final last = DateTime(newest.year, newest.month, newest.day);
    final first = DateTime(oldest.year, oldest.month, oldest.day);
    final picked = await showDatePicker(context: context, initialDate: last, firstDate: first, lastDate: last, helpText: 'Jump to date');
    if (picked == null || !mounted || !_scroll.hasClients) return;
    final offsets = groupOffsets(groups, cols: cols, tile: tile);
    final target = offsets[groupIndexForDate(groups, picked, timeOf: timeOf)].clamp(0.0, _scroll.position.maxScrollExtent);
    final index = groupIndexForDate(groups, picked, timeOf: timeOf);
    setState(() => _jumpIndex = index);
    await _scroll.animateTo(target, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    // native ads between the groups have no fixed height: finish the move on the real header
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final ctx = _jumpKey.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), alignment: 0.0);
    }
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
    if (widget.customItems != null) {
      all = [for (final f in widget.customItems!) if (!_gone.contains(f.path)) f];
    } else if (_isAlbum) {
      all = inAlbum(all, widget.albumPath!);
    }
    if (_query.trim().isNotEmpty) all = [for (final f in all) if (matchesQuery(f, _query)) f];
    final tab = _isAlbum ? GalleryTab.all : _tab;
    final visible = (tab == GalleryTab.albums || tab == GalleryTab.places) ? const <FileItem>[] : filterForTab(all, tab, favs);
    // EXIF index (date taken + GPS) is read only when the owner needs it: "date taken" or the Places chip
    final needsIndex = prefs.useTaken || tab == GalleryTab.places;
    final indexAsync = needsIndex ? ref.watch(photoIndexProvider) : null;
    final index = indexAsync?.valueOrNull;
    DateTime timeOf(FileItem f) => (prefs.useTaken ? takenTime(f, index) : null) ?? f.modified;
    final groups = groupPhotos(visible, prefs.mode, timeOf: timeOf);
    final flat = [for (final g in groups) ...g.items];
    final metrics = timelineMetrics(MediaQuery.sizeOf(context).width, prefs.columns);
    final remote = ref.watch(remoteSettingsProvider);
    final adMax = (adsSupported && remote.nativeEnabled) ? remote.nativeMaxPerList : 0;
    final adRows = math.max(2, remote.nativeEveryNItems);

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
                    IconButton(tooltip: 'Jump to date', icon: const Icon(Icons.event_rounded), onPressed: () => _jumpToDate(groups, metrics.cols, metrics.tile, timeOf)),
                  PopupMenuButton<String>(
                    tooltip: 'View',
                    icon: const Icon(Icons.tune_rounded),
                    onSelected: (v) {
                      if (v == 'taken') {
                        ref.read(galleryPrefsProvider.notifier).setUseTaken(!prefs.useTaken);
                        return;
                      }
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
                      CheckedPopupMenuItem<String>(value: 'taken', checked: prefs.useTaken, child: const Text('Use date taken (EXIF)')),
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
            if (indexAsync != null && indexAsync.isLoading) const LinearProgressIndicator(minHeight: 2),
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
                    return RefreshIndicator(
                      onRefresh: _refresh,
                      child: _CoverGrid(
                        count: albums.length,
                        cover: (i) => albums[i].cover,
                        title: (i) => Text(albums[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: (i) => '${albums[i].count} - ${formatSize(albums[i].bytes)}',
                        onOpen: (i) => _openAlbum(albums[i]),
                        adMax: adMax,
                        adEvery: adRows,
                      ),
                    );
                  }
                  if (tab == GalleryTab.places) {
                    if (index == null) {
                      if (indexAsync != null && indexAsync.hasError) return EmptyState(icon: Icons.error_outline_rounded, title: 'Could not read the locations', message: '${indexAsync.error}', actionLabel: 'Try again', onAction: _refresh);
                      return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 14), Text('Reading photo locations...')]));
                    }
                    final places = clusterPlaces(all, index);
                    if (places.isEmpty) return _empty(tab);
                    return RefreshIndicator(
                      onRefresh: _refresh,
                      child: _CoverGrid(
                        count: places.length,
                        cover: (i) => places[i].cover,
                        title: (i) => _PlaceName(lat: places[i].lat, lon: places[i].lon),
                        subtitle: (i) => countText(places[i].items.length),
                        onOpen: (i) => Navigator.of(context).push(
                          fadeSlideRoute(GalleryScreen(customItems: places[i].items, albumName: _PlaceName.cached(places[i].lat, places[i].lon) ?? 'Place')),
                        ),
                        adMax: adMax,
                        adEvery: adRows,
                      ),
                    );
                  }
                  if (groups.isEmpty) return _empty(tab);
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: _Timeline(
                      controller: _scroll,
                      adMax: adMax,
                      adRows: adRows,
                      jumpIndex: _jumpIndex,
                      jumpKey: _jumpKey,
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
                              _openCollage();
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
      GalleryTab.places => (Icons.place_outlined, 'No pictures with a location', 'Only JPEG pictures that contain GPS data are listed. Pictures from Fyleon GPS Camera always have it.'),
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
    required this.adMax,
    required this.adRows,
    required this.jumpIndex,
    required this.jumpKey,
    required this.groups,
    required this.columns,
    required this.favorites,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onToggleGroup,
  });

  final ScrollController controller;

  /// Most native ads in the whole timeline (0 = none).
  final int adMax;

  /// One native ad after about [adRows] x 2 rows of pictures.
  final int adRows;
  final int jumpIndex;
  final GlobalKey jumpKey;
  final List<PhotoGroup> groups;
  final int columns;
  final Set<String> favorites;
  final Set<String> selected;
  final ValueChanged<FileItem> onTap;
  final ValueChanged<FileItem> onLongPress;
  final ValueChanged<PhotoGroup> onToggleGroup;

  Widget _header(BuildContext context, PhotoGroup g, bool selecting, Key? key) {
    final scheme = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: SizedBox(
        key: key,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final m = timelineMetrics(width, columns);
    final cols = m.cols;
    final tile = m.tile;
    const gap = kGridGap;
    final cacheWidth = (tile * dpr).round().clamp(64, 600);
    final selecting = selected.isNotEmpty;

    // A native ad sits between two blocks of pictures, never over a picture and never before the first ones.
    // Without ads every group is one grid (as before).
    final adEvery = cols * adRows * 2;
    final chunk = adMax > 0 ? adEvery : 1 << 30;
    const spacer = SliverToBoxAdapter(child: SizedBox(height: gap));

    final slivers = <Widget>[];
    var since = 0;
    var placed = 0;
    for (var gi = 0; gi < groups.length; gi++) {
      final g = groups[gi];
      slivers.add(_header(context, g, selecting, gi == jumpIndex ? jumpKey : null));
      var start = 0;
      while (start < g.items.length) {
        final from = start;
        final end = math.min(start + chunk, g.items.length);
        slivers.add(
          SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: gap, crossAxisSpacing: gap),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final f = g.items[from + i];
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
              childCount: end - from,
              addAutomaticKeepAlives: false,
            ),
          ),
        );
        since += end - from;
        final isLast = gi == groups.length - 1 && end == g.items.length;
        start = end;
        if (!isLast && adMax > 0 && placed < adMax && since >= adEvery) {
          if (end < g.items.length) slivers.add(spacer);
          slivers.add(const SliverToBoxAdapter(child: NativeAdTile()));
          placed++;
          since = 0;
        } else if (end < g.items.length) {
          slivers.add(spacer);
        }
      }
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));

    return CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      cacheExtent: 600,
      slivers: slivers,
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

class _CoverGrid extends StatelessWidget {
  const _CoverGrid({
    required this.count,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onOpen,
    required this.adMax,
    required this.adEvery,
  });

  final int count;
  final FileItem Function(int) cover;
  final Widget Function(int) title;
  final String Function(int) subtitle;
  final void Function(int) onOpen;
  final int adMax;
  final int adEvery;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cols = width > 900 ? 5 : (width > 600 ? 4 : 2);
    final scheme = Theme.of(context).colorScheme;
    final cacheWidth = ((width / cols) * dpr).round().clamp(120, 700);

    Widget card(int i) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onOpen(i),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox.expand(
                    child: Image.file(
                      File(cover(i).path),
                      fit: BoxFit.cover,
                      cacheWidth: cacheWidth,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (context, error, stack) => Container(color: scheme.surfaceContainerHighest, child: const Icon(Icons.photo_library_outlined)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              title(i),
              Text(subtitle(i), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
        );

    // one native ad after every block of (columns x adEvery) cards
    final block = adMax > 0 ? cols * adEvery : 1 << 30;
    final slivers = <Widget>[];
    var placed = 0;
    for (var start = 0; start < count; start += block) {
      final end = math.min(start + block, count);
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.86),
            delegate: SliverChildBuilderDelegate((context, i) => card(start + i), childCount: end - start),
          ),
        ),
      );
      if (end < count && placed < adMax) {
        slivers.add(const SliverToBoxAdapter(child: NativeAdTile()));
        placed++;
      }
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
    return CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: slivers);
  }
}

/// Name of a place for a Places card, from the phone's own geocoder (the coordinates go to the phone's
/// location service, never to Fyleon). Falls back to the coordinates when offline.
class _PlaceName extends StatefulWidget {
  const _PlaceName({required this.lat, required this.lon});

  final double lat;
  final double lon;

  static final Map<String, String> _cache = {};

  static String _key(double lat, double lon) => '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';

  static String? cached(double lat, double lon) => _cache[_key(lat, lon)];

  @override
  State<_PlaceName> createState() => _PlaceNameState();
}

class _PlaceNameState extends State<_PlaceName> {
  String? _name;

  @override
  void initState() {
    super.initState();
    _name = _PlaceName.cached(widget.lat, widget.lon);
    if (_name == null) _load();
  }

  Future<void> _load() async {
    final fallback = '${widget.lat.toStringAsFixed(2)}, ${widget.lon.toStringAsFixed(2)}';
    String? found;
    try {
      final list = await geo.placemarkFromCoordinates(widget.lat, widget.lon).timeout(const Duration(seconds: 6));
      if (list.isNotEmpty) {
        final pm = list.first;
        String? pick(List<String?> options) {
          for (final o in options) {
            if (o != null && o.trim().isNotEmpty) return o.trim();
          }
          return null;
        }

        final city = pick([pm.locality, pm.subLocality, pm.subAdministrativeArea]);
        final region = pick([pm.administrativeArea, pm.country]);
        if (city != null && region != null && city != region) {
          found = '$city, $region';
        } else {
          found = city ?? region;
        }
      }
    } catch (_) {}
    if (found != null) _PlaceName._cache[_PlaceName._key(widget.lat, widget.lon)] = found;
    if (mounted) setState(() => _name = found ?? fallback);
  }

  @override
  Widget build(BuildContext context) => Text(_name ?? 'Finding place...', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700));
}
