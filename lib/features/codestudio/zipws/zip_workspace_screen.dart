import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/format.dart';
import '../../../shared/widgets/animations.dart';
import '../../editor/editor_screen.dart';
import '../../files/domain/file_item.dart';
import '../../files/presentation/file_actions.dart';
import '../bugs/problems_screen.dart';
import '../bugs/project_scan.dart';
import '../core/project_tree.dart';
import 'zip_workspace.dart';

/// Opens a ZIP as a virtual workspace: browse, edit text files, add / rename / delete, then save safely
/// (same ZIP with optional backup, a new ZIP, or extract to a folder). Nothing is extracted unless the user chooses so.
/// NO banner ad here (editing screen).
class ZipWorkspaceScreen extends ConsumerStatefulWidget {
  const ZipWorkspaceScreen({super.key, required this.path});

  final String path;

  @override
  ConsumerState<ZipWorkspaceScreen> createState() => _ZipWorkspaceScreenState();
}

class _ZipWorkspaceScreenState extends ConsumerState<ZipWorkspaceScreen> {
  ZipWorkspace? _ws;
  String? _error;
  String _cwd = ''; // folder inside the ZIP, "" = top, no trailing slash
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _ws = null;
    });
    try {
      final snap = await compute(loadZipSnapshot, widget.path);
      if (mounted) setState(() => _ws = ZipWorkspace(snap));
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'This file could not be read as a ZIP.');
    }
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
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

  String _inCwd(String name) => _cwd.isEmpty ? name.trim() : '$_cwd/${name.trim()}';

  /// Extracts one entry to a temp file (only this one), so the normal editor / viewers can work on it.
  Future<File> _tempFor(String entry) async {
    final base = await getTemporaryDirectory();
    final f = File(p.join(base.path, 'zipws', '${widget.path.hashCode.abs()}', entry));
    await f.parent.create(recursive: true);
    return f;
  }

  Future<void> _check() async {
    final target = await Navigator.of(context).push<ProblemTarget>(fadeSlideRoute(ProblemsScreen(
      title: 'Problems in ${p.basename(widget.path)}',
      run: () async => scanZipWorkspace(_ws!),
    )));
    if (target == null || !mounted) return;
    final bytes = _ws!.read(target.path);
    if (bytes == null) return;
    await _open(ZipNode(name: p.posix.basename(target.path), path: target.path, isDir: false, size: bytes.length, change: ZipChange.none), line: target.line);
  }

  Future<void> _open(ZipNode n, {int? line}) async {
    final ws = _ws!;
    if (n.isDir) {
      setState(() => _cwd = n.path);
      return;
    }
    final bytes = ws.read(n.path);
    if (bytes == null) return;
    final tmp = await _tempFor(n.path);
    await tmp.writeAsBytes(bytes);
    if (!mounted) return;
    if (isEditableName(n.name) && bytes.length <= 1536 * 1024) {
      await Navigator.of(context).push(fadeSlideRoute(EditorScreen(path: tmp.path, goToLine: line)));
      if (!mounted) return;
      final after = await tmp.readAsBytes();
      if (!listEquals(after, bytes)) {
        try {
          ws.write(n.path, after);
          setState(() {});
        } catch (e) {
          _toast(e is FormatException ? e.message : 'Could not keep the change.');
        }
      }
    } else {
      final item = FileItem.tryFromPath(tmp.path);
      if (item != null) await openFile(context, ref, item); // read-only viewer
    }
    try {
      await tmp.delete();
    } catch (_) {}
  }

  Future<void> _newFile() async {
    final name = await _ask('New text file', 'Name, e.g. notes.txt');
    if (name == null || name.trim().isEmpty) return;
    try {
      _ws!.write(_inCwd(name), const <int>[]);
      setState(() {});
    } on FormatException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _newFolder() async {
    final name = await _ask('New folder', 'Folder name');
    if (name == null || name.trim().isEmpty) return;
    try {
      _ws!.makeDir(_inCwd(name));
      setState(() {});
    } on FormatException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _addFromDevice() async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      _toast('Could not open the file picker.');
      return;
    }
    final path = picked?.path;
    if (picked == null || path == null) return;
    try {
      final f = File(path);
      if (await f.length() > 40 * 1024 * 1024) {
        _toast('That file is too big to add (limit 40 MB).');
        return;
      }
      final target = _inCwd(p.basename(path));
      if (_ws!.exists(target)) {
        final ok = await _confirm('Replace file?', '$target already exists in the ZIP. Replace it with the new file?', 'Replace');
        if (!ok) return;
      }
      _ws!.write(target, await f.readAsBytes());
      setState(() {});
    } on FormatException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Could not read that file.');
    }
  }

  Future<void> _rename(ZipNode n) async {
    final name = await _ask('Rename', 'New name', initial: n.name);
    if (name == null || name.trim().isEmpty || name.trim() == n.name) return;
    final parent = p.posix.dirname(n.path);
    final target = parent == '.' ? name.trim() : '$parent/${name.trim()}';
    try {
      _ws!.rename(n.path, target);
      setState(() {});
    } on FormatException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _delete(ZipNode n) async {
    final ok = await _confirm('Delete from the ZIP?', '${n.name}${n.isDir ? ' and everything inside it' : ''} will be removed from the ZIP when you save. The original file stays untouched until then.', 'Delete');
    if (!ok) return;
    _ws!.delete(n.path);
    setState(() {
      if (!_ws!.dirPaths.contains(_cwd)) _cwd = '';
    });
  }

  // ------------------------------------------------------------ saving

  Future<void> _saveFlow() async {
    final ws = _ws!;
    final sum = ws.summary();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: const Text('Save changes', style: TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(sum.isEmpty ? 'No changes yet' : sum.text)),
          if (!sum.isEmpty) ...[
            ListTile(leading: const Icon(Icons.save_rounded), title: const Text('Update this ZIP'), subtitle: const Text('Replaces the file safely (a backup copy is made first)'), onTap: () => Navigator.pop(ctx, 'same')),
            ListTile(leading: const Icon(Icons.save_as_rounded), title: const Text('Save as a new ZIP'), subtitle: const Text('The original stays untouched'), onTap: () => Navigator.pop(ctx, 'new')),
          ],
          ListTile(leading: const Icon(Icons.unarchive_rounded), title: const Text('Extract to a folder'), subtitle: const Text('Writes the current files into a new folder next to the ZIP'), onTap: () => Navigator.pop(ctx, 'extract')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'same':
        await _saveSame(sum);
      case 'new':
        await _saveNew();
      case 'extract':
        await _extract();
    }
  }

  Future<void> _saveSame(ZipChangeSummary sum) async {
    final ok = await _confirm(
      'Update ${p.basename(widget.path)}?',
      '${sum.text}.\n\nThe new ZIP is built and checked first. A backup copy of the current ZIP is kept in Fyleon backups. Only then is the file replaced.',
      'Update ZIP',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final snap = _ws!.toSnapshot();
      final bytes = await compute(encodeZip, snap);
      final support = await getApplicationSupportDirectory();
      final backup = await saveZipInPlace(widget.path, bytes, snap, backupDir: p.join(support.path, 'zip_backups'));
      // The saved file is now the new original: reload so "changed" marks start fresh.
      await _load();
      _toast(backup.isEmpty ? 'ZIP updated.' : 'ZIP updated. Backup: ${p.basename(backup)}');
    } on FormatException catch (e) {
      _toast('${e.message} The original ZIP was not changed.');
    } catch (_) {
      _toast('Could not save. The original ZIP was not changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveNew() async {
    final base = p.basenameWithoutExtension(widget.path);
    final name = await _ask('Save as new ZIP', 'File name', initial: '$base-edited.zip');
    if (name == null || name.trim().isEmpty || !mounted) return;
    var clean = p.basename(name.trim());
    if (!clean.toLowerCase().endsWith('.zip')) clean = '$clean.zip';
    setState(() => _busy = true);
    try {
      final snap = _ws!.toSnapshot();
      final bytes = await compute(encodeZip, snap);
      await saveZipAs(p.join(p.dirname(widget.path), clean), bytes, snap);
      _toast('Saved $clean next to the original.');
    } on FormatException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Could not save the new ZIP.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _extract() async {
    final base = p.join(p.dirname(widget.path), p.basenameWithoutExtension(widget.path));
    var dir = base;
    var i = 2;
    while (Directory(dir).existsSync()) {
      dir = '$base ($i)';
      i++;
    }
    setState(() => _busy = true);
    try {
      final n = _ws!.extractTo(dir);
      _toast('Extracted $n files to ${p.basename(dir)}');
    } catch (e) {
      _toast(e is FormatException ? e.message : 'Could not extract.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final ws = _ws;
    final changed = ws != null && ws.hasChanges;
    return PopScope(
      canPop: !changed && _cwd.isEmpty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_cwd.isNotEmpty) {
          setState(() => _cwd = p.posix.dirname(_cwd) == '.' ? '' : p.posix.dirname(_cwd));
          return;
        }
        final nav = Navigator.of(context);
        final leave = await _confirm('Leave without saving?', 'You have unsaved changes in this ZIP.', 'Discard and leave');
        if (leave && mounted) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(p.basename(widget.path), maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (ws != null) IconButton(tooltip: 'Check for problems', icon: const Icon(Icons.bug_report_outlined), onPressed: _check),
            if (ws != null) IconButton(tooltip: 'Save', icon: Icon(Icons.save_rounded, color: changed ? Theme.of(context).colorScheme.primary : null), onPressed: _busy ? null : _saveFlow),
          ],
        ),
        floatingActionButton: ws == null
            ? null
            : PopupMenuButton<String>(
                tooltip: 'Add',
                onSelected: (v) {
                  switch (v) {
                    case 'file':
                      _newFile();
                    case 'folder':
                      _newFolder();
                    case 'device':
                      _addFromDevice();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'file', child: Text('New text file')),
                  PopupMenuItem(value: 'folder', child: Text('New folder')),
                  PopupMenuItem(value: 'device', child: Text('Add a file from the phone')),
                ],
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, shape: BoxShape.circle),
                  child: const Icon(Icons.add_rounded),
                ),
              ),
        body: SafeArea(child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
    final ws = _ws;
    if (ws == null) return const Center(child: CircularProgressIndicator());
    final nodes = ws.children(_cwd);
    final sum = ws.summary();
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 3),
        ListTile(
          dense: true,
          leading: _cwd.isEmpty ? const Icon(Icons.folder_zip_rounded) : IconButton(icon: const Icon(Icons.arrow_upward_rounded), onPressed: () => setState(() => _cwd = p.posix.dirname(_cwd) == '.' ? '' : p.posix.dirname(_cwd))),
          title: Text(_cwd.isEmpty ? '/' : '/$_cwd'),
          subtitle: Text(sum.isEmpty ? 'No changes' : 'Unsaved: ${sum.text}'),
        ),
        const Divider(height: 1),
        Expanded(
          child: nodes.isEmpty
              ? const Center(child: Text('Empty folder. Tap + to add something.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: nodes.length,
                  itemBuilder: (ctx, i) {
                    final n = nodes[i];
                    return ListTile(
                      leading: Icon(n.isDir ? Icons.folder_rounded : Icons.description_outlined),
                      title: Text('${n.name}${n.change == ZipChange.none ? '' : (n.change == ZipChange.added ? '  (new)' : '  (changed)')}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: n.isDir ? null : Text(formatSize(n.size)),
                      onTap: () => _open(n),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) => v == 'rename' ? _rename(n) : _delete(n),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Rename')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
