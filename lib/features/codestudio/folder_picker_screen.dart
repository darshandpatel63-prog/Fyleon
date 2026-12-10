import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../files/data/file_ops.dart';
import 'core/project_tree.dart';

/// Where the folder chooser starts: internal storage on Android, the home folder on desktop.
String defaultProjectsRoot() {
  const internal = '/storage/emulated/0';
  if (Directory(internal).existsSync()) return internal;
  return Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.current.path;
}

/// Small in-app folder chooser (returns the chosen folder path with Navigator.pop).
/// It lists folders only, one level at a time. Needs "all files access" on Android (same as the file manager).
class FolderPickerScreen extends StatefulWidget {
  const FolderPickerScreen({super.key, this.title = 'Choose a project folder'});

  final String title;

  @override
  State<FolderPickerScreen> createState() => _FolderPickerScreenState();
}

class _FolderPickerScreenState extends State<FolderPickerScreen> {
  late String _dir = defaultProjectsRoot();
  List<ProjectNode> _folders = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await listFolder(_dir);
      if (!mounted) return;
      setState(() {
        _folders = all.where((n) => n.isDir).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _folders = const [];
        _loading = false;
        _error = friendlyError(e).message;
      });
    }
  }

  void _go(String path) {
    _dir = path;
    _load();
  }

  Future<void> _newFolder() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'Folder name'), onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      final created = await createFolder(_dir, name);
      if (mounted) _go(created);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e).message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = p.dirname(_dir) == _dir;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [IconButton(tooltip: 'New folder', icon: const Icon(Icons.create_new_folder_rounded), onPressed: _newFolder)],
      ),
      body: SafeArea(
        child: Column(
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.folder_open_rounded),
              title: Text(_dir, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                      : ListView(
                          children: [
                            if (!atRoot) ListTile(leading: const Icon(Icons.arrow_upward_rounded), title: const Text('..'), onTap: () => _go(p.dirname(_dir))),
                            for (final f in _folders)
                              ListTile(leading: const Icon(Icons.folder_rounded), title: Text(f.name), onTap: () => _go(f.path)),
                            if (_folders.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No folders here.')),
                          ],
                        ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _error == null ? () => Navigator.pop(context, _dir) : null,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Use this folder'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
