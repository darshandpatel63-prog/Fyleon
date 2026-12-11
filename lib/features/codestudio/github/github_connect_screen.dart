import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github_api.dart';
import 'github_auth.dart';
import '../../../shared/widgets/animations.dart';
import 'github_connection.dart';
import 'github_repos_screen.dart';

/// What the app's permissions allow, in plain words (permission name -> what it means for the user).
const githubPermissionHelp = <String, String>{
  'metadata': 'See basic repository information',
  'contents': 'Read and change files, commits, branches, tags and releases',
  'actions': 'See and start GitHub Actions runs, read logs, download results',
  'workflows': 'Create and change files in .github/workflows/',
  'pull_requests': 'Read and create pull requests, comment, merge',
  'issues': 'Read and create issues, comment, labels',
  'administration': 'Rename repositories, change visibility and settings (deleting is never done by Fyleon)',
  'repository_creation': 'Create new repositories',
  'installation_repositories': 'Add or remove repositories in the Fyleon installation',
  'checks': 'See check results',
  'statuses': 'See commit statuses',
  'deployments': 'See deployments',
  'environments': 'See environments',
};

/// Connect / check / disconnect GitHub. No banner ad here (account screen with sensitive actions).
class GitHubConnectScreen extends ConsumerStatefulWidget {
  const GitHubConnectScreen({super.key});

  @override
  ConsumerState<GitHubConnectScreen> createState() => _GitHubConnectScreenState();
}

class _GitHubConnectScreenState extends ConsumerState<GitHubConnectScreen> {
  GitHubConfig _config = const GitHubConfig(clientId: 'loading');
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ref.read(githubConfigLoaderProvider)().then((c) {
      if (!mounted) return;
      setState(() {
        _config = c;
        _loaded = true;
      });
    });
  }

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Open this address in your browser: $url')));
    }
  }

  Future<void> _confirmDisconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect GitHub?'),
        content: const Text('The login is removed from this device. Your repositories are not changed.\n\nTo also remove the permission on GitHub itself, open github.com > Settings > Applications > Installed GitHub Apps and uninstall or revoke Fyleon.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (ok == true) await ref.read(githubConnectionProvider.notifier).disconnect();
  }

  Widget _installationCard(GitHubInstallation i) {
    final perms = i.permissions.entries.where((e) => e.value != 'none').toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${i.account} (${i.accountType == 'Organization' ? 'organization' : 'personal'})', style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(i.allRepositories ? 'Repository access: ALL repositories, including repositories you create later' : 'Repository access: only the repositories you selected'),
          const SizedBox(height: 8),
          for (final e in perms)
            Text('- ${githubPermissionHelp[e.key] ?? e.key} (${e.value})', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          TextButton(onPressed: () => _open(i.manageUrl), child: const Text('Change repository access on github.com')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(githubConnectionProvider);
    final n = ref.read(githubConnectionProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final children = <Widget>[];

    if (s.message != null) children.addAll([Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(s.message!))), const SizedBox(height: 12)]);

    if (_loaded && !_config.ready) {
      children.add(Card(
        color: scheme.errorContainer,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('GitHub is not set up in this build yet. The GitHub App must be registered and its public Client ID put into config/github.json (clientId). Steps: docs/GITHUB_APP_ARCHITECTURE.md, section "Registration".'),
        ),
      ));
    }

    switch (s.status) {
      case GitHubStatus.connected:
        children.addAll([
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.check_circle_rounded, color: Colors.green), title: Text('Connected as ${s.login}'), subtitle: const Text('Fyleon renews the login by itself. You do not need to connect again every few hours.')),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: s.busy ? null : n.verify, icon: const Icon(Icons.verified_rounded), label: const Text('Check connection')),
            OutlinedButton.icon(onPressed: s.busy ? null : _confirmDisconnect, icon: const Icon(Icons.link_off_rounded), label: const Text('Disconnect')),
          ]),
          const SizedBox(height: 16),
          if (!s.checkedInstallations) const Text('Tap "Check connection" to see where Fyleon is installed.'),
          if (s.checkedInstallations && s.installations.isEmpty) ...[
            const Text('Fyleon can only use repositories you give it. Install it on your GitHub account and choose "All repositories" or only the ones you select.'),
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: () => _open(_config.installUrl), icon: const Icon(Icons.add_circle_outline_rounded), label: const Text('Install Fyleon on GitHub')),
          ],
          if (s.installations.isNotEmpty) ...[
            FilledButton.icon(onPressed: () => Navigator.of(context).push(fadeSlideRoute(const GitHubReposScreen())), icon: const Icon(Icons.folder_copy_rounded), label: const Text('My repositories')),
            const SizedBox(height: 8),
          ],
          for (final i in s.installations) _installationCard(i),
          if (s.installations.isNotEmpty) TextButton(onPressed: () => _open(_config.installUrl), child: const Text('Install on another account or organization')),
          const SizedBox(height: 12),
          const Text('Fyleon never uploads anything by itself. Every backup or change shows exactly what will happen and asks first. Organization owners can restrict apps; Fyleon cannot bypass that.', style: TextStyle(fontSize: 12)),
        ]);
      case GitHubStatus.connecting:
        final code = s.code;
        children.addAll([
          if (code == null)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else ...[
            const Text('1. Open github.com/login/device\n2. Type this code\n3. Approve. This screen continues by itself.', style: TextStyle(fontSize: 15)),
            const SizedBox(height: 16),
            Center(child: SelectableText(code.userCode, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 4))),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(onPressed: () => _open(code.verificationUri), icon: const Icon(Icons.open_in_new_rounded), label: const Text('Open GitHub')),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code.userCode));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copied')));
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy code'),
              ),
            ]),
            const SizedBox(height: 16),
            const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          ],
          const SizedBox(height: 16),
          Center(child: TextButton(onPressed: n.cancel, child: const Text('Cancel'))),
        ]);
      case GitHubStatus.disconnected:
      case GitHubStatus.needsReconnect:
        children.addAll([
          const Text('Connect your GitHub account to use repositories, GitHub Actions, pull requests and issues from Fyleon.', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('What happens:\n1. You get a short code and type it on github.com. Your password is never seen by Fyleon.\n2. You install the Fyleon GitHub App and choose "All repositories" or only selected ones. You can change this any time on github.com.\n3. Fyleon keeps the login in the secure storage of this phone and renews it by itself. You connect only once.\n\nFyleon talks only to github.com and api.github.com, and only when you use a GitHub feature.', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _config.ready ? n.connect : null, icon: const Icon(Icons.link_rounded), label: Text(s.status == GitHubStatus.needsReconnect ? 'Connect again' : 'Connect to GitHub')),
        ]);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('GitHub')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: children)),
    );
  }
}
