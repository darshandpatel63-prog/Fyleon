import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../editor/editor_screen.dart';
import '../preview/preview_screen.dart';
import '../files/data/file_ops.dart';
import '../files/data/trash_service.dart';
import '../files/domain/file_item.dart';
import '../files/presentation/file_actions.dart';
import '../../shared/widgets/animations.dart';
import 'zipws/zip_workspace_screen.dart';
import 'forge/forge_screen.dart';
import 'terminal/terminal_screen.dart';
import 'bugs/problems_screen.dart';
import 'bugs/project_scan.dart';
import 'core/open_tabs.dart';
import 'core/project_search.dart';
import 'core/project_store.dart';
import 'core/project_tree.dart';

/// Code Studio workspace for ONE project folder: explorer (lazy, folder by folder), several editor tabs,
/// search in project. Nothing runs in the background; search runs only when the user taps it.
/// NO banner ad here: a banner must never cover the place where code is written.
class WorkspaceScreen extends ConsumerStatefulWidget {
  const WorkspaceScreen({super.key, required this.root});

  final String root;

  @override
  ConsumerState<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends ConsumerState<WorkspaceScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _tabs = OpenTabs();
  final _dirty = <String>{};
  final _expanded = <String>{};
  final _children = <String, List<ProjectNode>>{};
  final _loadingDirs = <String>{};
  bool _showHidden = false;

  /// Split view (wide screens only): this open file is shown beside the active tab.
  String? _splitPath;

  /// Wide screens: the saved page of the active HTML/Markdown/SVG file is shown beside the editor and reloads itself after every save.
  bool _livePreview = false;

  /// Last bug check (badges in the explorer) and the line the editor of each tab should jump to.
  ProjectReport? _report;
  final _goTo = <String, ({int line, int token})>{};
  int _jumpToken = 0;

