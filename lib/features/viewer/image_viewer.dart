import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../files/domain/file_item.dart';
import '../files/application/browse_controller.dart';
import '../files/application/collections_providers.dart';
import '../files/data/trash_service.dart';
import '../gallery/exif_reader.dart';
import '../gallery/gallery_tools.dart';
import '../gallery/markup_screen.dart';
import '../gallery/photo_info_sheet.dart';
import 'file_neighbors.dart';
import 'image_editor_screen.dart';
import 'viewer_chrome.dart';
import 'viewer_prefs.dart';

/// Image viewer: swipe left / right to open the next / previous picture of the same folder,
/// pinch or double-tap to zoom, tap once to hide / show the bars.
/// Top bar + bottom pill are chosen by the owner in Settings > Viewer toolbar.
class ImageViewerScreen extends ConsumerStatefulWidget {
  const ImageViewerScreen({super.key, required this.item, this.items});

  final FileItem item;

  /// When the pictures come from the Gallery (timeline / album) the viewer swipes through THIS list
  /// instead of the folder of [item].
  final List<FileItem>? items;

  @override
  ConsumerState<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends ConsumerState<ImageViewerScreen> {
  late List<FileItem> _items = widget.items ?? [widget.item];
  late int _index = _startIndex();
  late PageController _pc = PageController(initialPage: _index);
  bool _chrome = true;
  bool _zoomed = false;
  int _rev = 0;
  Timer? _slide;

  bool get _playing => _slide != null;

  int _startIndex() {
    final i = (widget.items ?? const <FileItem>[]).indexWhere((f) => f.path == widget.item.path);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    if (widget.items == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSiblings(widget.item.path));
    }
  }

  @override
  void dispose() {
    if (_slide != null) NativeBridge.instance.keepScreenOn(false);
    _slide?.cancel();
    _pc.dispose();
    super.dispose();
  }

