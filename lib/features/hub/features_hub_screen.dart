import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/platform_utils.dart';
import '../../shared/widgets/animations.dart';
import '../ads/native_ad_tile.dart';
import '../apps/apps_screen.dart';
import '../codestudio/code_studio_home.dart';
import '../dash/dash_screens.dart';
import '../files/application/files_providers.dart';
import '../files/presentation/safe_folder_screen.dart';
import '../files/presentation/trash_screen.dart';
import '../formats/supported_formats_screen.dart';
import '../gallery/gallery_screen.dart';
import '../gpscamera/gps_camera_screen.dart';
import '../music/music_library_screen.dart';
import '../packs/format_packs_screen.dart';
import '../recorder/recorder_screen.dart';
import '../settings/device_compat_screen.dart';
import '../settings/permissions_screen.dart';
import '../settings/themes_screen.dart';
import '../video/video_library_screen.dart';
import '../widgets/widgets_screen.dart';

/// One entry of the Features page.
class FeatureEntry {
  const FeatureEntry(this.icon, this.color, this.title, this.subtitle, this.builder, {this.androidOnly = false});

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget Function() builder;

  /// Shown only on Android (needs a phone camera, installed apps, home-screen widgets ...).
  final bool androidOnly;
}

class FeatureGroup {
  const FeatureGroup(this.title, this.entries);

  final String title;
  final List<FeatureEntry> entries;
}

/// Every feature that exists in the app today (session 37). Add a new feature here and it shows on the Features page.
/// Only REAL, working screens belong in this list: unfinished things are shown inside their own screen as "Coming".
final List<FeatureGroup> featureGroups = [
  FeatureGroup('Create & code', [
    FeatureEntry(Icons.code_rounded, const Color(0xFF6366F1), 'Code Studio', 'Editor, web preview, projects', () => const CodeStudioHome()),
  ]),
  FeatureGroup('Media', [
    FeatureEntry(Icons.photo_library_rounded, const Color(0xFFEC4899), 'Gallery', 'Photos, albums, editor', () => const GalleryScreen()),
    FeatureEntry(Icons.movie_rounded, const Color(0xFFF97316), 'Videos', 'Player, library', () => const VideoLibraryScreen()),
    FeatureEntry(Icons.music_note_rounded, const Color(0xFF8B5CF6), 'Music', 'Player, equalizer, editor', () => const MusicLibraryScreen()),
    FeatureEntry(Icons.mic_rounded, const Color(0xFF14B8A6), 'Voice Recorder', 'Record, clean up', () => const RecorderScreen()),
    FeatureEntry(Icons.photo_camera_rounded, const Color(0xFF0EA5E9), 'GPS Camera', 'Photos with place and time', () => const GpsCameraScreen(), androidOnly: true),
  ]),
  FeatureGroup('Share & manage', [
    FeatureEntry(Icons.bolt_rounded, const Color(0xFFA78BFA), 'Fyleon Dash', 'Send files, no internet', () => const DashHomeScreen()),
    FeatureEntry(Icons.apps_rounded, const Color(0xFF22C55E), 'Apps', 'Sizes, cache, APK files', () => const AppsScreen(), androidOnly: true),
    FeatureEntry(Icons.lock_rounded, const Color(0xFF4F46E5), 'Safe folder', 'PIN protected', () => const SafeFolderScreen()),
    FeatureEntry(Icons.delete_rounded, const Color(0xFF64748B), 'Trash', 'Restore deleted files', () => const TrashScreen()),
    FeatureEntry(Icons.widgets_rounded, const Color(0xFF7C3AED), 'Home widgets', 'Videos, Gallery, Music...', () => const WidgetsScreen(), androidOnly: true),
  ]),
  FeatureGroup('Formats & app', [
    FeatureEntry(Icons.description_rounded, const Color(0xFF0284C7), 'Supported formats', 'What Fyleon can open', () => const SupportedFormatsScreen()),
    FeatureEntry(Icons.extension_rounded, const Color(0xFFD97706), 'Format packs', 'Download extra formats', () => const FormatPacksScreen()),
    FeatureEntry(Icons.palette_rounded, const Color(0xFFDB2777), 'Themes', 'Free and premium', () => const ThemesScreen()),
    FeatureEntry(Icons.verified_user_rounded, const Color(0xFF16A34A), 'Permissions', 'See and change', () => const PermissionsScreen()),
    FeatureEntry(Icons.phone_android_rounded, const Color(0xFF475569), 'Device compatibility', 'What works on this device', () => const DeviceCompatScreen()),
  ]),
];

/// The "Features" tab: all features of Fyleon in one place (grid of cards).
class FeaturesHubScreen extends ConsumerWidget {
  const FeaturesHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    // The tab lives in an IndexedStack (built at start): load the ad only while the tab is really on screen.
    final visible = ref.watch(homeTabProvider) == 2;
    final columns = width >= 1100 ? 4 : (width >= 720 ? 3 : 2);
    final children = <Widget>[];
    var index = 0;
    var firstGroup = true;
    for (final g in featureGroups) {
      final entries = g.entries.where((e) => !e.androidOnly || isAndroid).toList();
      if (entries.isEmpty) continue;
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
        child: Text(g.title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ));
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: columns,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: width >= 720 ? 1.9 : 1.35,
          children: [for (final e in entries) _FeatureCard(entry: e, index: index++)],
        ),
      ));
      if (firstGroup) {
        if (visible) children.add(const NativeAdTile());
        firstGroup = false;
      }
    }
    children.add(const SizedBox(height: 24));
    return ListView(children: children);
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.entry, required this.index});

  final FeatureEntry entry;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: entry.color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.of(context).push(fadeSlideRoute(entry.builder())),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: entry.color.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(14)),
                child: Icon(entry.icon, color: entry.color),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(entry.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
