import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/capability/capability.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/prefs.dart';
import '../viewer/audio_engine.dart';
import 'eq_logic.dart';

/// Equalizer settings of the owner (saved on this phone, OFF by default).
/// Session 32: optionally kept separately for the phone speaker, wired headphones and Bluetooth. The state is always the settings
/// that are active NOW (for the current output).
class EqNotifier extends Notifier<EqSettings> {
  static const _key = 'eq_settings_v1';
  static const _routeKey = 'eq_route_profiles_v1';

  AudioRoute _route = AudioRoute.speaker;
  RouteProfiles _profiles = const RouteProfiles();

  AudioRoute get route => _route;

  bool get perRoute => _profiles.enabled;

  @override
  EqSettings build() {
    final prefs = ref.read(sharedPrefsProvider);
    _profiles = RouteProfiles.decode(prefs.getString(_routeKey));
    return EqSettings.decode(prefs.getString(_key));
  }

  Future<void> _persist(EqSettings s) async {
    final prefs = ref.read(sharedPrefsProvider);
    if (_profiles.enabled) {
      _profiles = _profiles.withRoute(_route, s);
      await prefs.setString(_routeKey, _profiles.encode());
    } else {
      await prefs.setString(_key, s.encode());
    }
  }

  Future<void> set(EqSettings s) async {
    state = s;
    await _persist(s);
    await AudioEngine.instance.applyEq(s);
  }

  /// The sound now goes to another output (headphones plugged in, Bluetooth connected ...).
  Future<void> routeChanged(AudioRoute r) async {
    if (r == _route) return;
    _route = r;
    if (!_profiles.enabled) return;
    // an output that has no settings of its own yet starts from what is active now
    final s = _profiles.of(r) ?? state;
    state = s;
    await AudioEngine.instance.applyEq(s);
  }

  /// Switch "separate settings for each output" on or off. Switching on gives the current output the current settings.
  Future<void> setPerRoute(bool on) async {
    final prefs = ref.read(sharedPrefsProvider);
    if (on) {
      _profiles = _profiles.withEnabled(true).withRoute(_route, state);
      await prefs.setString(_routeKey, _profiles.encode());
    } else {
      _profiles = _profiles.withEnabled(false);
      await prefs.setString(_routeKey, _profiles.encode());
      await prefs.setString(_key, state.encode());
    }
  }
}

final eqProvider = NotifierProvider<EqNotifier, EqSettings>(EqNotifier.new);

/// The owner's own presets (saved on this phone).
class UserEqNotifier extends Notifier<UserEqStore> {
  static const _key = 'eq_user_presets_v1';

  @override
  UserEqStore build() => UserEqStore.decode(ref.read(sharedPrefsProvider).getString(_key));

  Future<void> _set(UserEqStore s) {
    state = s;
    return ref.read(sharedPrefsProvider).setString(_key, s.encode());
  }

  Future<void> save(String name, List<double> gains) => _set(state.save(name, gains));

  Future<void> remove(String name) => _set(state.remove(name));
}

final eqUserPresetsProvider = NotifierProvider<UserEqNotifier, UserEqStore>(UserEqNotifier.new);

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

  Future<void> _savePreset(List<double> gains) async {
    final c = TextEditingController();
    String? error;
    final store = ref.read(eqUserPresetsProvider);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Save my preset'),
          content: TextField(
            controller: c,
            autofocus: true,
            maxLength: maxEqPresetNameLength,
            decoration: InputDecoration(hintText: 'Preset name', errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final e = store.validateName(c.text);
                if (e != null) {
                  setState(() => error = e);
                } else {
                  Navigator.pop(ctx, c.text.trim());
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (name == null) return;
    await ref.read(eqUserPresetsProvider.notifier).save(name, gains);
    // the saved gains become the active settings, so the new chip shows as selected
    await ref.read(eqProvider.notifier).set(ref.read(eqProvider).copyWith(presetId: 'custom', custom: gains, enabled: true));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "$name".')));
  }

  Future<void> _deletePreset(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await ref.read(eqUserPresetsProvider.notifier).remove(name);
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
            if (_loaded && b != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Separate settings for each output'),
                subtitle: Text('Now: ${audioRouteLabel(ref.read(eqProvider.notifier).route)}. Speaker, wired headphones and Bluetooth each remember their own settings.'),
                value: ref.read(eqProvider.notifier).perRoute,
                onChanged: (v) async {
                  await ref.read(eqProvider.notifier).setPerRoute(v);
                  if (mounted) setState(() {});
                },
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
              Builder(builder: (context) {
                final mine = ref.watch(eqUserPresetsProvider).presets;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (mine.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('My presets (long-press to delete)', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final u in mine)
                            GestureDetector(
                              onLongPress: () => _deletePreset(u.name),
                              child: ChoiceChip(
                                label: Text(u.name),
                                selected: s.presetId == 'custom' && sameGains(gains, u.gains),
                                onSelected: (_) {
                                  if (!u.fits(b.centerHz.length)) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('"${u.name}" was made for an equalizer with ${u.gains.length} bands; this phone has ${b.centerHz.length}.')));
                                    return;
                                  }
                                  _live = null;
                                  ref.read(eqProvider.notifier).set(s.copyWith(presetId: 'custom', custom: u.gains, enabled: true));
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save these settings as my preset'), onPressed: () => _savePreset(gains)),
                    ),
                  ],
                );
              }),
              const SizedBox(height: 4),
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Protect from distortion (limiter)'),
                subtitle: const Text('Keeps loud peaks from crackling. Always on while the volume boost is used.'),
                value: s.useLimiter,
                onChanged: s.boostDb > 0 ? null : (v) => ref.read(eqProvider.notifier).set(s.copyWith(limiter: v)),
              ),
              const Divider(height: 24),
              Text('Fyleon spatial sound', style: Theme.of(context).textTheme.titleSmall),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      min: 0,
                      max: 100,
                      divisions: 10,
                      value: s.spatial.toDouble(),
                      label: s.spatial == 0 ? 'Off' : '${s.spatial} %',
                      onChanged: (v) => ref.read(eqProvider.notifier).set(s.copyWith(spatial: v.round())),
                    ),
                  ),
                  SizedBox(width: 56, child: Text(s.spatial == 0 ? 'Off' : '${s.spatial} %', textAlign: TextAlign.end)),
                ],
              ),
              ValueListenableBuilder<({bool spatial, bool limiter})?>(
                valueListenable: AudioEngine.instance.fxStatus,
                builder: (context, st, _) {
                  final unsupported = (s.spatial > 0 && st != null && !st.spatial) || (s.useLimiter && st != null && !st.limiter);
                  return Text(
                    unsupported
                        ? 'This phone does not support ${(s.spatial > 0 && st != null && !st.spatial) ? 'the spatial effect' : 'the limiter'}, so it stays off.'
                        : "Uses your phone's own virtual-surround effect. Best with headphones; not every phone supports it. This is not Dolby.",
                    style: TextStyle(color: unsupported ? scheme.error : scheme.onSurfaceVariant, fontSize: 12),
                  );
                },
              ),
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
