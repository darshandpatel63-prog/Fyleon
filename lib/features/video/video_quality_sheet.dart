import 'package:flutter/material.dart';

import 'engine/fy_controller.dart';
import 'engine/fy_models.dart';
import 'video_models.dart';

/// "Sound & picture": which stream to play, picture size limit, picture enhancement, sound effects.
/// Every change is applied at once and saved (onChanged).
Future<void> showQualitySheet(
  BuildContext context, {
  required FyController controller,
  required VideoFx fx,
  required ValueChanged<VideoFx> onChanged,
  required VoidCallback onUseQualityEngine,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _QualitySheet(controller: controller, fx: fx, onChanged: onChanged, onUseQualityEngine: onUseQualityEngine),
  );
}

class _QualitySheet extends StatefulWidget {
  const _QualitySheet({required this.controller, required this.fx, required this.onChanged, required this.onUseQualityEngine});

  final FyController controller;
  final VideoFx fx;
  final ValueChanged<VideoFx> onChanged;
  final VoidCallback onUseQualityEngine;

  @override
  State<_QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<_QualitySheet> {
  late VideoFx _fx = widget.fx;

  FyController get _c => widget.controller;

  void _change(VideoFx f) {
    setState(() => _fx = f);
    widget.onChanged(f);
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
        child: Text(t, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800, fontSize: 13)),
      );

  Widget _trackList(String kind, String emptyText) {
    final list = _c.tracks.where((t) => t.type == kind).toList();
    if (list.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(emptyText, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)));
    return Column(
      children: [
        for (final t in list)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(t.selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 22),
            title: Text(t.describe(), style: const TextStyle(fontSize: 13.5)),
            enabled: t.supported,
            onTap: t.supported ? () => _c.selectTrack(t) : null,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final native = _c.isNative;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: ListenableBuilder(
          listenable: _c,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            shrinkWrap: true,
            children: [
              const Text('Sound & picture', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    Icon(native ? Icons.auto_awesome_rounded : Icons.info_outline_rounded, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        native ? 'Quality engine is playing this video' : 'Standard player: stream choice and sound effects need the quality engine',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    if (!native) TextButton(onPressed: widget.onUseQualityEngine, child: const Text('Use it')),
                  ],
                ),
              ),

              // ---------------------------------------------------------------- picture
              _head('PICTURE'),
              if (native) ...[
                _trackList('video', 'No picture stream information yet.'),
                const SizedBox(height: 6),
                const Text('Picture size limit', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final h in pictureLimits.keys)
                      ChoiceChip(
                        label: Text(h == 0 ? 'Best' : '${h}p'),
                        selected: _fx.maxHeight == h,
                        onSelected: (_) {
                          final lim = pictureLimits[h]!;
                          _c.setMaxVideoSize(lim.$1, lim.$2);
                          _change(_fx.copyWith(maxHeight: h));
                        },
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Only matters for files that contain several picture sizes. A normal video has one.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                ),
              ],
              const SizedBox(height: 12),
              const Text('Make the picture better', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final p in EnhancePreset.values)
                    ChoiceChip(
                      label: Text(p.label),
                      selected: _fx.preset == p,
                      onSelected: (_) {
                        // start "Custom" from what is on screen now
                        final cur = _fx.enhance;
                        _change(p == EnhancePreset.custom ? _fx.copyWith(preset: p, contrast: cur.contrast, brightness: cur.brightness, saturation: cur.saturation) : _fx.copyWith(preset: p));
                      },
                    ),
                ],
              ),
              if (_fx.preset == EnhancePreset.custom) ...[
                _slider('Contrast', _fx.contrast, -0.5, 0.5, (v) => _change(_fx.copyWith(contrast: v))),
                _slider('Brightness', _fx.brightness, -0.4, 0.4, (v) => _change(_fx.copyWith(brightness: v))),
                _slider('Colour', _fx.saturation, -1, 1, (v) => _change(_fx.copyWith(saturation: v))),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Old, dark or dull videos look better with Auto enhance or Vivid. This changes how it is shown, never the file.',
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                ),
              ),

              // ---------------------------------------------------------------- sound
              _head('SOUND'),
              if (native) _trackList('audio', 'No sound stream information yet.'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Smart sound'),
                subtitle: const Text('Fuller bass, clearer voices, a little louder. Good for old or quiet recordings.'),
                value: _fx.smartSound,
                onChanged: native ? (v) => _change(_fx.copyWith(smartSound: v)) : null,
              ),
              if (!native)
                Text('Sound effects work with the quality engine.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5))
              else
                ValueListenableBuilder<FxInfo?>(
                  valueListenable: _c.fxInfo,
                  builder: (context, info, _) {
                    if (info == null) {
                      return Text('Sound effects appear a moment after the video starts.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5));
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!info.anyEffect)
                          Text('This phone gives apps no sound effects (equalizer, bass, boost).', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                        if (info.anyEffect && !info.control)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text('Another app (Dolby, a system equalizer...) also controls the sound. If you hear no change, switch that one off.',
                                style: TextStyle(color: scheme.error, fontSize: 12.5)),
                          ),
                        if (info.loudness) _slider('Volume boost  +${_fx.boostDb} dB', _fx.boostDb.toDouble(), 0, 12, (v) => _change(_fx.copyWith(boostDb: v.round())), divisions: 12),
                        if (info.bands.isNotEmpty) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Equalizer'),
                            value: _fx.eqOn,
                            onChanged: (v) => _change(_fx.copyWith(eqOn: v)),
                          ),
                          if (_fx.eqOn) ...[
                            if (info.presets.isNotEmpty)
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  ChoiceChip(label: const Text('My levels'), selected: _fx.eqPreset < 0, onSelected: (_) => _change(_fx.copyWith(eqPreset: -1))),
                                  for (var i = 0; i < info.presets.length; i++)
                                    ChoiceChip(label: Text(info.presets[i]), selected: _fx.eqPreset == i, onSelected: (_) => _change(_fx.copyWith(eqPreset: i))),
                                ],
                              ),
                            if (_fx.eqPreset < 0)
                              for (var i = 0; i < info.bands.length; i++)
                                _slider(
                                  info.bands[i].label,
                                  (i < _fx.eqLevels.length ? _fx.eqLevels[i] : info.bands[i].level).toDouble(),
                                  info.bands[i].min.toDouble(),
                                  info.bands[i].max.toDouble(),
                                  (v) {
                                    final levels = [for (var j = 0; j < info.bands.length; j++) j < _fx.eqLevels.length ? _fx.eqLevels[j] : info.bands[j].level];
                                    levels[i] = v.round();
                                    _change(_fx.copyWith(eqLevels: levels));
                                  },
                                ),
                          ],
                        ],
                        if (info.bass) _slider('Bass boost', _fx.bass.toDouble(), 0, 1000, (v) => _change(_fx.copyWith(bass: v.round()))),
                        if (info.virtualizer) _slider('Surround feel', _fx.surround.toDouble(), 0, 1000, (v) => _change(_fx.copyWith(surround: v.round()))),
                      ],
                    );
                  },
                ),
              if (native)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Skip silence'),
                  subtitle: const Text('Jumps over quiet parts (talks, lectures).'),
                  value: _fx.skipSilence,
                  onChanged: (v) => _change(_fx.copyWith(skipSilence: v)),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Very loud boost can distort the sound. Keep it low on phone speakers.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged, {int? divisions}) {
    return Row(
      children: [
        SizedBox(width: 118, child: Text(label, style: const TextStyle(fontSize: 12.5))),
        Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged)),
      ],
    );
  }
}