  String? get _effectiveSplit {
    final s = _splitPath;
    if (s == null || s == _tabs.activePath || !_tabs.paths.contains(s)) return null;
    return s;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(recentProjectsProvider.notifier).add(widget.root);
    });
    _expand(widget.root);
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  // ------------------------------------------------------------ explorer data

  Future<void> _expand(String dir) async {
    if (_loadingDirs.contains(dir)) return;
    _loadingDirs.add(dir);
    try {
      final list = await listFolder(dir, showHidden: _showHidden);
      if (!mounted) return;
      setState(() {
        _children[dir] = list;
        _expanded.add(dir);
      });
    } catch (e) {
      _toast(friendlyError(e).message);
    } finally {
      _loadingDirs.remove(dir);
    }
  }

  Future<void> _refreshAll() async {
    final open = _expanded.toList();
    _children.clear();
    for (final d in open) {
      if (Directory(d).existsSync()) await _expand(d);
    }
  }

  void _toggle(ProjectNode n) {
    if (_expanded.contains(n.path)) {
      setState(() => _expanded.remove(n.path));
    } else {
      _expand(n.path);
    }
  }

  // ------------------------------------------------------------ files

  Future<void> _openNode(ProjectNode n) async {
    if (n.isDir) return _toggle(n);
    if (n.name.toLowerCase().endsWith('.zip')) {
      await Navigator.of(context).push(fadeSlideRoute(ZipWorkspaceScreen(path: n.path)));
      if (mounted) await _refreshAll();
      return;
    }
    if (isEditableName(n.name) && n.size <= editorViewLimitBytes) {
      final ok = _tabs.open(n.path);
      if (!ok) {
        _toast('Close a tab first (8 files can be open at once).');
        return;
      }
      setState(() {});
      return;
    }
    final item = FileItem.tryFromPath(n.path);
    if (item == null) return;
    await openFile(context, ref, item);
  }

  /// Opens a file from the report and jumps to the line.
  Future<void> _openAt(String path, int line) async {
    final size = File(path).existsSync() ? File(path).lengthSync() : 0;
    await _openNode(ProjectNode(path: path, name: p.basename(path), isDir: false, size: size));
    if (!_tabs.paths.contains(path)) return;
    setState(() => _goTo[path] = (line: line, token: ++_jumpToken));
  }

  Future<void> _bugCheck() async {
    final target = await Navigator.of(context).push<ProblemTarget>(fadeSlideRoute(ProblemsScreen(
      title: 'Problems in ${projectNameOf(widget.root)}',
      run: () => compute(scanProjectOnDisk, widget.root),
      onReport: (r) {
        if (mounted) setState(() => _report = r);
      },
    )));
    if (target == null || !mounted) return;
    await _openAt(p.join(widget.root, target.path), target.line);
  }

  /// (errors, warnings) of a file, or of everything inside a folder, from the last bug check.
  (int, int) _badge(ProjectNode n) {
    final r = _report;
    if (r == null) return (0, 0);
    final rel = p.relative(n.path, from: widget.root).replaceAll('\\', '/');
    var e = 0;
    var w = 0;
    for (final f in r.files) {
      if (f.path == rel || (n.isDir && f.path.startsWith('$rel/'))) {
        e += f.errors;
        w += f.warnings;
      }
    }
    return (e, w);
  }

  Future<void> _closeTab(String path) async {
    if (_dirty.contains(path)) {
      final ok = await _confirm('Close without saving?', '${p.basename(path)} has unsaved changes. Use the Save button first, or discard them.', 'Discard');
      if (!ok) return;
    }
    setState(() {
      _dirty.remove(path);
      _goTo.remove(path);
      _tabs.close(path);
    });
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return r ?? false;
  }

  Future<String?> _ask(String title, String hint, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _create(String dir, {required bool folder}) async {
    final name = await _ask(folder ? 'New folder' : 'New file', folder ? 'Folder name' : 'File name, e.g. index.html');
    if (name == null || name.trim().isEmpty) return;
    try {
      final path = folder ? await createFolder(dir, name) : await createFile(dir, name);
      await _expand(dir);
      if (!folder && mounted) {
        final node = ProjectNode(path: path, name: p.basename(path), isDir: false, size: 0);
        await _openNode(node);
      }
    } catch (e) {
      _toast(friendlyError(e).message);
    }
  }

  Future<void> _rename(ProjectNode n) async {
    if (_dirty.any((d) => d == n.path || d.startsWith('${n.path}${p.separator}'))) {
      _toast('Save the open file first, then rename.');
      return;
    }
    final name = await _ask('Rename', 'New name', initial: n.name);
    if (name == null || name.trim().isEmpty || name.trim() == n.name) return;
    try {
      final to = await renameEntity(n.path, name);
      setState(() {
        if (n.isDir) {
          _tabs.closeUnder(n.path, p.separator);
          _expanded.removeWhere((e) => e == n.path || e.startsWith('${n.path}${p.separator}'));
        } else {
          _tabs.rename(n.path, to);
        }
      });
      await _refreshAll();
    } catch (e) {
      _toast(friendlyError(e).message);
    }
  }

  /// Delete = move to the Fyleon Trash (30 days, restore from Files > Trash). Never a permanent delete here.
  Future<void> _delete(ProjectNode n) async {
    final ok = await _confirm('Move to Trash?', '${n.name}${n.isDir ? ' and everything inside it' : ''} will be moved to the Trash. You can restore it for 30 days.', 'Move to Trash');
    if (!ok) return;
    try {
      await moveToTrash(n.path);
      setState(() {
        final gone = _tabs.closeUnder(n.path, p.separator);
        _dirty.removeAll(gone);
        _expanded.removeWhere((e) => e == n.path || e.startsWith('${n.path}${p.separator}'));
      });
      await _refreshAll();
      _toast('Moved to Trash');
    } catch (e) {
      _toast(friendlyError(e).message);
    }
  }

  // ------------------------------------------------------------ preview

  bool get _canPreviewActive {
    final a = _tabs.activePath;
    if (a == null) return false;
    const ok = {'.html', '.htm', '.svg', '.md', '.markdown'};
    return ok.contains(p.extension(a).toLowerCase());
  }

  /// Opens the Preview Studio for the active file with the project folder as the site root.
  /// Unsaved text: use the Preview button inside the editor (it shows what you typed).
  void _previewActive() {
    final a = _tabs.activePath;
    if (a == null) return;
    if (_dirty.contains(a)) _toast('Unsaved changes are not shown here. Save first, or use the editor Preview button.');
    Navigator.of(context).push(fadeSlideRoute(PreviewScreen(path: a, root: widget.root)));
  }

  // ------------------------------------------------------------ search

  Future<void> _search() async {
    final hit = await showModalBottomSheet<SearchHit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _SearchSheet(root: widget.root),
    );
    if (hit == null || !mounted) return;
    await _openNode(ProjectNode(path: hit.path, name: p.basename(hit.path), isDir: false, size: 0));
    _toast('${p.basename(hit.path)}: line ${hit.line}');
  }

  // ------------------------------------------------------------ UI

  Widget _explorerRows() {
    final rows = <Widget>[];
    void add(String dir, int depth) {
      for (final n in _children[dir] ?? const <ProjectNode>[]) {
        final open = _expanded.contains(n.path);
        rows.add(_NodeRow(
          node: n,
          depth: depth,
          open: open,
          active: n.path == _tabs.activePath,
          dirty: _dirty.contains(n.path),
          badge: _badge(n),
          onTap: () {
            _openNode(n);
            if (!n.isDir) _scaffoldKey.currentState?.closeDrawer();
          },
          onAction: (a) {
            switch (a) {
              case 'file':
                _create(n.isDir ? n.path : p.dirname(n.path), folder: false);
              case 'folder':
                _create(n.isDir ? n.path : p.dirname(n.path), folder: true);
              case 'rename':
                _rename(n);
              case 'delete':
                _delete(n);
            }
          },
        ));
        if (n.isDir && open) add(n.path, depth + 1);
      }
    }

    add(widget.root, 0);
    if (rows.isEmpty) rows.add(const Padding(padding: EdgeInsets.all(24), child: Text('This project is empty. Tap + to create a file.')));
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: rows);
  }

  Widget _explorerPanel() => Column(
        children: [
          ListTile(
            dense: true,
            title: Text(projectNameOf(widget.root), style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'New file', icon: const Icon(Icons.note_add_rounded), onPressed: () => _create(widget.root, folder: false)),
              IconButton(tooltip: 'New folder', icon: const Icon(Icons.create_new_folder_rounded), onPressed: () => _create(widget.root, folder: true)),
              IconButton(
                tooltip: _showHidden ? 'Hide hidden files' : 'Show hidden files',
                icon: Icon(_showHidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                onPressed: () {
                  setState(() => _showHidden = !_showHidden);
                  _refreshAll();
                },
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(child: _explorerRows()),
        ],
      );

  Future<void> _toggleSplit() async {
    if (_effectiveSplit != null) {
      setState(() => _splitPath = null);
      return;
    }
    final others = _tabs.paths.where((x) => x != _tabs.activePath).toList();
    if (others.isEmpty) {
      _toast('Open a second file first.');
      return;
    }
    if (others.length == 1) {
      setState(() => _splitPath = others.first);
      return;
    }
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Show beside this file'),
        children: [for (final o in others) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, o), child: Text(p.basename(o)))],
      ),
    );
    if (pick != null && mounted) setState(() => _splitPath = pick);
  }

  Widget _tabStrip() {
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return SizedBox(
      height: 44,
      child: Row(children: [
        Expanded(child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final path in _tabs.paths)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
              child: InputChip(
                selected: path == _tabs.activePath || path == _effectiveSplit,
                label: Text('${p.basename(path)}${_dirty.contains(path) ? ' *' : ''}'),
                onPressed: () => setState(() {
                  if (path == _effectiveSplit) _splitPath = _tabs.activePath; // swap the two sides
                  _tabs.open(path);
                }),
                onDeleted: () => _closeTab(path),
                deleteIconColor: scheme.onSurfaceVariant,
              ),
            ),
        ],
        )),
        if (wide && _canPreviewActive)
          IconButton(
            tooltip: _livePreview ? 'Close live preview' : 'Live preview beside the editor',
            icon: Icon(_livePreview ? Icons.visibility_off_rounded : Icons.visibility_rounded),
            onPressed: () => setState(() => _livePreview = !_livePreview),
          ),
        if (wide)
          IconButton(
            tooltip: _effectiveSplit == null ? 'Split view' : 'Close split view',
            icon: Icon(_effectiveSplit == null ? Icons.vertical_split_rounded : Icons.close_fullscreen_rounded),
            onPressed: _toggleSplit,
          ),
      ]),
    );
  }

  Widget _editorArea() {
    if (_tabs.paths.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Open a file from the explorer.\nSwipe from the left edge or tap the folder icon.', textAlign: TextAlign.center)));
    }
    return Column(
      children: [
        _tabStrip(),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final live = w >= 700 && _livePreview && _canPreviewActive;
              final split = (w >= 700 && !live) ? _effectiveSplit : null; // split view only on wide screens
              final half = w / 2;
              final active = _tabs.activePath;
              return Stack(
                children: [
                  // Every open editor stays mounted (keeps its text and undo); hidden ones are Offstage.
                  for (final path in _tabs.paths)
                    Positioned(
                      key: ValueKey(path),
                      top: 0,
                      bottom: 0,
                      left: split != null && path == split ? half + 0.5 : 0,
                      width: (split != null && (path == split || path == active)) || (live && path == active) ? half - 0.5 : w,
                      child: Offstage(
                        offstage: !(path == active || path == split),
                        child: EditorScreen(
                          path: path,
                          embedded: true,
                          previewRoot: widget.root,
                          goToLine: _goTo[path]?.line,
                          goToToken: _goTo[path]?.token ?? 0,
                          onDirtyChanged: (d) => setState(() => d ? _dirty.add(path) : _dirty.remove(path)),
                        ),
                      ),
                    ),
                  if (live && active != null)
                    Positioned(
                      key: const ValueKey('live-preview'),
                      top: 0,
                      bottom: 0,
                      left: half + 0.5,
                      width: half - 0.5,
                      child: PreviewScreen(key: ValueKey('live-$active'), path: active, root: widget.root, embedded: true),
                    ),
                  if (split != null || live) Positioned(top: 0, bottom: 0, left: half - 0.5, width: 1, child: ColoredBox(color: Theme.of(context).colorScheme.outlineVariant)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return PopScope(
      canPop: _dirty.isEmpty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        final leave = await _confirm('Leave without saving?', '${_dirty.length} file(s) have unsaved changes.', 'Discard and leave');
        if (leave && mounted) nav.pop();
      },
      child: Scaffold(
        key: _scaffoldKey,
        appBar: AppBar(
          title: Text(projectNameOf(widget.root), maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: 'Terminal', icon: const Icon(Icons.terminal_rounded), onPressed: () => Navigator.of(context).push(fadeSlideRoute(TerminalScreen(root: widget.root)))),
            IconButton(tooltip: 'Fyleon Forge (local workflows)', icon: const Icon(Icons.bolt_rounded), onPressed: () => Navigator.of(context).push(fadeSlideRoute(ForgeScreen(root: widget.root)))),
            IconButton(tooltip: 'Check project for problems', icon: const Icon(Icons.bug_report_outlined), onPressed: _bugCheck),
            if (_canPreviewActive) IconButton(tooltip: 'Preview (saved file)', icon: const Icon(Icons.play_circle_outline_rounded), onPressed: _previewActive),
            IconButton(tooltip: 'Search in project', icon: const Icon(Icons.search_rounded), onPressed: _search),
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _refreshAll),
          ],
        ),
        drawer: wide ? null : Drawer(child: SafeArea(child: _explorerPanel())),
        body: SafeArea(
          child: wide
              ? Row(children: [SizedBox(width: 290, child: _explorerPanel()), const VerticalDivider(width: 1), Expanded(child: _editorArea())])
              : _editorArea(),
        ),
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({required this.node, required this.depth, required this.open, required this.active, required this.dirty, required this.badge, required this.onTap, required this.onAction});

  final ProjectNode node;
  final int depth;
  final bool open;
  final bool active;
  final bool dirty;
  final (int, int) badge;
  final VoidCallback onTap;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: active ? scheme.primaryContainer.withValues(alpha: 0.5) : null,
        padding: EdgeInsets.fromLTRB(12.0 + depth * 16, 0, 0, 0),
        height: 40,
        child: Row(
          children: [
            Icon(node.isDir ? (open ? Icons.folder_open_rounded : Icons.folder_rounded) : Icons.description_outlined, size: 20, color: node.isDir ? scheme.primary : scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text('${node.name}${dirty ? ' *' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (badge.$1 > 0 || badge.$2 > 0)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Text(
                  badge.$1 > 0 ? '${badge.$1}' : '${badge.$2}',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: badge.$1 > 0 ? scheme.error : Colors.orange),
                ),
              ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              onSelected: onAction,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'file', child: Text('New file')),
                PopupMenuItem(value: 'folder', child: Text('New folder')),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'delete', child: Text('Move to Trash')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.root});

  final String root;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _c = TextEditingController();
  List<SearchHit> _hits = const [];
  bool _busy = false;
  bool _done = false;
  int _gen = 0;

  @override
  void dispose() {
    _gen++; // cancels a running search
    _c.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final gen = ++_gen;
    setState(() {
      _busy = true;
      _done = false;
    });
    final hits = await searchProject(widget.root, _c.text, cancelled: () => gen != _gen);
    if (!mounted || gen != _gen) return;
    setState(() {
      _hits = hits;
      _busy = false;
      _done = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _c,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: 'Search text in all project files', prefixIcon: const Icon(Icons.search_rounded), suffixIcon: _busy ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))) : null),
                onSubmitted: (_) => _run(),
              ),
            ),
            if (_done) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(_hits.isEmpty ? 'No results' : '${_hits.length} result(s)${_hits.length >= 200 ? ' (first 200)' : ''}')),
            Expanded(
              child: ListView.builder(
                itemCount: _hits.length,
                itemBuilder: (ctx, i) {
                  final h = _hits[i];
                  return ListTile(
                    dense: true,
                    title: Text(h.text, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${p.relative(h.path, from: widget.root)}:${h.line}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(context, h),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
