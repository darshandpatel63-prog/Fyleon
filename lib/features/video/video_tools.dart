import 'package:flutter/material.dart';

import 'video_models.dart';

/// Quick tool row of the video player (MX-Player style row under the top bar). Session 16 / Video v3.
/// The owner chooses which tools show and in which order: Player > "Customise tools" (also in Settings > Video player).
enum VideoTool {
  soundPicture('fx', 'Equalizer', Icons.equalizer_rounded),
  speed('speed', 'Speed', Icons.speed_rounded),
  screenshot('shot', 'Screenshot', Icons.photo_camera_rounded),
  audioOnly('bg', 'Background play', Icons.headphones_rounded),
  rotate('rotate', 'Rotate', Icons.screen_rotation_rounded),
  mute('mute', 'Mute', Icons.volume_off_rounded),
  abRepeat('ab', 'A-B repeat', Icons.repeat_on_rounded),
  night('night', 'Night mode', Icons.nightlight_round),
  mirror('mirror', 'Mirror', Icons.flip_rounded),
  flipVertical('vflip', 'Vertical flip', Icons.swap_vert_rounded),
  sleep('sleep', 'Sleep timer', Icons.bedtime_rounded),
  pip('pip', 'Pop-up window', Icons.picture_in_picture_alt_rounded),
  shuffle('shuffle', 'Shuffle', Icons.shuffle_rounded),
  repeat('repeat', 'Loop', Icons.repeat_rounded),
  playlist('queue', 'Playlist', Icons.queue_play_next_rounded);

  const VideoTool(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  static VideoTool? byId(String id) {
    for (final t in values) {
      if (t.id == id) return t;
    }
    return null;
  }
}

/// Pure (tested): stored ids -> tools, unknown ids dropped, duplicates removed, order kept.
List<VideoTool> toolsFromIds(List<String> ids) {
  final out = <VideoTool>[];
  for (final id in ids) {
    final t = VideoTool.byId(id);
    if (t != null && !out.contains(t)) out.add(t);
  }
  return out;
}

/// A-B repeat state (pure, tested). [a] / [b] are null until set.
class AbLoop {
  const AbLoop({this.a, this.b});

  final Duration? a;
  final Duration? b;

  bool get active => a != null && b != null;

  /// Tap 1 sets A, tap 2 sets B (B before A swaps them; too short = ignored), tap 3 clears.
  AbLoop tap(Duration now) {
    if (a == null) return AbLoop(a: now);
    if (b == null) {
      final x = a!;
      if ((now - x).abs() < const Duration(milliseconds: 500)) return this;
      return now > x ? AbLoop(a: x, b: now) : AbLoop(a: now, b: x);
    }
    return const AbLoop();
  }

  /// Where to jump when playback passed B (null = keep playing).
  Duration? jumpFor(Duration position) {
    if (!active) return null;
    return position >= b! ? a : null;
  }

  String label() => a == null ? 'A-B' : (b == null ? 'A-?' : 'A-B on');
}

/// Shows the "Customise tools" sheet: switch tools on / off and drag to reorder. Returns the new id list or null.
Future<List<String>?> showVideoToolsSheet(BuildContext context, List<String> current) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _ToolsSheet(initial: current),
  );
}

class _ToolsSheet extends StatefulWidget {
  const _ToolsSheet({required this.initial});

  final List<String> initial;

  @override
  State<_ToolsSheet> createState() => _ToolsSheetState();
}

class _ToolsSheetState extends State<_ToolsSheet> {
  late List<VideoTool> _on = toolsFromIds(widget.initial);
  late List<VideoTool> _all = [..._on, ...VideoTool.values.where((t) => !_on.contains(t))];

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * 0.75;
    return SizedBox(
      height: h,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text('Customise tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Tick the tools for the quick row. Drag the handle to change the order.', textAlign: TextAlign.center),
          ),
          Expanded(
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              onReorder: (from, to) {
                setState(() {
                  if (to > from) to--;
                  final t = _all.removeAt(from);
                  _all.insert(to, t);
                  _on = _all.where(_on.contains).toList();
                });
              },
              children: [
                for (var i = 0; i < _all.length; i++)
                  CheckboxListTile(
                    key: ValueKey(_all[i].id),
                    value: _on.contains(_all[i]),
                    secondary: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                    title: Row(children: [Icon(_all[i].icon, size: 20), const SizedBox(width: 12), Text(_all[i].label)]),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _on = _all.where((t) => t == _all[i] || _on.contains(t)).toList();
                      } else {
                        _on = _on.where((t) => t != _all[i]).toList();
                      }
                    }),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _on = toolsFromIds(defaultVideoTools);
                      _all = [..._on, ...VideoTool.values.where((t) => !_on.contains(t))];
                    }),
                    child: const Text('Reset'),
                  ),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: () => Navigator.pop(context, _on.map((t) => t.id).toList()), child: const Text('Apply')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
