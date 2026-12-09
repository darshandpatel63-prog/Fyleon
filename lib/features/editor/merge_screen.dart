import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/capability/capability.dart';
import '../../core/native/native_bridge.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/storage/prefs.dart';
import '../../core/utils/format.dart';
import '../../core/utils/list_utils.dart';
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
import 'export_ads.dart';
import 'export_options.dart';

/// Session 31: merge songs into ONE file. Order by drag, optional silence between songs, fade in / out and volume over the whole
/// result, M4A or WAV. Songs with different sample rates or channel counts are converted to the first song's format automatically.
/// The originals are never changed.
class MergeScreen extends ConsumerStatefulWidget {
  const MergeScreen({super.key, required this.items});

  final List<FileItem> items;

  @override
  ConsumerState<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends ConsumerState<MergeScreen> {
  late List<FileItem> _order = List<FileItem>.of(widget.items);
  final Map<String, int> _durations = {};
  bool _loading = true;
  int _gapMs = 0;
  int _fadeInMs = 0;
  int _fadeOutMs = 0;
  double _gainDb = 0;
  ExportFormat _format = ExportFormat.m4a;
  EnhanceSettings _fx = const EnhanceSettings();
  String _loud = 'off';
  List<ExportFormat> _formats = baseExportFormats;
  String? _resultInfo;
  int _bitrate = 128000;
  bool _saving = false;
  int _progress = 0;
  StreamSubscription<int>? _progSub;
  String? _error;
  String? _note;
  ({String path, int size})? _saved;

  @override
  void initState() {
    super.initState();
    _load();
    NativeBridge.instance.exportFormats().then((names) {
      if (mounted) setState(() => _formats = offeredFormats(names));
    });
  }

  Future<void> _load() async {
    try {
      await AudioEngine.instance.player.pause().timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
    for (final it in _order) {
      try {
        final t = await MusicMetaCache.instance.tags(it.path).timeout(const Duration(seconds: 10), onTimeout: () => null);
        _durations[it.path] = t?.durationMs ?? 0;
      } catch (_) {
        _durations[it.path] = 0;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _progSub?.cancel();
    super.dispose();
  }

  MergePlan get _plan => MergePlan(
        segments: [for (final it in _order) AudioSegment(it.path, 0, _durations[it.path] ?? 0)],
        gapMs: _gapMs,
        fadeInMs: _fadeInMs,
        fadeOutMs: _fadeOutMs,
        gainDb: _gainDb,
      );

  Future<Directory> _outDir() async {
    try {
      final d = Directory(p.dirname(_order.first.path));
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
    final plan = _plan;
    final err = plan.validate();
    if (err != null) {
      setState(() => _error = err);
      return;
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
    final dir = await _outDir();
    final name = mergedFileName(_order.length, _format.ext, (n) => File(p.join(dir.path, n)).existsSync());
    final out = p.join(dir.path, name);
    setState(() {
      _saving = true;
      _progress = 0;
      _error = null;
      _note = null;
      _saved = null;
    });
    _progSub?.cancel();
    _progSub = NativeBridge.instance.onEditProgress.listen((v) {
      if (mounted) setState(() => _progress = v);
    });
    final r = await NativeBridge.instance.audioExportSegments(
      segments: [for (final sg in plan.segments) sg.toMap()],
      output: out,
      format: _format.ext,
      bitrate: _bitrate,
      gapMs: _gapMs,
      fadeInMs: _fadeInMs,
      fadeOutMs: _fadeOutMs,
      gainDb: _gainDb,
      fx: _fx.toMap(),
      lufs: loudnessChoiceById(_loud).lufs,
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
      ref.read(exportAdsProvider).onSaved();
      setState(() {
        _saving = false;
        _resultInfo = r.info;
        _saved = (path: out, size: size);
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remote = ref.watch(remoteSettingsProvider);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Merge songs')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(child: _saved != null ? _result(scheme) : _form(scheme)),
                  if (remote.musicBannerEnabled && !_saving) const BottomSafe(child: BannerAdWidget()) else const BottomSafe(child: SizedBox.shrink()),
                ],
              ),
      ),
    );
  }

  Widget _form(ColorScheme scheme) {
    final plan = _plan;
    final can = !_saving;
    final maxFade = (plan.totalMs ~/ 2).clamp(0, 10000);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Text('Drag the songs to set the order.', style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 6),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          onReorder: can ? (a, b) => setState(() => _order = reordered(_order, a, b)) : (a, b) {},
          children: [
            for (var i = 0; i < _order.length; i++)
              ListTile(
                key: ValueKey(_order[i].path),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 14, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                title: Text(titleFromFileName(_order[i].name), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  (_durations[_order[i].path] ?? 0) > 0 ? '${clock(Duration(milliseconds: _durations[_order[i].path]!))} · ${formatSize(_order[i].size)}' : 'Length unknown · ${formatSize(_order[i].size)}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Remove from the list',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: can && _order.length > 2 ? () => setState(() => _order = [..._order]..removeAt(i)) : null,
                    ),
                    ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Total ${clock(Duration(milliseconds: plan.totalMs))}', style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary)),
        const Divider(height: 28),
        Text('Silence between songs', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final g in mergeGaps) ChoiceChip(label: Text(gapLabel(g)), selected: _gapMs == g, onSelected: can ? (_) => setState(() => _gapMs = g) : null),
          ],
        ),
        const SizedBox(height: 10),
        _label('Fade in (start of the result)', _fadeInMs == 0 ? 'Off' : '${(_fadeInMs / 1000).toStringAsFixed(1)} s'),
        Slider(
          min: 0,
          max: maxFade < 500 ? 500 : maxFade.toDouble(),
          divisions: maxFade < 500 ? 1 : (maxFade / 500).round().clamp(1, 20),
          value: _fadeInMs.toDouble().clamp(0, maxFade < 500 ? 500 : maxFade.toDouble()).toDouble(),
          onChanged: can && maxFade >= 500 ? (v) => setState(() => _fadeInMs = v.round()) : null,
        ),
        _label('Fade out (end of the result)', _fadeOutMs == 0 ? 'Off' : '${(_fadeOutMs / 1000).toStringAsFixed(1)} s'),
        Slider(
          min: 0,
          max: maxFade < 500 ? 500 : maxFade.toDouble(),
          divisions: maxFade < 500 ? 1 : (maxFade / 500).round().clamp(1, 20),
          value: _fadeOutMs.toDouble().clamp(0, maxFade < 500 ? 500 : maxFade.toDouble()).toDouble(),
          onChanged: can && maxFade >= 500 ? (v) => setState(() => _fadeOutMs = v.round()) : null,
        ),
        _label('Volume', _gainDb == 0 ? 'Unchanged' : '${_gainDb > 0 ? '+' : ''}${_gainDb.toStringAsFixed(1)} dB'),
        Slider(min: -12, max: 12, divisions: 48, value: _gainDb.clamp(-12, 12).toDouble(), onChanged: can ? (v) => setState(() => _gainDb = v) : null),
        const Divider(height: 28),
        Text('Voice clean-up (for the whole merged file)', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final pr in voiceFxPresets) ChoiceChip(label: Text(pr.label), selected: _fx.presetId == pr.id, onSelected: can ? (_) => setState(() => _fx = _fx.copyWith(presetId: pr.id)) : null),
          ],
        ),
        const SizedBox(height: 4),
        Text(voiceFxPresetById(_fx.presetId).hint, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final hz in humChoices) ChoiceChip(label: Text(humLabel(hz)), selected: _fx.humHz == hz, onSelected: can ? (_) => setState(() => _fx = _fx.copyWith(humHz: hz)) : null),
          ],
        ),
        const SizedBox(height: 8),
        DenoiseOptions(settings: _fx, enabled: can, onChanged: (v) => setState(() => _fx = v)),
        Text('Meant for speech (lectures, recordings). Leave it Off for music.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const Divider(height: 28),
        LoudnessOptions(id: _loud, enabled: can, onChanged: (v) => setState(() => _loud = v)),
        const Divider(height: 28),
        FormatOptions(
          formats: _formats,
          format: _format,
          bitrate: _bitrate,
          lengthMs: plan.totalMs,
          enabled: can,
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
              TextButton(onPressed: () => NativeBridge.instance.cancelAudioExport(), child: const Text('Cancel')),
            ],
          ),
          Text('Keep Fyleon open until it is finished.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        ] else
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            icon: const Icon(Icons.merge_rounded),
            label: const Text('Merge into one file'),
            onPressed: _save,
          ),
      ],
    );
  }

  Widget _label(String a, String b) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(a, style: const TextStyle(fontWeight: FontWeight.w600)), Text(b)]),
      );

  Widget _result(ColorScheme scheme) {
    final f = _saved!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Icon(Icons.check_circle_rounded, color: scheme.primary, size: 56),
        const SizedBox(height: 8),
        const Text('Merged', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(p.basename(f.path), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('${formatSize(f.size)} · ${_order.length} songs', textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        if (_resultInfo != null) Text(_resultInfo!, textAlign: TextAlign.center, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
        Text(p.dirname(f.path), textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Play'),
                onPressed: () {
                  final it = FileItem.tryFromPath(f.path);
                  if (it != null) Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: [it], index: 0)));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.share_rounded), label: const Text('Share'), onPressed: () => NativeBridge.instance.shareFiles([f.path]))),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: () {
              ref.read(exportAdsProvider).onResultClosed();
              Navigator.of(context).pop();
            },
            child: const Text('Close'),
          ),
        ),
        const NativeMediaAd(key: ValueKey('merge-result-native')),
      ],
    );
  }
}
