import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../files/domain/file_item.dart';
import '../files/domain/file_kind.dart';
import '../music/music_player_screen.dart';
import '../video/video_player_screen.dart';
import 'file_neighbors.dart';

/// Opens audio and video files.
/// - video: the full video player (gestures, subtitles, resume, queue...)
/// - audio (Session 25): the new Music player (cover art, queue of the songs in the same folder, 10 s buttons, speed,
///   background play, mini player in the library). The old single-file audio pane was replaced.
class MediaPlayerScreen extends ConsumerStatefulWidget {
  const MediaPlayerScreen({super.key, required this.item});

  final FileItem item;

  @override
  ConsumerState<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

class _MediaPlayerScreenState extends ConsumerState<MediaPlayerScreen> {
  List<FileItem>? _songs;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    if (widget.item.kind == FileKind.audio) _loadQueue();
  }

  Future<void> _loadQueue() async {
    List<FileItem> list;
    try {
      list = await loadSiblings(ref, widget.item);
    } catch (_) {
      list = [widget.item];
    }
    // a folder with thousands of songs: keep the queue to a sensible window around the song
    var i = list.indexWhere((f) => f.path == widget.item.path);
    if (i < 0) {
      list = [widget.item, ...list];
      i = 0;
    }
    if (list.length > 600) {
      final from = (i - 300).clamp(0, list.length - 600);
      list = list.sublist(from, from + 600);
      i = list.indexWhere((f) => f.path == widget.item.path);
    }
    if (!mounted) return;
    setState(() {
      _songs = list;
      _index = i < 0 ? 0 : i;
    });
  }

  @override
  Widget build(BuildContext context) {
    // videos have their own full player
    if (widget.item.kind != FileKind.audio) return VideoPlayerScreen(item: widget.item);
    final songs = _songs;
    if (songs == null) {
      return Scaffold(appBar: AppBar(title: Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis)), body: const Center(child: CircularProgressIndicator()));
    }
    return MusicPlayerScreen(songs: songs, index: _index);
  }
}
