import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/native/native_bridge.dart';
import '../../core/storage/prefs.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../ads/banner_ad_widget.dart';
import '../ads/native_media_ad.dart';
import '../files/application/collections_providers.dart';
import '../editor/audio_editor_screen.dart';
import '../files/domain/file_item.dart';
import '../viewer/audio_engine.dart';
import '../viewer/viewer_prefs.dart';
import 'eq_logic.dart';
import 'eq_sheet.dart';
import 'lyrics_sheet.dart';
import 'music_logic.dart';
import 'playlist_ui.dart';
import 'music_prefs.dart';

/// Session 25: the music player (blueprint section 4).
/// Layout: toolbar - [large native ad, optional] - centre media tile (cover art, never blank) - song info -
/// [large native ad, optional] - seek bar - centred row [10s back] [Play/Pause] [10s forward] - speed / repeat / shuffle - banner.
/// Seek bar, buttons and banner are PINNED at the bottom; only the middle part scrolls, so no ad can ever cover a control.
/// Music keeps playing when this screen is closed (the library shows a mini player).
class MusicPlayerScreen extends ConsumerStatefulWidget {
  const MusicPlayerScreen({super.key, required this.songs, required this.index, this.startAt, this.shuffle = false});

  final List<FileItem> songs;
  final int index;

  /// Where to start in the first song ("Continue" after a restart).
  final Duration? startAt;

  /// Start with shuffle switched on (playlists: "Shuffle").
  final bool shuffle;

  @override
  ConsumerState<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends ConsumerState<MusicPlayerScreen> with WidgetsBindingObserver {
  final AudioPlayer _p = AudioEngine.instance.player;
  StreamSubscription<int?>? _indexSub;
  int _current = 0;
  AudioTags? _tags;
  String? _error;
  bool _ready = false;
  double _speed = 1.0;
  double? _drag;
  double _pitch = 1.0;
  bool _skipSilence = false;
  AbLoop _ab = AbLoop.none;
  StreamSubscription<Duration>? _posSub;
  Timer? _saveTimer;
  Timer? _routeTimer;

  FileItem get _item => widget.songs[_current.clamp(0, widget.songs.length - 1)];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _current = widget.index.clamp(0, widget.songs.length - 1);
    _init();
  }

