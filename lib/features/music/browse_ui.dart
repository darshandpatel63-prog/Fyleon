import 'package:flutter/material.dart';

import '../../shared/widgets/animations.dart';
import '../../shared/widgets/empty_state.dart';
import 'browse_logic.dart';
import 'music_logic.dart';
import 'music_player_screen.dart';

/// Session 32: list of albums or artists; tap opens the songs of that group.
class SongGroupList extends StatelessWidget {
  const SongGroupList({super.key, required this.groups, required this.icon, required this.emptyTitle});

  final List<SongGroup> groups;
  final IconData icon;
  final String emptyTitle;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return EmptyState(icon: icon, title: emptyTitle);
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return ListTile(
          leading: CircleAvatar(backgroundColor: scheme.secondaryContainer, child: Icon(icon, color: scheme.onSecondaryContainer)),
          title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: g.isUnknown ? scheme.onSurfaceVariant : null)),
          subtitle: Text(groupLine(g), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(fadeSlideRoute(SongGroupScreen(group: g))),
        );
      },
    );
  }
}

/// The songs of one album or artist, with Play and Shuffle.
class SongGroupScreen extends StatelessWidget {
  const SongGroupScreen({super.key, required this.group});

  final SongGroup group;

  void _play(BuildContext context, int index, {bool shuffle = false}) {
    Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: [for (final s in group.songs) s.item], index: index, shuffle: shuffle)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(child: FilledButton.icon(icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play'), onPressed: () => _play(context, 0))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.shuffle_rounded), label: const Text('Shuffle'), onPressed: () => _play(context, 0, shuffle: true))),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 6), child: Text(groupLine(group), style: TextStyle(color: scheme.onSurfaceVariant))),
          for (var i = 0; i < group.songs.length; i++)
            ListTile(
              leading: SizedBox(width: 28, child: Center(child: Text(group.songs[i].trackNo?.toString() ?? '${i + 1}', style: TextStyle(color: scheme.onSurfaceVariant)))),
              title: Text(group.songs[i].displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([if (group.songs[i].artist != null) group.songs[i].artist!, if (group.songs[i].album != null) group.songs[i].album!].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _play(context, i),
            ),
        ],
      ),
    );
  }
}
