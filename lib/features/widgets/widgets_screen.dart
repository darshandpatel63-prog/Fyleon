import 'package:flutter/material.dart';

import '../../core/native/native_bridge.dart';
import 'widget_routes.dart';

/// Session 25: "Home widgets". Every widget shows the Fyleon logo and opens its feature with one tap.
/// "Add to home screen" asks the launcher (Android 8+); if the launcher refuses, the screen explains the manual way.
class WidgetsScreen extends StatelessWidget {
  const WidgetsScreen({super.key});

  Future<void> _add(BuildContext context, WidgetInfo w) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await NativeBridge.instance.pinWidget(w.name);
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? 'Confirm in the window that Android shows.'
          : 'This phone cannot add it from here. Long-press an empty place on the home screen > Widgets > Fyleon.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Home widgets')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Put a Fyleon widget on your home screen. One tap opens that feature directly. Widgets use no battery: they only show a picture.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          for (final w in fyleonWidgets)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                leading: SizedBox(width: 52, height: 52, child: Image.asset(w.asset, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.widgets_rounded))),
                title: Text(w.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(w.subtitle),
                trailing: FilledButton.tonal(onPressed: () => _add(context, w), child: const Text('Add')),
              ),
            ),
          const SizedBox(height: 6),
          Text('Or: long-press an empty place on the home screen > Widgets > Fyleon.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        ],
      ),
    );
  }
}
