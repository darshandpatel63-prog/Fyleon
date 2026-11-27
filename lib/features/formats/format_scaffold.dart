import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/remote/remote_settings.dart';
import '../ads/banner_ad_widget.dart';
import '../files/domain/file_item.dart';
import '../viewer/viewer_chrome.dart';

/// Shared frame of the session-18 format viewers: same top bar as the other viewers (star, heart, share... from
/// Settings > Viewer toolbar) and ONE small banner under the content (remote switch `ads.viewerBanner`).
/// The banner sits below the content (never on top of it) and above the Android navigation buttons.
/// [banner] = false for full-screen readers.
class FormatScaffold extends ConsumerWidget {
  const FormatScaffold({
    super.key,
    required this.item,
    required this.body,
    this.title,
    this.actions = const [],
    this.banner = true,
    this.bottom,
    this.floatingActionButton,
  });

  final FileItem item;
  final Widget body;
  final String? title;
  final List<Widget> actions;
  final bool banner;
  final PreferredSizeWidget? bottom;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showBanner = banner && ref.watch(remoteSettingsProvider.select((s) => s.viewerBannerEnabled));
    return Scaffold(
      appBar: AppBar(
        title: Text(title ?? item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: bottom,
        actions: [ViewerActions(item: item, leading: actions)],
      ),
      floatingActionButton: floatingActionButton,
      body: Column(
        children: [
          Expanded(child: body),
          if (showBanner) const SafeArea(top: false, child: Center(child: BannerAdWidget())),
        ],
      ),
    );
  }
}

/// Simple centred message (loading error, empty file...).
class FormatMessage extends StatelessWidget {
  const FormatMessage({super.key, required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Loads data off the UI isolate and shows a spinner / error. [load] must be a top-level or static function.
class FormatLoader<T> extends StatefulWidget {
  const FormatLoader({super.key, required this.load, required this.builder, this.errorText = 'This file could not be read.'});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  final String errorText;

  @override
  State<FormatLoader<T>> createState() => _FormatLoaderState<T>();
}

class _FormatLoaderState<T> extends State<FormatLoader<T>> {
  late Future<T> _f = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError || snap.data == null) {
          return FormatMessage(
            icon: Icons.error_outline_rounded,
            text: '${widget.errorText}\n${snap.error ?? ''}',
            action: OutlinedButton(onPressed: () => setState(() => _f = widget.load()), child: const Text('Try again')),
          );
        }
        return widget.builder(context, snap.data as T);
      },
    );
  }
}
