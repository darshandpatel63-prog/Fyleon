import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/capability/capability.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/prefs.dart';
import '../viewer/audio_engine.dart';
import 'eq_logic.dart';

/// Equalizer settings of the owner (saved on this phone, OFF by default).
class EqNotifier extends Notifier<EqSettings> {
  static const _key = 'eq_settings_v1';

  @override
  EqSettings build() => EqSettings.decode(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> set(EqSettings s) async {
    state = s;
    await ref.read(sharedPrefsProvider).setString(_key, s.encode());
    await AudioEngine.instance.applyEq(s);
  }
}

final eqProvider = NotifierProvider<EqNotifier, EqSettings>(EqNotifier.new);

/// Equalizer + volume boost panel (bottom sheet of the music player).
Future<void> showEqSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _EqSheet(),
  );
}

class _EqSheet extends ConsumerStatefulWidget {
  const _EqSheet();

  @override
  ConsumerState<_EqSheet> createState() => _EqSheetState();
}

class _EqSheetState extends ConsumerState<_EqSheet> {
  EqBands? _bands;
  bool _loaded = false;
  List<double>? _live; // band values while a slider is dragged

  @override
  void initState() {
    super.initState();
    AudioEngine.instance.eqBands().then((b) {
      if (mounted) {
        setState(() {
          _bands = b;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _toggle(bool on) async {
    if (on) {
      final prefs = ref.read(sharedPrefsProvider);
      if (!(prefs.getBool('eq_low_warned') ?? false)) {
        final tier = (await NativeBridge.instance.deviceFacts()).tier;
        final msg = lowPerformanceMessage(AudioFeature.equalizer, tier);
        if (msg != null && mounted) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.speed_rounded),
              title: const Text('Slower phone'),
              content: Text(msg),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK, Continue')),
              ],
            ),
          );
          if (ok != true) return;
        }
        await prefs.setBool('eq_low_warned', true);
      }
    }
    await ref.read(eqProvider.notifier).set(ref.read(eqProvider).copyWith(enabled: on));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = ref.watch(eqProvider);
    final b = _bands;
    final gains = b == null ? <double>[] : (_live ?? s.gains(b.centerHz, minDb: b.minDb, maxDb: b.maxDb));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Row(
              children: [
                Expanded(child: Text('Equalizer', style: Theme.of(context).textTheme.titleLarge)),
                Switch(value: s.enabled, onChanged: _loaded && b != null ? _toggle : null),
              ],
            ),
            if (!_loaded)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (b == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('This phone does not give Fyleon an equalizer for the current song. Start a song first, then open this panel again.', style: TextStyle(color: scheme.onSurfaceVariant)),
              )
            else ...[
              Text('Off by default. It uses your phone\'s own equalizer and changes only what Fyleon plays.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final p in eqPresets)
                    ChoiceChip(
                      label: Text(p.label),
                      selected: s.presetId == p.id,
                      onSelected: (_) {
                        _live = null;
                        ref.read(eqProvider.notifier).set(s.copyWith(presetId: p.id, enabled: true));
                      },
                    ),
                  if (s.presetId == 'custom') const ChoiceChip(label: Text('Custom'), selected: true),
                ],
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < b.centerHz.length; i++)
                Row(
                  children: [
                    SizedBox(width: 62, child: Text(hzLabel(b.centerHz[i]), style: const TextStyle(fontSize: 12.5))),
                    Expanded(
                      child: Slider(
                        min: b.minDb,
                        max: b.maxDb,
                        value: gains[i].clamp(b.minDb, b.maxDb).toDouble(),
                        onChanged: s.enabled
                            ? (v) => setState(() {
                                  final next = [...gains];
                                  next[i] = v;
                                  _live = next;
                                })
                            : null,
                        onChangeEnd: (v) {
                          final next = [...(_live ?? gains)];
                          next[i] = v;
                          _live = null;
                          ref.read(eqProvider.notifier).set(s.copyWith(presetId: 'custom', custom: next));
                        },
                      ),
                    ),
                    SizedBox(width: 44, child: Text('${gains[i].toStringAsFixed(1)} dB', textAlign: TextAlign.end, style: const TextStyle(fontSize: 11.5))),
                  ],
                ),
              const Divider(height: 24),
              Text('Volume boost', style: Theme.of(context).textTheme.titleSmall),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      min: 0,
                      max: 6,
                      divisions: 12,
                      value: s.boostDb,
                      label: s.boostDb == 0 ? 'Off' : '+${s.boostDb.toStringAsFixed(1)} dB',
                      onChanged: (v) => ref.read(eqProvider.notifier).set(s.copyWith(boostDb: v)),
                    ),
                  ),
                  SizedBox(width: 56, child: Text(s.boostDb == 0 ? 'Off' : '+${s.boostDb.toStringAsFixed(1)} dB', textAlign: TextAlign.end)),
                ],
              ),
              Text('Small steps only: there is no limiter yet, so a high boost can crackle. Switch it off if it does.', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reset'),
                  onPressed: () {
                    _live = null;
                    ref.read(eqProvider.notifier).set(const EqSettings());
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