  Future<void> _init() async {
    try {
      final paths = [for (final s in widget.songs) s.path];
      final engine = AudioEngine.instance;
      final same = listEquals(engine.queuePaths, paths) && _p.currentIndex == widget.index && _p.audioSource != null;
      if (!same) {
        // the song being opened gets its cover on the lock screen (covers of the other songs are not read in advance: that would be slow)
        final cover = await coverUriFor(widget.songs[widget.index.clamp(0, widget.songs.length - 1)].path);
        await engine.loadQueue(
          [
            for (var i = 0; i < widget.songs.length; i++)
              QueueSong(path: widget.songs[i].path, title: titleFromFileName(widget.songs[i].name), artUri: i == widget.index ? cover : null),
          ],
          widget.index,
          start: widget.startAt,
        );
        unawaited(_p.play());
      }
      if (!mounted) return;
      _current = _p.currentIndex ?? widget.index;
      _speed = _p.speed;
      unawaited(AudioEngine.instance.applyEq(ref.read(eqProvider)));
      AudioEngine.instance.setFadeSeconds(ref.read(fadeBetweenProvider));
      AudioEngine.instance.enableWidgetUpdates();
      AudioEngine.instance.enableAutoSave(ref.read(sharedPrefsProvider));
      if (widget.shuffle) unawaited(_p.setShuffleModeEnabled(true));
      _posSub = _p.positionStream.listen((pos) {
        final to = _ab.seekTarget(pos);
        if (to != null) _p.seek(to);
      });
      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveQueue());
      // headphones / Bluetooth plugged or unplugged: the equalizer follows the output when the owner asked for separate settings
      _routeTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
        final r = audioRouteFromName(await NativeBridge.instance.audioRoute());
        if (mounted) await ref.read(eqProvider.notifier).routeChanged(r);
      });
      unawaited(NativeBridge.instance.audioRoute().then((n) => ref.read(eqProvider.notifier).routeChanged(audioRouteFromName(n))));
      setState(() => _ready = true);
      _onSong(_current, count: !same);
      _indexSub = _p.currentIndexStream.listen((i) {
        if (i == null || !mounted || i == _current) return;
        setState(() {
          _current = i;
          _ab = AbLoop.none;
        });
        _onSong(i, count: true);
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'This audio file could not be played on this device.\n$e');
    }
  }

  Future<void> _onSong(int i, {required bool count}) async {
    if (i < 0 || i >= widget.songs.length) return;
    final path = widget.songs[i].path;
    if (count) unawaited(ref.read(musicStatsProvider.notifier).played(path));
    final t = await MusicMetaCache.instance.tags(path);
    if (mounted && widget.songs[_current.clamp(0, widget.songs.length - 1)].path == path) setState(() => _tags = t);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // the owner switched "Background play" off: pause when the app is left
    if (state == AppLifecycleState.paused && !ref.read(backgroundPlayProvider)) _p.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveQueue();
    _posSub?.cancel();
    _saveTimer?.cancel();
    _routeTimer?.cancel();
    _indexSub?.cancel();
    // the song keeps playing: the player screen is only a view of the shared engine
    super.dispose();
  }

  // ------------------------------------------------------------------ actions

  /// Remembers where the music is (queue, song, position) so Fyleon can offer "Continue" after a restart.
  void _saveQueue() {
    if (!_ready || widget.songs.isEmpty) return;
    try {
      ref.read(savedQueueProvider.notifier).save(SavedQueue(
            paths: [for (final s in widget.songs) s.path],
            index: _p.currentIndex ?? _current,
            positionMs: _p.position.inMilliseconds,
          ));
    } catch (_) {}
  }

  void _toggle(PlayerState? st) {
    if (st?.processingState == ProcessingState.completed) {
      _p.seek(Duration.zero, index: 0);
      _p.play();
    } else {
      (st?.playing ?? false) ? _p.pause() : _p.play();
    }
  }

  /// Queue ("Up next"): all songs of this queue, the playing one marked; tap = jump there.
  void _showQueue() {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: StreamBuilder<int?>(
            stream: _p.currentIndexStream,
            builder: (context, snap) {
              final cur = snap.data ?? _current;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Align(alignment: Alignment.centerLeft, child: Text('Queue · ${widget.songs.length} songs', style: Theme.of(context).textTheme.titleMedium))),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: widget.songs.length,
                      itemBuilder: (context, i) {
                        final it = widget.songs[i];
                        final playing = i == cur;
                        return ListTile(
                          dense: true,
                          selected: playing,
                          leading: playing ? Icon(Icons.equalizer_rounded, color: scheme.primary) : SizedBox(width: 24, child: Center(child: Text('${i + 1}', style: TextStyle(color: scheme.onSurfaceVariant)))),
                          title: Text(MusicMetaCache.instance.tagsNow(it.path)?.title ?? titleFromFileName(it.name), maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () {
                            _p.seek(Duration.zero, index: i);
                            _p.play();
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Soft transition between songs: seconds of fade out / fade in (0 = off).
  void _showFadeBetween() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final secs = ref.watch(fadeBetweenProvider);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(alignment: Alignment.centerLeft, child: Text('Fade between songs', style: Theme.of(ctx).textTheme.titleLarge)),
                  Row(
                    children: [
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: 10,
                          divisions: 10,
                          value: secs.toDouble(),
                          label: fadeSecondsLabel(secs),
                          onChanged: (v) {
                            ref.read(fadeBetweenProvider.notifier).set(v.round());
                            AudioEngine.instance.setFadeSeconds(v.round());
                          },
                        ),
                      ),
                      SizedBox(width: 48, child: Text(fadeSecondsLabel(secs), textAlign: TextAlign.end)),
                    ],
                  ),
                  Text('Each song fades out at its end and the next one fades in: a soft transition. It is not an overlap of two songs.', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 12)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Speed and pitch sliders.
  void _showSpeedPitch() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [Expanded(child: Text('Speed and pitch', style: Theme.of(ctx).textTheme.titleLarge)), TextButton(onPressed: () {
                  _p.setSpeed(1.0);
                  _p.setPitch(1.0);
                  setState(() {
                    _speed = 1.0;
                    _pitch = 1.0;
                  });
                  setSheet(() {});
                }, child: const Text('Reset'))]),
                Row(children: [const SizedBox(width: 56, child: Text('Speed')), Expanded(child: Slider(min: 0.5, max: 2.0, divisions: 30, value: _speed.clamp(0.5, 2.0).toDouble(), label: speedLabel(_speed), onChanged: (v) {
                  _p.setSpeed(v);
                  setState(() => _speed = v);
                  setSheet(() {});
                })), SizedBox(width: 52, child: Text(speedLabel(_speed), textAlign: TextAlign.end))]),
                Row(children: [const SizedBox(width: 56, child: Text('Pitch')), Expanded(child: Slider(min: 0.7, max: 1.4, divisions: 14, value: _pitch.clamp(0.7, 1.4).toDouble(), label: speedLabel(_pitch), onChanged: (v) {
                  _p.setPitch(v);
                  setState(() => _pitch = v);
                  setSheet(() {});
                })), SizedBox(width: 52, child: Text(speedLabel(_pitch), textAlign: TextAlign.end))]),
                Text('Pitch changes how high or low the voice sounds without changing the speed.', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _share() async {
    final ok = await NativeBridge.instance.shareFiles([_item.path]);
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sharing is not available here.')));
  }

  void _cycleLoop(LoopMode m) => _p.setLoopMode(switch (m) { LoopMode.off => LoopMode.all, LoopMode.all => LoopMode.one, LoopMode.one => LoopMode.off });

  void _showInfo() {
    final now = DateTime.now();
    final rec = ref.read(musicStatsProvider).of(_item.path);
    final storeMs = ref.read(mediaDatesProvider).valueOrNull?[_item.path];
    final added = addedTimeOf(_item, rec, now, storeMs: storeMs);
    final t = _tags;
    final rows = <(String, String)>[
      ('File name', _item.name),
      ('Folder', _item.path.substring(0, _item.path.length - _item.name.length)),
      ('Size', formatSize(_item.size)),
      if (t != null && t.durationMs > 0) ('Duration', clock(t.duration)),
      if (t?.title != null) ('Title', t!.title!),
      if (t?.artist != null) ('Artist', t!.artist!),
      if (t?.album != null) ('Album', t!.album!),
      if (t?.genre != null) ('Genre', t!.genre!),
      if (t?.year != null) ('Year', t!.year!),
      if (t != null && bitrateLabel(t.bitrate).isNotEmpty) ('Bitrate', bitrateLabel(t.bitrate)),
      if (t != null && sampleRateLabel(t.sampleRate).isNotEmpty) ('Sample rate', sampleRateLabel(t.sampleRate)),
      if (t != null && channelsLabel(t.channels).isNotEmpty) ('Channels', channelsLabel(t.channels)),
      if (t?.codec != null) ('Codec', t!.codec!),
      ('Added', '${fullDateTime(added.time)}\n${sourceLabel(added.source)}'),
      ('File modified', fullDateTime(_item.modified)),
      if (rec?.lastPlayedMs != null) ('Last played', fullDateTime(DateTime.fromMillisecondsSinceEpoch(rec!.lastPlayedMs!))),
      if ((rec?.playCount ?? 0) > 0) ('Played', '${rec!.playCount} time${rec.playCount == 1 ? '' : 's'}'),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Text('Song details', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 108, child: Text(r.$1, style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant))),
                      Expanded(child: SelectableText(r.$2)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remote = ref.watch(remoteSettingsProvider);
    final fav = ref.watch(favoritesProvider).contains(_item.path);
    final title = _tags?.title ?? titleFromFileName(_item.name);
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17)),
        actions: [
          IconButton(
            tooltip: fav ? 'Remove from favorites' : 'Add to favorites',
            icon: Icon(fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: fav ? Colors.redAccent : null),
            onPressed: () => ref.read(favoritesProvider.notifier).toggle(_item.path),
          ),
          IconButton(
            tooltip: 'Equalizer',
            icon: Icon(Icons.equalizer_rounded, color: ref.watch(eqProvider).enabled ? scheme.primary : null),
            onPressed: () => showEqSheet(context),
          ),
          IconButton(tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: _share),
          IconButton(tooltip: 'Details', icon: const Icon(Icons.info_outline_rounded), onPressed: _showInfo),
          PopupMenuButton<int>(
            tooltip: 'More',
            onSelected: (v) {
              switch (v) {
                case 0:
                  AudioEngine.instance.sleepIn(const Duration(minutes: 15));
                case 1:
                  AudioEngine.instance.sleepIn(const Duration(minutes: 30));
                case 2:
                  AudioEngine.instance.sleepIn(const Duration(minutes: 60));
                case 3:
                  AudioEngine.instance.sleepAfterThisSong();
                case 4:
                  AudioEngine.instance.cancelSleep();
                case 5:
                  _p.pause();
                  Navigator.of(context).push(fadeSlideRoute(AudioEditorScreen(item: _item)));
                case 6:
                  showAddToPlaylist(context, ref, [_item.path]);
                case 7:
                  _showSpeedPitch();
                case 9:
                  _showFadeBetween();
                case 10:
                  AudioEngine.instance.sleepAfterSongs(2);
                case 11:
                  AudioEngine.instance.sleepAfterSongs(3);
                case 12:
                  AudioEngine.instance.sleepAfterSongs(5);
                case 8:
                  setState(() => _skipSilence = !_skipSilence);
                  _p.setSkipSilenceEnabled(_skipSilence);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 6, child: Text('Add to playlist')),
              const PopupMenuItem(value: 5, child: Text('Edit audio (trim, fade, volume)')),
              const PopupMenuDivider(),
              const PopupMenuItem(enabled: false, child: Text('Sleep timer')),
              const PopupMenuItem(value: 0, child: Text('Stop in 15 min')),
              const PopupMenuItem(value: 1, child: Text('Stop in 30 min')),
              const PopupMenuItem(value: 2, child: Text('Stop in 60 min')),
              const PopupMenuItem(value: 3, child: Text('Stop after this song')),
              const PopupMenuItem(value: 10, child: Text('Stop after 2 songs')),
              const PopupMenuItem(value: 11, child: Text('Stop after 3 songs')),
              const PopupMenuItem(value: 12, child: Text('Stop after 5 songs')),
              if (AudioEngine.instance.sleepNote.value != null) const PopupMenuItem(value: 4, child: Text('Turn sleep timer off')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 7, child: Text('Speed and pitch...')),
              CheckedPopupMenuItem(value: 8, checked: _skipSilence, child: const Text('Skip silence')),
              const PopupMenuItem(value: 9, child: Text('Fade between songs...')),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : !_ready
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, c) {
                    // the optional centre ad counts as one of the (at most two) large native ads
                    final slots = (playerNativeSlots(height: c.maxHeight, configuredMax: remote.musicNativeSlots) - (remote.musicCenterNativeEnabled ? 1 : 0)).clamp(0, 2);
                    return Column(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                if (slots >= 1) const NativeMediaAd(key: ValueKey('music-native-top')),
                                const SizedBox(height: 10),
                                remote.musicCenterNativeEnabled ? _CenterAdOrArt(path: _item.path, tags: _tags) : _ArtTile(path: _item.path, tags: _tags),
                                ValueListenableBuilder<String?>(
                                  valueListenable: AudioEngine.instance.sleepNote,
                                  builder: (context, note, _) => _SongInfo(item: _item, tags: _tags, note: note, scheme: scheme),
                                ),
                                if (slots >= 2) const NativeMediaAd(key: ValueKey('music-native-bottom')),
                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                        ),
                        _controls(scheme),
                        if (remote.musicBannerEnabled) const BottomSafe(child: BannerAdWidget()) else const BottomSafe(child: SizedBox(height: 4)),
                      ],
                    );
                  },
                ),
    );
  }

  Widget _controls(ColorScheme scheme) {
    return StreamBuilder<PlayerState>(
      stream: _p.playerStateStream,
      builder: (context, stateSnap) {
        final st = stateSnap.data;
        final playing = (st?.playing ?? false) && st?.processingState != ProcessingState.completed;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // seek bar: position - slider - total
              StreamBuilder<Duration>(
                stream: _p.positionStream,
                builder: (context, posSnap) {
                  final dur = _p.duration ?? _tags?.duration ?? Duration.zero;
                  final total = dur.inMilliseconds <= 0 ? 1 : dur.inMilliseconds;
                  final pos = (posSnap.data ?? Duration.zero).inMilliseconds.clamp(0, total);
                  final shown = _drag ?? pos.toDouble();
                  return Row(
                    children: [
                      SizedBox(width: 46, child: Text(clock(Duration(milliseconds: shown.round())), style: const TextStyle(fontSize: 12.5))),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: total.toDouble(),
                          value: shown.clamp(0, total.toDouble()).toDouble(),
                          onChanged: (x) => setState(() => _drag = x),
                          onChangeEnd: (x) {
                            _p.seek(Duration(milliseconds: x.round()));
                            setState(() => _drag = null);
                          },
                        ),
                      ),
                      SizedBox(width: 46, child: Text(clock(dur), textAlign: TextAlign.end, style: const TextStyle(fontSize: 12.5))),
                    ],
                  );
                },
              ),
              // centred transport row
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Back 10 seconds',
                    iconSize: 40,
                    icon: const Icon(Icons.replay_10_rounded),
                    onPressed: () => _p.seek(seekBy(_p.position, -10, _p.duration ?? Duration.zero)),
                  ),
                  const SizedBox(width: 18),
                  IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    iconSize: 52,
                    padding: const EdgeInsets.all(14),
                    icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    onPressed: () => _toggle(st),
                  ),
                  const SizedBox(width: 18),
                  IconButton(
                    tooltip: 'Forward 10 seconds',
                    iconSize: 40,
                    icon: const Icon(Icons.forward_10_rounded),
                    onPressed: () => _p.seek(seekBy(_p.position, 10, _p.duration ?? Duration.zero)),
                  ),
                ],
              ),
              // A-B repeat, lyrics, queue
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  ActionChip(avatar: const Icon(Icons.flag_rounded, size: 16), label: const Text('A'), onPressed: () => setState(() => _ab = _ab.setA(_p.position))),
                  ActionChip(avatar: const Icon(Icons.flag_outlined, size: 16), label: const Text('B'), onPressed: () => setState(() => _ab = _ab.setB(_p.position))),
                  ActionChip(
                    avatar: const Icon(Icons.lyrics_outlined, size: 16),
                    label: const Text('Lyrics'),
                    onPressed: () => showLyricsSheet(context, _item.path, _tags?.title ?? titleFromFileName(_item.name)),
                  ),
                  ActionChip(avatar: const Icon(Icons.queue_music_rounded, size: 16), label: const Text('Queue'), onPressed: _showQueue),
                  Text(_ab.label(), style: TextStyle(fontSize: 12.5, color: _ab.active ? scheme.primary : scheme.onSurfaceVariant, fontWeight: _ab.active ? FontWeight.w700 : FontWeight.w400)),
                  if (_ab.a != null) IconButton(tooltip: 'Clear A-B', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => _ab = AbLoop.none)),
                ],
              ),
              // shuffle - previous - speed - next - repeat
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  StreamBuilder<bool>(
                    stream: _p.shuffleModeEnabledStream,
                    builder: (context, s) {
                      final on = s.data ?? false;
                      return IconButton(
                        tooltip: on ? 'Shuffle on' : 'Shuffle off',
                        icon: Icon(Icons.shuffle_rounded, color: on ? scheme.primary : null),
                        onPressed: () => _p.setShuffleModeEnabled(!on),
                      );
                    },
                  ),
                  IconButton(tooltip: 'Previous song', icon: const Icon(Icons.skip_previous_rounded), onPressed: widget.songs.length > 1 ? _p.seekToPrevious : null),
                  PopupMenuButton<double>(
                    tooltip: 'Playback speed',
                    initialValue: _speed,
                    onSelected: (s) {
                      setState(() => _speed = s);
                      _p.setSpeed(s);
                    },
                    itemBuilder: (_) => [for (final s in musicSpeeds) PopupMenuItem(value: s, child: Text('${s}x'))],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: scheme.outlineVariant)),
                      child: Text('${_speed}x', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  IconButton(tooltip: 'Next song', icon: const Icon(Icons.skip_next_rounded), onPressed: widget.songs.length > 1 ? _p.seekToNext : null),
                  StreamBuilder<LoopMode>(
                    stream: _p.loopModeStream,
                    builder: (context, s) {
                      final m = s.data ?? LoopMode.off;
                      return IconButton(
                        tooltip: switch (m) { LoopMode.off => 'Repeat off', LoopMode.all => 'Repeat all', LoopMode.one => 'Repeat one' },
                        icon: Icon(m == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: m == LoopMode.off ? null : scheme.primary),
                        onPressed: () => _cycleLoop(m),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The centre media tile: the song's own cover picture; when there is none, Fyleon's branded artwork. Never blank.
class _ArtTile extends StatelessWidget {
  const _ArtTile({required this.path, required this.tags});

  final String path;
  final AudioTags? tags;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final side = (w * 0.62).clamp(160.0, 320.0);
    return SizedBox(
      width: side,
      height: side,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: FutureBuilder<Uint8List?>(
          key: ValueKey(path),
          future: MusicMetaCache.instance.art(path),
          builder: (context, snap) {
            final bytes = snap.data;
            if (bytes == null) return const FyleonDefaultArt();
            return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const FyleonDefaultArt());
          },
        ),
      ),
    );
  }
}

/// Branded default artwork (gradient + Fyleon logo + note). Also used by the library rows and the mini player.
class FyleonDefaultArt extends StatelessWidget {
  const FyleonDefaultArt({super.key, this.small = false});

  final bool small;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: [scheme.primary, scheme.tertiary], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: Center(
        child: small
            ? const Icon(Icons.music_note_rounded, color: Colors.white, size: 24)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: Image.asset('assets/icon/fyleon_mark.png', errorBuilder: (_, __, ___) => const Icon(Icons.music_note_rounded, color: Colors.white, size: 72)),
                  ),
                  const SizedBox(height: 10),
                  const Icon(Icons.music_note_rounded, color: Colors.white70, size: 34),
                ],
              ),
      ),
    );
  }
}

