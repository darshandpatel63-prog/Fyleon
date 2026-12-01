import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/capability/capability.dart';
import '../../core/native/native_bridge.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/storage/prefs.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../ads/banner_ad_widget.dart';
import '../ads/native_media_ad.dart';
import '../files/application/collections_providers.dart';
import '../files/domain/file_item.dart';
import '../music/music_logic.dart';
import '../music/music_player_screen.dart';
import '../music/music_prefs.dart';
import '../viewer/audio_engine.dart';
import 'edit_logic.dart';

/// Session 28 (Music phase M4): audio editor. Trim (start / end on a waveform), fade in / out, volume change or normalise,
/// preview of the selected part, save as a NEW .m4a (AAC) file next to the original. The original is never changed.
/// Honest: saving re-encodes the audio (a very small quality loss is normal); merge / mix / convert-to-other-formats come later.
class AudioEditorScreen extends ConsumerStatefulWidget {
  const AudioEditorScreen({super.key, required this.item});

  final FileItem item;

  @override
  ConsumerState<AudioEditorScreen> createState() => _AudioEditorScreenState();
}

class _AudioEditorScreenState extends ConsumerState<AudioEditorScreen> {
  int _durMs = 0;
  AudioPeaks? _peaks;
  bool _loading = true;
  EditPlan _plan = const EditPlan(startMs: 0, endMs: 0);
  int _bitrate = 128000;
  bool _previewLoaded = false;
  bool _saving = false;
  int _progress = 0;
  StreamSubscription<int>? _progSub;
  String? _error;
  String? _note;
  String? _savedPath;
  int _savedSize = 0;
  EditPlan? _savedPlan;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AudioEngine.instance.player.pause();
    final tags = await MusicMetaCache.instance.tags(widget.item.path);
    final dur = tags?.durationMs ?? 0;
    final peaks = dur > 0 ? await NativeBridge.instance.audioPeaks(widget.item.path) : null;
    if (!mounted) return;
    setState(() {
      _durMs = dur;
      _peaks = peaks;
      _plan = EditPlan.whole(dur);
      _loading = false;
      if (dur <= 0) _error = 'This file does not tell its length, so it cannot be edited here.';
    });
  }

  @override
  void dispose() {
    _progSub?.cancel();
    if (_previewLoaded) AudioEngine.instance.player.stop();
    super.dispose();
  }

  // ------------------------------------------------------------------ edit

  void _setRange(RangeValues v) {
    var s = v.start.round();
    var e = v.end.round();
    if (e - s < 500) {
      // keep at least half a second between the handles
      if (s != _plan.startMs) {
        s = (e - 500).clamp(0, _durMs);
      } else {
        e = (s + 500).clamp(0, _durMs);
      }
    }
    final len = e - s;
    setState(() {
      _plan = _plan.copyWith(startMs: s, endMs: e, fadeInMs: _plan.fadeInMs.clamp(0, len ~/ 2), fadeOutMs: _plan.fadeOutMs.clamp(0, len ~/ 2));
      _error = null;
    });
  }

  Future<void> _preview(bool playing) async {
    final engine = AudioEngine.instance;
    if (playing) {
      await engine.player.pause();
      return;
    }
    try {
      await engine.previewClip(widget.item.path, Duration(milliseconds: _plan.startMs), Duration(milliseconds: _plan.endMs));
      _previewLoaded = true;
      unawaited(engine.player.play());
    } catch (e) {
      if (mounted) setState(() => _error = 'The preview could not be played.\n$e');
    }
  }

  void _normalise() {
    final g = peakToGainDb(_peaks?.peak ?? 0);
    setState(() {
      if (g == null) {
        _note = 'This file is silent, there is nothing to normalise.';
      } else {
        _plan = _plan.copyWith(gainDb: (g * 2).round() / 2);
        _note = 'Volume set so the loudest point reaches about -1 dB.';
      }
    });
  }

  // ------------------------------------------------------------------ save

  Future<Directory> _outDir() async {
    try {
      final d = Directory(p.dirname(widget.item.path));
      final probe = File(p.join(d.path, '.fyleon_write_test'));
      await probe.writeAsString('x');
      await probe.delete();
      return d;
    } catch (_) {
      final base = await getApplicationDocumentsDirectory();
      final d = Directory(p.join(base.path, 'Edited'));
      await d.create(recursive: true);
      return d;
    }
  }

  Future<bool> _confirm(String title, String message, String ok) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _save() async {
    final err = _plan.validate(_durMs);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    if (_plan.isUnchanged(_durMs) && !await _confirm('Nothing changed', 'You did not cut, fade or change the volume. Save a copy anyway?', 'Save a copy')) return;
    final prefs = ref.read(sharedPrefsProvider);
    if (!(prefs.getBool('editor_low_warned') ?? false)) {
      final tier = (await NativeBridge.instance.deviceFacts()).tier;
      final msg = lowPerformanceMessage(AudioFeature.editor, tier);
      if (msg != null && mounted) {
        if (!await _confirm('Slower phone', msg, 'OK, Continue')) return;
      }
      await prefs.setBool('editor_low_warned', true);
    }
    final engine = AudioEngine.instance;
    await engine.player.pause();
    final dir = await _outDir();
    final name = editedFileName(widget.item.name, (n) => File(p.join(dir.path, n)).existsSync());
    final out = p.join(dir.path, name);
    final plan = _plan;
    setState(() {
      _saving = true;
      _progress = 0;
      _error = null;
      _note = null;
      _savedPath = null;
    });
    _progSub?.cancel();
    _progSub = NativeBridge.instance.onEditProgress.listen((v) {
      if (mounted) setState(() => _progress = v);
    });
    final r = await NativeBridge.instance.audioExport(
      input: widget.item.path,
      output: out,
      startMs: plan.startMs,
      endMs: plan.endMs,
      fadeInMs: plan.fadeInMs,
      fadeOutMs: plan.fadeOutMs,
      gainDb: plan.gainDb,
      bitrate: _bitrate,
    );
    _progSub?.cancel();
    if (!mounted) return;
    if (r.ok && File(out).existsSync()) {
      final size = File(out).lengthSync();
      try {
        await ref.read(musicStatsProvider.notifier).stamp(out, TimeSource.fyleonImport);
        await NativeBridge.instance.scanFiles([out]);
      } catch (_) {}
      ref.invalidate(storageScanProvider);
      ref.invalidate(mediaDatesProvider);
      setState(() {
        _saving = false;
        _savedPath = out;
        _savedSize = size;
        _savedPlan = plan;
      });
    } else {
      setState(() {
        _saving = false;
        if (r.error == 'cancelled') {
          _note = 'Saving was cancelled. Nothing was written.';
        } else {
          _error = 'Saving did not work: ${r.error ?? 'unknown error'}';
        }
      });
    }
  }

  Future<void> _cancelSave() async {
    await NativeBridge.instance.cancelAudioExport();
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remote = ref.watch(remoteSettingsProvider);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Audio editor')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(child: _savedPath != null ? _result(scheme) : _editor(scheme)),
                  if (remote.musicBannerEnabled && !_saving) const BottomSafe(child: BannerAdWidget()) else const BottomSafe(child: SizedBox.shrink()),
                ],
              ),
      ),
    );
  }

  Widget _editor(ColorScheme scheme) {
    final plan = _plan;
    final canEdit = _durMs > 0 && !_saving;
    final maxFade = (plan.lengthMs ~/ 2).clamp(0, 10000);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Text(widget.item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        Text('${formatSize(widget.item.size)} · ${clock(Duration(milliseconds: _durMs))}', style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        // waveform with the selection
        SizedBox(
          height: 110,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: DecoratedBox(
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest),
              child: _peaks == null
                  ? Center(child: Text('Waveform not available for this file', style: TextStyle(color: scheme.onSurfaceVariant)))
                  : CustomPaint(
                      painter: _WavePainter(_peaks!.peaks, _durMs == 0 ? 0 : plan.startMs / _durMs, _durMs == 0 ? 1 : plan.endMs / _durMs, scheme.primary, scheme.outlineVariant),
                      size: Size.infinite,
                    ),
            ),
          ),
        ),
        if (_durMs > 0)
          RangeSlider(
            min: 0,
            max: _durMs.toDouble(),
            values: RangeValues(plan.startMs.toDouble().clamp(0, _durMs.toDouble()).toDouble(), plan.endMs.toDouble().clamp(0, _durMs.toDouble()).toDouble()),
            onChanged: canEdit ? _setRange : null,
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Start ${editTime(plan.startMs)}'),
            Text('Length ${editTime(plan.lengthMs)}', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary)),
            Text('End ${editTime(plan.endMs)}'),
          ],
        ),
        const SizedBox(height: 10),
        // preview
        StreamBuilder<PlayerState>(
          stream: AudioEngine.instance.player.playerStateStream,
          builder: (context, snap) {
            final playing = _previewLoaded && (snap.data?.playing ?? false) && snap.data?.processingState != ProcessingState.completed;
            return Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(playing ? 'Pause preview' : 'Preview selected part'),
                onPressed: canEdit ? () => _preview(playing) : null,
              ),
            );
          },
        ),
        Text('The preview plays the selected part only (fades and volume are applied when you save).', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const Divider(height: 28),
        _label('Fade in', plan.fadeInMs == 0 ? 'Off' : '${(plan.fadeInMs / 1000).toStringAsFixed(1)} s'),
        Slider(
          min: 0,
          max: maxFade < 500 ? 500 : maxFade.toDouble(),
          divisions: maxFade < 500 ? 1 : (maxFade / 500).round().clamp(1, 20),
          value: plan.fadeInMs.toDouble().clamp(0, maxFade < 500 ? 500 : maxFade.toDouble()).toDouble(),
          onChanged: canEdit && maxFade >= 500 ? (v) => setState(() => _plan = _plan.copyWith(fadeInMs: v.round())) : null,
        ),
        _label('Fade out', plan.fadeOutMs == 0 ? 'Off' : '${(plan.fadeOutMs / 1000).toStringAsFixed(1)} s'),
        Slider(
          min: 0,
          max: maxFade < 500 ? 500 : maxFade.toDouble(),
          divisions: maxFade < 500 ? 1 : (maxFade / 500).round().clamp(1, 20),
          value: plan.fadeOutMs.toDouble().clamp(0, maxFade < 500 ? 500 : maxFade.toDouble()).toDouble(),
          onChanged: canEdit && maxFade >= 500 ? (v) => setState(() => _plan = _plan.copyWith(fadeOutMs: v.round())) : null,
        ),
        _label('Volume', plan.gainDb == 0 ? 'Unchanged' : '${plan.gainDb > 0 ? '+' : ''}${plan.gainDb.toStringAsFixed(1)} dB'),
        Row(
          children: [
            Expanded(
              child: Slider(
                min: -12,
                max: 12,
                divisions: 48,
                value: plan.gainDb.clamp(-12, 12).toDouble(),
                onChanged: canEdit ? (v) => setState(() => _plan = _plan.copyWith(gainDb: v)) : null,
              ),
            ),
            TextButton(onPressed: canEdit && _peaks != null ? _normalise : null, child: const Text('Normalise')),
          ],
        ),
        if (plan.gainDb > 6) Text('A big increase can make the sound crackle (loud parts are cut off). Keep it small.', style: TextStyle(color: scheme.error, fontSize: 12)),
        const Divider(height: 28),
        Text('Quality', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final b in exportBitrates)
              ChoiceChip(label: Text(bitrateChoiceLabel(b)), selected: _bitrate == b, onSelected: canEdit ? (_) => setState(() => _bitrate = b) : null),
          ],
        ),
        const SizedBox(height: 4),
        Text('New file: M4A (AAC), about ${formatSize(estimateBytes(plan.lengthMs, _bitrate))}. The original file is never changed. Saving re-encodes the audio, so a very small quality loss is normal.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Icon(Icons.error_outline_rounded, color: scheme.onErrorContainer),
              const SizedBox(width: 10),
              Expanded(child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer))),
            ]),
          ),
        ],
        if (_note != null) ...[
          const SizedBox(height: 12),
          Text(_note!, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
        if (_saving) ...[
          LinearProgressIndicator(value: _progress <= 0 ? null : _progress / 100),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Saving... $_progress %'),
              TextButton(onPressed: _cancelSave, child: const Text('Cancel')),
            ],
          ),
          Text('Keep Fyleon open until it is finished.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        ] else
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            icon: const Icon(Icons.save_rounded),
            label: const Text('Save as new file'),
            onPressed: _durMs > 0 ? _save : null,
          ),
      ],
    );
  }

  Widget _label(String a, String b) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(a, style: const TextStyle(fontWeight: FontWeight.w600)), Text(b)]),
      );

  /// Result screen: what was saved, what to do next, and (only here, never while saving) the large native ad.
  Widget _result(ColorScheme scheme) {
    final path = _savedPath!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Icon(Icons.check_circle_rounded, color: scheme.primary, size: 56),
        const SizedBox(height: 8),
        const Text('Saved', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(p.basename(path), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('${formatSize(_savedSize)} · ${_savedPlan?.describe() ?? ''}', textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        Text(p.dirname(path), textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Play'),
                onPressed: () {
                  final it = FileItem.tryFromPath(path);
                  if (it != null) Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: [it], index: 0)));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.share_rounded),
                label: const Text('Share'),
                onPressed: () => NativeBridge.instance.shareFiles([path]),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: TextButton(onPressed: () => setState(() => _savedPath = null), child: const Text('Edit again'))),
            Expanded(child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))),
          ],
        ),
        const NativeMediaAd(key: ValueKey('editor-result-native')),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.start, this.end, this.on, this.off);

  final List<double> peaks;
  final double start;
  final double end;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final n = peaks.length;
    final w = size.width / n;
    final mid = size.height / 2;
    final paint = Paint()..strokeCap = StrokeCap.round..strokeWidth = (w * 0.6).clamp(1.5, 6.0);
    for (var i = 0; i < n; i++) {
      final frac = (i + 0.5) / n;
      paint.color = frac >= start && frac <= end ? on : off;
      final h = 2 + peaks[i].clamp(0, 1).toDouble() * (size.height - 8);
      final x = w * i + w / 2;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.peaks != peaks || old.start != start || old.end != end || old.on != on;
}
