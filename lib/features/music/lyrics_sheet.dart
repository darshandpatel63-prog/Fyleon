import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../viewer/audio_engine.dart';
import 'lyrics_logic.dart';

/// Session 31: shows the lyrics of a song from its ".lrc" file. Synced lyrics follow the music; tap a line to jump there.
Future<void> showLyricsSheet(BuildContext context, String songPath, String title) async {
  Lyrics? lyrics;
  try {
    final f = File(lrcPathFor(songPath));
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      lyrics = parseLrc(const Utf8Decoder(allowMalformed: true).convert(bytes));
    }
  } catch (_) {}
  if (!context.mounted) return;
  if (lyrics == null || lyrics.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.lyrics_outlined),
        title: const Text('No lyrics found'),
        content: Text('Put a lyrics file next to the song with the same name and ".lrc" at the end, for example:\n\n${lrcPathFor(songPath).split('/').last}'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _LyricsView(lyrics: lyrics!, title: title),
  );
}

class _LyricsView extends StatefulWidget {
  const _LyricsView({required this.lyrics, required this.title});

  final Lyrics lyrics;
  final String title;

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  final _keys = <GlobalKey>[];
  int _last = -2;

  @override
  void initState() {
    super.initState();
    _keys.addAll(List.generate(widget.lyrics.lines.length, (_) => GlobalKey()));
  }

  void _follow(int index) {
    if (index == _last || index < 0 || index >= _keys.length) return;
    _last = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _keys[index].currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = widget.lyrics.lines;
    final player = AudioEngine.instance.player;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
            Expanded(
              child: StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (context, snap) {
                  final cur = widget.lyrics.synced ? currentLyricIndex(lines, snap.data ?? Duration.zero) : -1;
                  _follow(cur);
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
                    child: Column(
                      children: [
                        for (var i = 0; i < lines.length; i++)
                          InkWell(
                            key: _keys[i],
                            onTap: lines[i].time == null ? null : () => player.seek(lines[i].time!),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Text(
                                lines[i].text.isEmpty ? ' ' : lines[i].text,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: i == cur ? 21 : 17,
                                  fontWeight: i == cur ? FontWeight.w800 : FontWeight.w400,
                                  color: !widget.lyrics.synced || i == cur ? scheme.onSurface : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