  void _startSlideshow(int seconds) {
    if (_items.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A slideshow needs at least 2 pictures.')));
      return;
    }
    _slide?.cancel();
    NativeBridge.instance.keepScreenOn(true);
    setState(() {
      _chrome = false;
      _slide = Timer.periodic(Duration(seconds: seconds), (_) {
        if (!mounted) return;
        if (_index >= _items.length - 1) {
          _stopSlideshow();
        } else {
          _pc.nextPage(duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
        }
      });
    });
  }

  void _stopSlideshow() {
    _slide?.cancel();
    _slide = null;
    NativeBridge.instance.keepScreenOn(false);
    if (mounted) setState(() => _chrome = true);
  }

  void _toggleChrome() {
    if (_playing) {
      _stopSlideshow();
    } else {
      setState(() => _chrome = !_chrome);
    }
  }

  Future<void> _markup() async {
    final cur = _items[_index];
    final saved = await Navigator.of(context).push<bool>(fadeSlideRoute(MarkupScreen(path: cur.path)));
    if (saved == true && mounted) {
      await FileImage(File(cur.path)).evict();
      setState(() => _rev++);
      if (widget.items == null) await _loadSiblings(cur.path);
    }
  }

  /// Move the picture that is on the screen to the Trash (restorable for 30 days), then show the next one.
  Future<void> _trash() async {
    if (_playing) _stopSlideshow();
    final cur = _items[_index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: const Text('Move to Trash?'),
        content: Text('"${cur.name}" can be restored from the Trash within 30 days.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Move to Trash')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await moveToTrash(cur.path);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not move this picture to the Trash.')));
      return;
    }
    await ref.read(favoritesProvider.notifier).remove(cur.path);
    await ref.read(starredProvider.notifier).remove(cur.path);
    ref.invalidate(storageScanProvider);
    ref.invalidate(directoryListingProvider(p.dirname(cur.path)));
    galleryDirty.value++;
    messenger.showSnackBar(SnackBar(content: Text('"${cur.name}" moved to the Trash')));
    if (!mounted) return;
    if (_items.length <= 1) {
      navigator.pop();
      return;
    }
    final next = [..._items]..removeAt(_index);
    final idx = _index >= next.length ? next.length - 1 : _index;
    final old = _pc;
    setState(() {
      _items = next;
      _index = idx;
      _zoomed = false;
      _pc = PageController(initialPage: idx);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<void> _shareClean() async {
    final cur = _items[_index];
    final messenger = ScaffoldMessenger.of(context);
    final clean = await makePrivacyCopy(cur.path);
    final ok = await NativeBridge.instance.shareFiles([clean ?? cur.path]);
    if (!ok) {
      messenger.showSnackBar(const SnackBar(content: Text('Sharing is not available on this device yet.')));
    } else if (clean == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Only JPEG pictures can be cleaned. Shared as it is.')));
    }
  }

  Future<void> _loadSiblings(String keepPath) async {
    final list = await loadSiblings(ref, widget.item);
    if (!mounted) return;
    var idx = list.indexWhere((f) => f.path == keepPath);
    if (idx < 0) idx = 0;
    final old = _pc;
    setState(() {
      _items = list;
      _index = idx;
      _pc = PageController(initialPage: idx);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<void> _edit() async {
    final cur = _items[_index];
    final saved = await Navigator.of(context).push<bool>(fadeSlideRoute(ImageEditorScreen(path: cur.path)));
    if (saved == true && mounted) {
      await FileImage(File(cur.path)).evict();
      setState(() => _rev++);
      if (widget.items == null) await _loadSiblings(cur.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = _items[_index];
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom;
    // "previous / next file" is not needed here: the owner swipes instead
    const hide = {ViewerAction.neighbors, ViewerAction.info};

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              key: ValueKey('pages-${_items.length}'),
              controller: _pc,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
              itemCount: _items.length,
              onPageChanged: (i) => setState(() {
                _index = i;
                _zoomed = false;
              }),
              itemBuilder: (context, i) => _ZoomPage(
                key: ValueKey('${_items[i].path}#$_rev'),
                item: _items[i],
                onTap: _toggleChrome,
                onZoomChanged: (z) {
                  if (z != _zoomed && i == _index) setState(() => _zoomed = z);
                },
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_chrome,
              child: AnimatedOpacity(
                opacity: _chrome ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: Container(
                  padding: EdgeInsets.only(top: topPad, bottom: 18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC000000), Colors.transparent]),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: Row(
                      children: [
                        IconButton(color: Colors.white, icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop()),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(cur.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                              Text(
                                '${_index + 1} of ${_items.length}  -  ${formatSize(cur.size)}',
                                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(color: Colors.white, tooltip: 'Details', icon: const Icon(Icons.info_outline_rounded), onPressed: () => showPhotoInfo(context, cur)),
                        IconButton(color: Colors.white, tooltip: 'Move to Trash', icon: const Icon(Icons.delete_outline_rounded), onPressed: _trash),
                        PopupMenuButton<String>(
                          iconColor: Colors.white,
                          tooltip: 'More',
                          onSelected: (v) {
                            switch (v) {
                              case 's3':
                                _startSlideshow(3);
                              case 's5':
                                _startSlideshow(5);
                              case 's8':
                                _startSlideshow(8);
                              case 'markup':
                                _markup();
                              case 'clean':
                                _shareClean();
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'markup', child: ListTile(leading: Icon(Icons.draw_rounded), title: Text('Markup (draw, text, redact)'), contentPadding: EdgeInsets.zero)),
                            PopupMenuItem(value: 'clean', child: ListTile(leading: Icon(Icons.location_off_rounded), title: Text('Share without location'), contentPadding: EdgeInsets.zero)),
                            PopupMenuDivider(),
                            PopupMenuItem(value: 's3', child: ListTile(leading: Icon(Icons.slideshow_rounded), title: Text('Slideshow - 3 seconds'), contentPadding: EdgeInsets.zero)),
                            PopupMenuItem(value: 's5', child: ListTile(leading: Icon(Icons.slideshow_rounded), title: Text('Slideshow - 5 seconds'), contentPadding: EdgeInsets.zero)),
                            PopupMenuItem(value: 's8', child: ListTile(leading: Icon(Icons.slideshow_rounded), title: Text('Slideshow - 8 seconds'), contentPadding: EdgeInsets.zero)),
                          ],
                        ),
                        ViewerActions(item: cur, color: Colors.white, hide: hide, onEdit: _edit),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 18 + bottomPad,
            child: IgnorePointer(
              ignoring: !_chrome,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                offset: _chrome ? Offset.zero : const Offset(0, 1.5),
                child: AnimatedOpacity(
                  opacity: _chrome ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ViewerPill(item: cur, hide: hide, onEdit: _edit),
                      const SizedBox(width: 10),
                      Material(
                        color: const Color(0xE61E1E1E),
                        shape: const CircleBorder(side: BorderSide(color: Colors.white12)),
                        child: IconButton(color: const Color(0xFFFF8A80), tooltip: 'Move to Trash', icon: const Icon(Icons.delete_outline_rounded), onPressed: _trash),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One picture: pinch / double-tap zoom. Tells the parent when it is zoomed in.
class _ZoomPage extends StatefulWidget {
  const _ZoomPage({super.key, required this.item, required this.onTap, required this.onZoomChanged});

  final FileItem item;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomPage> createState() => _ZoomPageState();
}

class _ZoomPageState extends State<_ZoomPage> with SingleTickerProviderStateMixin {
  final _tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  Offset _tapAt = Offset.zero;

  @override
  void dispose() {
    _anim.dispose();
    _tc.dispose();
    super.dispose();
  }

  void _notify() => widget.onZoomChanged(_tc.value.getMaxScaleOnAxis() > 1.02);

  void _doubleTap() {
    final zoomedIn = _tc.value.getMaxScaleOnAxis() > 1.02;
    final begin = _tc.value.clone();
    final end = Matrix4.identity();
    if (!zoomedIn) {
      const s = 2.6;
      end
        ..translate(-_tapAt.dx * (s - 1), -_tapAt.dy * (s - 1))
        ..scale(s);
    }
    final tween = Matrix4Tween(begin: begin, end: end);
    final curve = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
    void tick() => _tc.value = tween.evaluate(curve);
    _anim
      ..reset()
      ..addListener(tick);
    _anim.forward().whenComplete(() {
      _anim.removeListener(tick);
      _notify();
    });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 8,
        onInteractionEnd: (_) => _notify(),
        child: SizedBox.expand(
          child: Image.file(
            File(widget.item.path),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('This image could not be decoded.', style: TextStyle(color: Colors.white70)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