class _SongInfo extends StatelessWidget {
  const _SongInfo({required this.item, required this.tags, required this.note, required this.scheme});

  final FileItem item;
  final AudioTags? tags;
  final String? note;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final t = tags;
    final title = t?.title ?? titleFromFileName(item.name);
    final sub = [if (t?.artist != null) t!.artist!, if (t?.album != null) t!.album!].join(' · ');
    final facts = [
      if (item.ext.isNotEmpty) item.ext.toUpperCase(),
      formatSize(item.size),
      if (t != null && t.durationMs > 0) clock(t.duration),
      if (t != null && bitrateLabel(t.bitrate).isNotEmpty) bitrateLabel(t.bitrate),
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 4),
      child: Column(
        children: [
          Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(sub, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 6),
          Text(facts, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(note!, style: TextStyle(color: scheme.primary, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}


/// Optional (remote switch `ads.musicCenterNative`, OFF by default): a large native ad takes the place of the cover while it is
/// loaded; the cover is back as soon as there is no ad. It sits in the scrolling middle part, never near the controls.
class _CenterAdOrArt extends StatefulWidget {
  const _CenterAdOrArt({required this.path, required this.tags});

  final String path;
  final AudioTags? tags;

  @override
  State<_CenterAdOrArt> createState() => _CenterAdOrArtState();
}

class _CenterAdOrArtState extends State<_CenterAdOrArt> {
  bool _adLoaded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!_adLoaded) _ArtTile(path: widget.path, tags: widget.tags),
        NativeMediaAd(
          key: const ValueKey('music-center-native'),
          onLoadedChanged: (v) {
            if (mounted && v != _adLoaded) setState(() => _adLoaded = v);
          },
        ),
      ],
    );
  }
}
