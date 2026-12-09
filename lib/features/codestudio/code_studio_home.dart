import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ads/native_ad_tile.dart';
import '../files/presentation/file_actions.dart';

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
  StudioItem('Projects & many tabs', 'Open a folder as a project, several files at once', false),
  StudioItem('ZIP workspace', 'Edit files inside a ZIP without extracting', false),
  StudioItem('Git & GitHub', 'Clone, commit, push, backup to your own repository', false),
  StudioItem('GitHub Actions', 'See runs and logs, start a workflow, download results', false),
  StudioItem('Fyleon Forge', 'Our own local workflows (.fyleon/forge/workflows/*.forge.yml)', false),
  StudioItem('Fyleon Actions', 'Ready-made backup, ZIP, checksum and build tasks', false),
  StudioItem('Terminal', 'Only when you open it; optional runtimes', false),
];

/// Entry page of Fyleon Code Studio (phase CS0). It shows what works today and what is coming.
/// NO banner ad here or in the editor: a banner must never cover the place where the user writes code.
class CodeStudioHome extends ConsumerWidget {
  const CodeStudioHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                  FilledButton.icon(
                    onPressed: () => pickAndOpenFile(context, ref),
                    icon: const Icon(Icons.file_open_rounded),
                    label: const Text('Open a code file'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const NativeAdTile(),
            const SizedBox(height: 8),
            Text('Status', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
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
        ),
      ),
    );
  }
}
