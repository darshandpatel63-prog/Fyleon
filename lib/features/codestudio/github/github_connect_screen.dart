import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github_auth.dart';
import 'github_connection.dart';

/// Connect / check / disconnect GitHub. No banner ad here (account screen with sensitive actions).
class GitHubConnectScreen extends ConsumerStatefulWidget {
  const GitHubConnectScreen({super.key});

  @override
  ConsumerState<GitHubConnectScreen> createState() => _GitHubConnectScreenState();
}

class _GitHubConnectScreenState extends ConsumerState<GitHubConnectScreen> {
  String _accessId = 'private';
  bool _configured = true;

  @override
  void initState() {
    super.initState();
    loadGitHubClientId().then((id) {
      if (mounted) setState(() => _configured = id.isNotEmpty);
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
        content: const Text('The login is removed from this device. Your repositories are not changed.\n\nTo also cancel the permission on GitHub itself, open github.com > Settings > Applications and revoke Fyleon.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (ok == true) await ref.read(githubConnectionProvider.notifier).disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(githubConnectionProvider);
    final n = ref.read(githubConnectionProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final children = <Widget>[];

    if (!_configured) {
      children.add(Card(
        color: scheme.errorContainer,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('GitHub is not set up in this build yet.\n\n1. On github.com open Settings > Developer settings > OAuth Apps > New OAuth App.\n2. Tick "Enable Device Flow".\n3. Copy the Client ID into config/github.json (field clientId). The Client ID is not a secret. Never put a client secret or token there.\n4. Build the app again.'),
        ),
      ));
    }

    switch (s.status) {
      case GitHubStatus.connected:
        children.addAll([
          ListTile(leading: const Icon(Icons.check_circle_rounded, color: Colors.green), title: Text('Connected as ${s.login}'), subtitle: Text(s.scopes.isEmpty ? 'Permissions: not reported by GitHub' : 'Permissions: ${s.scopes.join(', ')}')),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: s.busy ? null : n.verify, icon: const Icon(Icons.verified_rounded), label: const Text('Check connection')),
            OutlinedButton.icon(onPressed: s.busy ? null : _confirmDisconnect, icon: const Icon(Icons.link_off_rounded), label: const Text('Disconnect')),
          ]),
          const SizedBox(height: 16),
          const Text('Fyleon never uploads anything by itself. Every backup or change shows exactly what will happen and asks first.'),
          const SizedBox(height: 12),
          TextButton(onPressed: () => _open('https://github.com/settings/applications'), child: const Text('Manage or revoke permissions on github.com')),
        ]);
      case GitHubStatus.connecting:
        final code = s.code;
        children.addAll([
          if (code == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())) else ...[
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
      case GitHubStatus.expired:
        children.addAll([
          const Text('Choose what Fyleon may do. You can change this later by connecting again.', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final a in githubAccessPresets)
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: a.id,
              groupValue: _accessId,
              onChanged: (v) => setState(() => _accessId = v ?? _accessId),
              title: Text(a.title),
              subtitle: Text('${a.allows}\nUsed for: ${a.neededFor}'),
            ),
          const SizedBox(height: 8),
          const Text('Your password is never seen by Fyleon. The login is kept in the secure storage of this phone (Android Keystore), never in files, logs or workflows. Fyleon talks only to github.com and api.github.com, and only when you tap something here.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _configured ? () => n.connect(accessById(_accessId)) : null, icon: const Icon(Icons.link_rounded), label: const Text('Connect to GitHub')),
        ]);
    }

    if (s.message != null) {
      children.insertAll(0, [Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(s.message!))), const SizedBox(height: 12)]);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('GitHub')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: children)),
    );
  }
}
