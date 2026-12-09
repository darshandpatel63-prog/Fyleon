import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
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
import '../files/domain/file_kind.dart';
import '../music/music_logic.dart';
import '../music/music_player_screen.dart';
import '../music/music_prefs.dart';
import '../viewer/audio_engine.dart';
import 'edit_logic.dart';
import 'export_ads.dart';
import 'export_options.dart';

/// Session 28 (Music phase M4): audio editor. Trim (start / end on a waveform), fade in / out, volume change or normalise,
/// preview of the selected part, save as a NEW .m4a (AAC) file next to the original. The original is never changed.
/// Honest: saving re-encodes the audio (a very small quality loss is normal); merge / mix / convert-to-other-formats come later.
class AudioEditorScreen extends ConsumerStatefulWidget {
  const AudioEditorScreen({super.key, required this.item});

  final FileItem item;

  @override
  ConsumerState<AudioEditorScreen> createState() => _AudioEditorScreenState();
}

/// What "Save" does with the selected part.
enum _Mode { keep, cutOut, split }

class _Job {
  const _Job(this.segments, this.name);

  final List<AudioSegment> segments;
  final String name;
}

class _AudioEditorScreenState extends ConsumerState<AudioEditorScreen> {
  int _durMs = 0;
  AudioPeaks? _peaks;
  bool _loading = true;
  bool _peaksLoading = false;
  int _peaksProgress = 0;
  StreamSubscription<int>? _peaksSub;
  EditPlan _plan = const EditPlan(startMs: 0, endMs: 0);
  int _bitrate = 128000;
  bool _previewLoaded = false;
  bool _saving = false;
  int _progress = 0;
  StreamSubscription<int>? _progSub;
  String? _error;
  String? _note;
  _Mode _mode = _Mode.keep;
  ExportFormat _format = ExportFormat.m4a;
  EnhanceSettings _fx = const EnhanceSettings();
  String _loud = 'off';
  List<ExportFormat> _formats = baseExportFormats;
  String? _resultInfo;
  BedMusic? _bed;
  bool _previewingFx = false;
  List<({String path, int size})> _saved = const [];
  EditPlan? _savedPlan;

  @override
  void initState() {
    super.initState();
    _load();
    NativeBridge.instance.exportFormats().then((names) {
      if (mounted) setState(() => _formats = offeredFormats(names));
    });
  }

