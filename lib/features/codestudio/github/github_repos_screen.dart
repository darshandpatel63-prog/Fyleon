import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/animations.dart';
import 'github_api.dart';
import 'github_connection.dart';
import 'github_errors.dart';
import 'github_repo_screen.dart';
import 'github_repos.dart';

/// My repositories (only the ones the Fyleon GitHub App may use) + create a new repository. No banner ad here.
class GitHubReposScreen extends ConsumerStatefulWidget {
  const GitHubReposScreen({super.key});

  @override
  ConsumerState<GitHubReposScreen> createState() => _GitHubReposScreenState();
}

class _GitHubReposScreenState extends ConsumerState<GitHubReposScreen> {
  List<GitHubRepo>? _repos;
  String? _error;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<GitHubInstallation>> _installations() async {
    var s = ref.read(githubConnectionProvider);
    if (!s.checkedInstallations) {
      await ref.read(githubConnectionProvider.notifier).verify();
      s = ref.read(githubConnectionProvider);
    }
    return s.installations;
  }

  Future<void> _load() async {
    setState(() {
      _repos = null;
      _error = null;
    });
    try {
      final inst = await _installations();
      if (inst.isEmpty) {
        if (mounted) setState(() => _error = 'Fyleon is not installed on any GitHub account yet. Go back and tap "Install Fyleon on GitHub".');
        return;
      }
      final list = await ref.read(githubReposProvider).list(inst);
      if (mounted) setState(() => _repos = list);
    } catch (e) {
      if (mounted) setState(() => _error = describeGitHubError(e));
    }
  }

  Future<void> _create() async {
    final s = ref.read(githubConnectionProvider);
    final orgs = s.installations.where((i) => i.accountType == 'Organization').toList();
    final nameC = TextEditingController();
    final descC = TextEditingController();
    var isPrivate = true;
    String? org; // null = my personal account
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('New repository'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nameC, autofocus: true, decoration: const InputDecoration(labelText: 'Name (letters, numbers, - _ .)')),
              TextField(controller: descC, decoration: const InputDecoration(labelText: 'Description (optional)')),
              if (orgs.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue: org,
                  decoration: const InputDecoration(labelText: 'Owner'),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text('${s.login} (personal)')),
                    for (final o in orgs) DropdownMenuItem<String?>(value: o.account, child: Text('${o.account} (organization)')),
                  ],
                  onChanged: (v) => setD(() => org = v),
                ),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Private'), subtitle: Text(isPrivate ? 'Only you (and people you invite) can see it' : 'PUBLIC: everyone on the internet can see it'), value: isPrivate, onChanged: (v) => setD(() => isPrivate = v)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final name = nameC.text.trim();
    if (name.isEmpty) return;
    final svc = ref.read(githubReposProvider);
    final owner = org ?? s.login;
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Text('Creating...')])));
    GitHubRepo? created;
    String? problem;
    try {
      created = await svc.create(name: name, owner: owner, org: org, description: descC.text.trim(), isPrivate: isPrivate);
    } catch (e) {
      problem = describeGitHubError(e);
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // progress dialog
    if (created == null) {
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(title: const Text('Could not create'), content: Text(problem ?? ''), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))]));
      return;
    }
    // Can Fyleon use it already? (always, with "All repositories"; with "Selected" GitHub may need the user to add it.)
    try {
      await svc.requireAccess(created.owner, created.name);
    } catch (_) {
      if (!mounted) return;
      final inst = s.installations.where((i) => i.account == created!.owner).firstOrNull ?? (s.installations.isEmpty ? null : s.installations.first);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Repository created'),
          content: Text('${created!.fullName} was created on GitHub, but Fyleon cannot use it yet because your installation allows only selected repositories. Add it on github.com (Repository access > select it), then come back and refresh.'),
          actions: [
            if (inst != null) TextButton(onPressed: () => launchUrl(Uri.parse(inst.manageUrl), mode: LaunchMode.externalApplication), child: const Text('Open access settings')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      _load();
      return;
    }
    await _load();
    if (mounted) await Navigator.of(context).push(fadeSlideRoute(GitHubRepoScreen(repo: created)));
  }

  @override
  Widget build(BuildContext context) {
    final list = _repos;
    final shown = list == null ? const <GitHubRepo>[] : list.where((r) => r.fullName.toLowerCase().contains(_filter.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('My repositories'), actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)]),
      floatingActionButton: list == null ? null : FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add_rounded), label: const Text('New repository')),
      body: SafeArea(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : Column(children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search repositories'), onChanged: (v) => setState(() => _filter = v))),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No repositories here yet. Tap "New repository", or add repositories to the Fyleon installation on github.com.', textAlign: TextAlign.center)))
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 90),
                              itemCount: shown.length,
                              itemBuilder: (ctx, i) {
                                final r = shown[i];
                                return ListTile(
                                  leading: Icon(r.isPrivate ? Icons.lock_rounded : Icons.public_rounded),
                                  title: Text(r.fullName, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: r.description.isEmpty ? null : Text(r.description, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  onTap: () => Navigator.of(context).push(fadeSlideRoute(GitHubRepoScreen(repo: r))),
                                );
                              },
                            ),
                    ),
                  ]),
      ),
    );
  }
}
