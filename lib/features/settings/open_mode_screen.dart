import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/widgets/bottom_safe.dart';
import '../preview/preview_prefs.dart';

/// Settings > "Open as preview": for HTML / SVG / Markdown choose what a tap shows first.
/// Off (default) = the code first, with a Preview button. On = the preview first, with a Code button.
class OpenModeScreen extends ConsumerWidget {
  const OpenModeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(previewFirstProvider);
    final notifier = ref.read(previewFirstProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final all = previewTypes.every((t) => on.contains(t.id));
    final some = on.isNotEmpty && !all;

    return Scaffold(
      appBar: AppBar(title: const Text('Open as preview')),
      body: ListView(
        padding: EdgeInsets.only(bottom: bottomInset(context) + 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Text(
              'Choose what you see first when you tap a file. Off = the code first (Preview button on top). '
              'On = the finished page / picture first, with a "Code" button to see and edit the code.',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
            ),
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: SwitchListTile(
              secondary: Icon(Icons.visibility_rounded, color: scheme.primary),
              title: const Text('Preview first for all', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(all ? 'All types open as preview' : (some ? 'Some types are on' : 'All types open as code')),
              value: all,
              onChanged: notifier.setAll,
            ),
          ),
          const SizedBox(height: 8),
          for (final t in previewTypes)
            SwitchListTile(
              secondary: Icon(_icon(t.id)),
              title: Text(t.label),
              subtitle: Text(on.contains(t.id) ? 'Preview first  -  ${t.hint}' : 'Code first  -  ${t.hint}'),
              value: on.contains(t.id),
              onChanged: (v) => notifier.set(t.id, v),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              'The preview works on Android and iOS. On other devices the code is always shown first.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  IconData _icon(String id) => switch (id) {
        'html' => Icons.language_rounded,
        'svg' => Icons.draw_rounded,
        _ => Icons.notes_rounded,
      };
}