  Future<void> _load() async {
    // Nothing here may hang the screen: the editor opens as soon as the length is known; the waveform is read afterwards
    // in the background (a 30 minute song needs a while) and appears when it is ready.
    try {
      await AudioEngine.instance.player.pause().timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    AudioTags? tags;
    try {
      tags = await MusicMetaCache.instance.tags(widget.item.path).timeout(const Duration(seconds: 10), onTimeout: () => null);
    } catch (_) {}
    final dur = tags?.durationMs ?? 0;
    if (!mounted) return;
    setState(() {
      _durMs = dur;
      _plan = EditPlan.whole(dur);
      _loading = false;
      _peaksLoading = dur > 0;
      if (dur <= 0) _error = 'This file does not tell its length, so it cannot be edited here.';
    });
    if (dur > 0) _loadPeaks();
  }

  Future<void> _loadPeaks() async {
    _peaksSub?.cancel();
    _peaksSub = NativeBridge.instance.onPeaksProgress.listen((v) {
      if (mounted) setState(() => _peaksProgress = v);
    });
    final peaks = await NativeBridge.instance.audioPeaks(widget.item.path);
    _peaksSub?.cancel();
    if (!mounted) return;
    setState(() {
      _peaks = peaks;
      _peaksLoading = false;
    });
  }

  @override
  void dispose() {
    _progSub?.cancel();
    _peaksSub?.cancel();
    NativeBridge.instance.cancelAudioPeaks(); // a long waveform must not keep the phone busy after leaving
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

  /// Makes a 15 second sample WITH the clean-up and plays it, so the owner can listen before saving.
  Future<void> _hearCleanUp() async {
    if ((_fx.isOff && _bed == null) || _previewingFx) return;
    setState(() {
      _previewingFx = true;
      _error = null;
    });
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory(p.join(dir.path, 'fyleon_preview'));
      await folder.create(recursive: true);
      for (final f in folder.listSync()) {
        if (f is File) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
      final out = p.join(folder.path, 'cleanup_${DateTime.now().millisecondsSinceEpoch}.m4a');
      final start = _plan.startMs;
      final end = math.min(_plan.endMs, start + 15000);
      final r = await NativeBridge.instance.audioExportSegments(
        segments: [AudioSegment(widget.item.path, start, end).toMap()],
        output: out,
        format: 'm4a',
        bitrate: 128000,
        fx: _fx.toMap(),
        bed: _bed?.toMap(),
      );
      if (!r.ok || !File(out).existsSync()) {
        if (mounted) setState(() => _error = 'The sample could not be made: ${r.error ?? 'unknown error'}');
        return;
      }
      await AudioEngine.instance.previewClip(out, Duration.zero, Duration(milliseconds: end - start));
      _previewLoaded = true;
      unawaited(AudioEngine.instance.player.play());
    } catch (e) {
      if (mounted) setState(() => _error = 'The sample could not be played.\n$e');
    } finally {
      if (mounted) setState(() => _previewingFx = false);
    }
  }

  /// Choose a song (or a video's sound) that plays quietly under the audio.
  Future<void> _pickBed() async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      setState(() => _error = 'Could not open the file picker.');
      return;
    }
    final path = picked?.path;
    if (path == null) return;
    final bed = BedMusic(path);
    final err = bed.validate(mainPath: widget.item.path);
    setState(() {
      if (err != null) {
        _error = err;
      } else {
        _bed = bed;
        _error = null;
      }
    });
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

  /// The files this Save will make (null + error message when it cannot be done).
  ({List<_Job>? jobs, String? error}) _buildJobs(String dirPath) {
    final path = widget.item.path;
    bool exists(String n) => File(p.join(dirPath, n)).existsSync();
    final plan = _plan;
    final ext = _format.ext;
    switch (_mode) {
      case _Mode.keep:
        return (jobs: [_Job([AudioSegment(path, plan.startMs, plan.endMs)], editedFileNameFor(widget.item.name, ext, exists))], error: null);
      case _Mode.cutOut:
        final segs = cutOutSegments(path, _durMs, plan.startMs, plan.endMs);
        if (segs.isEmpty) return (jobs: null, error: 'Nothing would be left. Select only a part of the song to cut out.');
        return (jobs: [_Job(segs, editedFileNameFor(widget.item.name, ext, exists))], error: null);
      case _Mode.split:
        final sp = splitSegments(path, _durMs, plan.startMs);
        if (sp == null) return (jobs: null, error: 'Move the Start handle to where you want to split (at least half a second from both ends).');
        final n1 = partFileName(widget.item.name, 1, ext, exists);
        final n2 = partFileName(widget.item.name, 2, ext, (n) => n == n1 || exists(n));
        return (jobs: [_Job([sp.first], n1), _Job([sp.second], n2)], error: null);
    }
  }

  /// Length of the result of one job in milliseconds.
  int _resultMs() => switch (_mode) {
        _Mode.keep => _plan.lengthMs,
        _Mode.cutOut => _durMs - _plan.lengthMs,
        _Mode.split => _durMs,
      };

  Future<void> _save() async {
    // keep needs a valid selection; cut-out / split also need a sensible selection
    final err = _mode == _Mode.split ? null : _plan.validate(_durMs);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final fades = _plan.fadeInMs + _plan.fadeOutMs;
    if (_mode != _Mode.split && fades > _resultMs()) {
      setState(() => _error = 'The fades are longer than the result.');
      return;
    }
    if (_mode == _Mode.keep && _plan.isUnchanged(_durMs) && _format == ExportFormat.m4a) {
      if (!await _confirm('Nothing changed', 'You did not cut, fade or change the volume. Save a copy anyway?', 'Save a copy')) return;
    }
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
    final built = _buildJobs(dir.path);
    if (built.jobs == null) {
      setState(() => _error = built.error);
      return;
    }
    final jobs = built.jobs!;
    final plan = _plan;
    setState(() {
      _saving = true;
      _progress = 0;
      _error = null;
      _note = null;
      _saved = const [];
    });
    var index = 0;
    _progSub?.cancel();
    _progSub = NativeBridge.instance.onEditProgress.listen((v) {
      if (mounted) setState(() => _progress = ((index * 100 + v) / jobs.length).round());
    });
    final done = <({String path, int size})>[];
    String? failure;
    String? info;
    for (; index < jobs.length; index++) {
      final job = jobs[index];
      final out = p.join(dir.path, job.name);
      final r = await NativeBridge.instance.audioExportSegments(
        segments: [for (final sg in job.segments) sg.toMap()],
        output: out,
        format: _format.ext,
        bitrate: _bitrate,
        // fades and volume belong to every file that is made (a split makes two files)
        fadeInMs: plan.fadeInMs,
        fadeOutMs: plan.fadeOutMs,
        gainDb: plan.gainDb,
        fx: _fx.toMap(),
        bed: _bed?.toMap(),
        lufs: loudnessChoiceById(_loud).lufs,
      );
      if (r.info != null) info = r.info;
      if (r.ok && File(out).existsSync()) {
        done.add((path: out, size: File(out).lengthSync()));
        try {
          await ref.read(musicStatsProvider.notifier).stamp(out, TimeSource.fyleonImport);
          await NativeBridge.instance.scanFiles([out]);
        } catch (_) {}
      } else {
        failure = r.error ?? 'unknown error';
        break;
      }
    }
    _progSub?.cancel();
    if (!mounted) return;
    ref.invalidate(storageScanProvider);
    ref.invalidate(mediaDatesProvider);
    setState(() {
      _saving = false;
      if (failure == null) {
        _saved = done;
        _savedPlan = plan;
        _resultInfo = info;
        ref.read(exportAdsProvider).onSaved();
      } else if (failure == 'cancelled') {
        _note = done.isEmpty ? 'Saving was cancelled. Nothing was written.' : 'Saving was cancelled. ${done.length} file(s) were already saved.';
        _saved = done;
        if (done.isEmpty) _savedPlan = null;
      } else {
        _error = 'Saving did not work: $failure';
        _saved = done;
      }
    });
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
        appBar: AppBar(title: Text(widget.item.kind == FileKind.video ? 'Extract / edit audio' : 'Audio editor')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(child: _saved.isNotEmpty && !_saving && _error == null && _note == null ? _result(scheme) : _editor(scheme)),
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
              child: _peaksLoading
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(width: 180, child: LinearProgressIndicator(value: _peaksProgress <= 0 ? null : _peaksProgress / 100)),
                          const SizedBox(height: 8),
                          Text('Reading the waveform... ${_peaksProgress <= 0 ? '' : '$_peaksProgress %'}', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                          Text('You can already set start and end below.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11.5)),
                        ],
                      ),
                    )
                  : _peaks == null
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
        Text('What to do with the selected part', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<_Mode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Mode.keep, label: Text('Keep it')),
            ButtonSegment(value: _Mode.cutOut, label: Text('Cut it out')),
            ButtonSegment(value: _Mode.split, label: Text('Split')),
          ],
          selected: {_mode},
          onSelectionChanged: canEdit ? (v) => setState(() => _mode = v.first) : null,
        ),
        const SizedBox(height: 6),
        Text(
          switch (_mode) {
            _Mode.keep => 'Saves only the selected part.',
            _Mode.cutOut => 'Removes the selected part and joins what is left (before + after).',
            _Mode.split => 'Splits the song into two files at the Start handle.',
          },
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
        ),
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
            TextButton(onPressed: canEdit && _peaks != null ? _normalise : null, child: Text(_peaksLoading ? 'Normalise (waiting)' : 'Normalise')),
          ],
        ),
        if (plan.gainDb > 6) Text('A big increase can make the sound crackle (loud parts are cut off). Keep it small.', style: TextStyle(color: scheme.error, fontSize: 12)),
        const Divider(height: 28),
        Text('Voice clean-up', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final pr in voiceFxPresets)
              ChoiceChip(label: Text(pr.label), selected: _fx.presetId == pr.id, onSelected: canEdit ? (_) => setState(() => _fx = _fx.copyWith(presetId: pr.id)) : null),
          ],
        ),
        const SizedBox(height: 4),
        Text(voiceFxPresetById(_fx.presetId).hint, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final hz in humChoices) ChoiceChip(label: Text(humLabel(hz)), selected: _fx.humHz == hz, onSelected: canEdit ? (_) => setState(() => _fx = _fx.copyWith(humHz: hz)) : null),
          ],
        ),
        const SizedBox(height: 8),
        DenoiseOptions(settings: _fx, enabled: canEdit, onChanged: (v) => setState(() => _fx = v)),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.hearing_rounded),
            label: Text(_previewingFx ? 'Preparing...' : 'Hear 15 seconds with clean-up / music'),
            onPressed: canEdit && (!_fx.isOff || _bed != null) && !_previewingFx ? _hearCleanUp : null,
          ),
        ),
        Text(
          'Classic filters, not AI: they reduce rumble, mains hum and quiet hiss between words and even out the loudness. They cannot remove loud noise or other voices, and a strong setting can make the voice sound a little closed. Listen first. The original is never changed.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        const Divider(height: 28),
        Text('Background music', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        if (_bed == null)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(icon: const Icon(Icons.library_music_rounded), label: const Text('Add music under the voice...'), onPressed: canEdit ? _pickBed : null),
          )
        else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.music_note_rounded),
            title: Text(p.basename(_bed!.path), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Plays quietly under the audio and repeats until it ends'),
            trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.close_rounded), onPressed: canEdit ? () => setState(() => _bed = null) : null),
          ),
          _label('Music volume', _bed!.gainLabel()),
          Slider(
            min: minBedGainDb,
            max: maxBedGainDb,
            divisions: 34,
            value: _bed!.gainDb.clamp(minBedGainDb, maxBedGainDb).toDouble(),
            onChanged: canEdit ? (v) => setState(() => _bed = _bed!.withGain(v)) : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Lower the music while the voice speaks'),
            subtitle: const Text('Ducking: about 12 dB quieter during speech, back up in the pauses'),
            value: _bed!.duck,
            onChanged: canEdit ? (v) => setState(() => _bed = _bed!.withDuck(v)) : null,
          ),
        ],
        Text('The music is not touched by the voice clean-up. Use a song you are allowed to use. At most the first 10 minutes of it are used, then it starts again.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const Divider(height: 28),
        LoudnessOptions(id: _loud, enabled: canEdit, onChanged: (v) => setState(() => _loud = v)),
        const Divider(height: 28),
        FormatOptions(
          formats: _formats,
          format: _format,
          bitrate: _bitrate,
          lengthMs: _resultMs(),
          enabled: canEdit,
          onFormat: (f) => setState(() {
            _format = f;
            if (f.usesBitrate && !bitratesFor(f).contains(_bitrate)) _bitrate = defaultBitrateFor(f);
          }),
          onBitrate: (b) => setState(() => _bitrate = b),
        ),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Icon(Icons.check_circle_rounded, color: scheme.primary, size: 56),
        const SizedBox(height: 8),
        Text(_saved.length == 1 ? 'Saved' : 'Saved ${_saved.length} files', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text([_savedPlan?.describe() ?? '', if (!_fx.isOff) _fx.describe(), if (_bed != null) 'with background music'].where((e) => e.isNotEmpty).join(' · '), textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        if (_resultInfo != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_resultInfo!, textAlign: TextAlign.center, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600))),
        const SizedBox(height: 10),
        for (final f in _saved)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(p.basename(f.path), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${formatSize(f.size)} · ${p.dirname(f.path)}', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Play',
                    icon: const Icon(Icons.play_arrow_rounded),
                    onPressed: () {
                      final it = FileItem.tryFromPath(f.path);
                      if (it != null) Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: [it], index: 0)));
                    },
                  ),
                  IconButton(tooltip: 'Share', icon: const Icon(Icons.share_rounded), onPressed: () => NativeBridge.instance.shareFiles([f.path])),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: TextButton(onPressed: () => setState(() => _saved = const []), child: const Text('Edit again'))),
            Expanded(
              child: TextButton(
                onPressed: () {
                  ref.read(exportAdsProvider).onResultClosed();
                  Navigator.of(context).pop();
                },
                child: const Text('Close'),
              ),
            ),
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
