import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ads/native_ad_tile.dart';
import '../../shared/widgets/animations.dart';
import '../ads/ad_service.dart';
import '../files/presentation/file_actions.dart';
import 'core/project_store.dart';
import 'core/project_tree.dart';
import 'folder_picker_screen.dart';
import 'github/github_connect_screen.dart';
import 'github/github_connection.dart';
import 'zipws/zip_workspace_screen.dart';
import 'workspace_screen.dart';

/// One line of the Code Studio status list.
class StudioItem {
  const StudioItem(this.title, this.detail, this.ready);

  final String title;
  final String detail;

  /// true = works today. false = planned (see CODE_STUDIO_PLAN.md); it is shown as "Coming", never as working.
  final bool ready;
}

/// Honest status list. Move an item to ready:true ONLY when the feature really works and is tested.
const studioItems = <StudioItem>[
  StudioItem('Code editor', 'Syntax colours, line numbers, undo/redo, find & replace, Problems panel', true),
  StudioItem('Web preview', 'HTML / CSS / JS / Markdown / SVG in phone, tablet, desktop view', true),
  StudioItem('Open any code file', 'From the file manager or the picker', true),
  StudioItem('Projects & many tabs', 'Open a folder as a project, explorer, up to 8 files in tabs, search in project', true),
  StudioItem('Older versions', 'A version is kept at every save; compare and restore (editor menu)', true),
  StudioItem('Split view, shortcuts, cursor pad', 'Two files side by side (wide screens), Ctrl/Cmd shortcuts, drag pad, bracket jump', true),
  StudioItem('Big files', 'Up to 4 MB open view-only; live checks off above 300 KB', true),
  StudioItem('Preview Studio', 'Whole-site preview (pages, links, /absolute paths), console with errors, auto reload, live preview beside the editor (wide screens)', true),
  StudioItem('Bug reporter', 'Project-wide problem list (JSON, brackets, HTML, Python, YAML, conflict markers, missing linked files), badges in the explorer, tap to jump to the line', true),
  StudioItem('ZIP workspace', 'Edit files inside a ZIP without extracting; safe save with backup; save as new ZIP; extract', true),
  StudioItem('GitHub connection', 'Sign in with a code (no password), permissions explained first, token in secure storage, disconnect + revoke guide', true),
  StudioItem('GitHub repositories', 'List, create (personal / organization), browse, edit + commit a file, branches, history, upload a project folder to a backup branch (preview first), download', true),
  StudioItem('GitHub Actions', 'Workflows, run with inputs, run history, jobs + steps, logs, error summary, cancel, re-run, artifacts, enable/disable, edit workflow file', true),
  StudioItem('Pull requests and issues', 'Lists, create, details, comments, labels, close / reopen, PR diff, checks, reviews, request review, merge (typed confirmation)', true),
  StudioItem('Releases and files', 'List, create (draft / pre-release), upload and download release files such as the APK, tags', true),
  StudioItem('Checks and deployments', 'Read-only: checks of the latest commit, deployments with status, environments', true),
  StudioItem('GitHub Actions', 'See runs and logs, start a workflow, download results', false),
  StudioItem('Fyleon Forge', 'Our own local workflows (.fyleon/forge/workflows/*.forge.yml): checked before running, permissions, inputs, live log, cancel, templates. Shell steps only on desktop', true),
  StudioItem('Fyleon Actions (local steps)', 'Ready-made steps: ZIP create / validate, local backup, checksums, JSON check, file copy', true),
  StudioItem('Fyleon Actions with GitHub', 'In Forge workflows: upload a backup to a branch, start a GitHub workflow, wait for it, download its result, create a release or issue (marked GITHUB, confirmation first)', true),
  StudioItem('Your own Fyleon Actions', 'Later: actions you write yourself', false),
  StudioItem('Terminal', 'Built-in commands (ls, cd, cat, cp, mv, rm to Trash, grep, find, tree ...) inside the project on phone and desktop; real system shell optional and asked first for dangerous commands', true),
];

/// Entry page of Fyleon Code Studio (phase CS0). It shows what works today and what is coming.
/// NO banner ad here or in the editor: a banner must never cover the place where the user writes code.
class CodeStudioHome extends ConsumerWidget {
  const CodeStudioHome({super.key});

  Future<void> _openProject(BuildContext context, WidgetRef ref, String path) async {
    if (!isProjectFolder(path)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This folder no longer exists.')));
      ref.read(recentProjectsProvider.notifier).remove(path);
      return;
    }
    final ads = ref.read(adServiceProvider);
    await Navigator.of(context).push(fadeSlideRoute(WorkspaceScreen(root: path)));
    ads.onFileClosed(); // interstitial (capped) only AFTER the workspace is closed
  }

  Future<void> _chooseProject(BuildContext context, WidgetRef ref) async {
    final path = await Navigator.of(context).push<String>(fadeSlideRoute(const FolderPickerScreen()));
    if (path == null || !context.mounted) return;
    await _openProject(context, ref, path);
  }

  Future<void> _openZip(BuildContext context) async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      return;
    }
    final path = picked?.path;
    if (path == null || !context.mounted) return;
    if (!path.toLowerCase().endsWith('.zip')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please choose a .zip file.')));
      return;
    }
    await Navigator.of(context).push(fadeSlideRoute(ZipWorkspaceScreen(path: path)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentProjectsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Code Studio')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(colors: [scheme.primaryContainer, scheme.tertiaryContainer]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Write, preview and build code', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
                  const SizedBox(height: 6),
                  const Text('Everything runs on your device. Nothing is sent anywhere unless you connect your own account.'),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: () => _chooseProject(context, ref),
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Open project folder'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(fadeSlideRoute(const GitHubConnectScreen())),
                      icon: const Icon(Icons.hub_rounded),
                      label: Text(ref.watch(githubConnectionProvider).status == GitHubStatus.connected ? 'GitHub: ${ref.watch(githubConnectionProvider).login}' : 'Connect GitHub'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openZip(context),
                      icon: const Icon(Icons.folder_zip_rounded),
                      label: const Text('Open a ZIP'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => pickAndOpenFile(context, ref),
                      icon: const Icon(Icons.file_open_rounded),
                      label: const Text('Open one file'),
                    ),
                  ]),
                ],
              ),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Recent projects', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              for (final path in recent)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.folder_rounded),
                  title: Text(projectNameOf(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(tooltip: 'Remove from list', icon: const Icon(Icons.close_rounded), onPressed: () => ref.read(recentProjectsProvider.notifier).remove(path)),
                  onTap: () => _openProject(context, ref, path),
                ),
            ],
            const SizedBox(height: 12),
            const NativeAdTile(),
            const SizedBox(height: 8),
            // Developer status list: only in debug builds. A release app must not show "Coming" items to users.
            if (kDebugMode) ...[
              Text('Status (debug builds only)', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final item in studioItems)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(item.ready ? Icons.check_circle_rounded : Icons.schedule_rounded, color: item.ready ? Colors.green : scheme.outline),
                  title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(item.detail),
                  trailing: item.ready ? null : const Text('Coming'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
