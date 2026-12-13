import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ads/ad_service.dart';
import 'gps_format.dart';
import 'gps_models.dart';
import 'gps_policy.dart';
import 'gps_prefs.dart';
import '../../shared/utils/dispose_later.dart';

/// Everything about the look of the stamp. It opens at the bottom of the camera screen while the live preview stays visible
/// above it: drag the stamp with one finger, resize it with two fingers, and watch every change at once.
class StampEditorSheet extends ConsumerStatefulWidget {
  const StampEditorSheet({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<StampEditorSheet> createState() => _StampEditorSheetState();
}

class _StampEditorSheetState extends ConsumerState<StampEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late final TextEditingController _by;
  bool _logoBusy = false;

  static const _bgColors = [0xFF000000, 0xFF0F172A, 0xFF312E81, 0xFF064E3B, 0xFF7F1D1D, 0xFF475569, 0xFFFFFFFF];
  static const _textColors = [0xFFFFFFFF, 0xFF000000, 0xFFFDE047, 0xFF67E8F9, 0xFFFCA5A5];
  static const _accentColors = [0xFF7DD3FC, 0xFFFFD54F, 0xFF86EFAC, 0xFFF9A8D4, 0xFFFFFFFF, 0xFFFB923C];

  @override
  void initState() {
    super.initState();
    final s = ref.read(stampSettingsProvider);
    _title = TextEditingController(text: s.customTitle);
    _note = TextEditingController(text: s.note);
    _by = TextEditingController(text: s.capturedBy);
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _by.dispose();
    super.dispose();
  }

  StampSettingsNotifier get _n => ref.read(stampSettingsProvider.notifier);

  void _set(StampSettings Function(StampSettings s) f, {bool save = true}) => _n.update(f(ref.read(stampSettingsProvider)), save: save);

  Future<void> _removeLogo() async {
    if (_logoBusy) return;
    setState(() => _logoBusy = true);
    try {
      final earned = await ref.read(adServiceProvider).showRewarded();
      if (earned) {
        await ref.read(logoUnlockProvider.notifier).grant();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The ad was not completed or is not available now. The logo stays.')));
      }
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _saveTemplate() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save this design'),
        content: TextField(controller: c, autofocus: true, maxLength: 30, decoration: const InputDecoration(hintText: 'Template name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    disposeLater(c);
    if (name == null || name.trim().isEmpty) return;
    await ref.read(stampTemplatesProvider.notifier).save(name, ref.read(stampSettingsProvider));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stampSettingsProvider);
    final templates = ref.watch(stampTemplatesProvider);
    final unlock = ref.watch(logoUnlockProvider);
    final now = DateTime.now();
    final logoFree = LogoUnlock.isActive(unlock, now);
    final cs = Theme.of(context).colorScheme;
    final maxH = MediaQuery.of(context).size.height * 0.5;

    return Material(
      color: cs.surface,
      elevation: 12,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: maxH,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Stamp design', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                  TextButton(
                    onPressed: () => _n.reset(),
                    child: const Text('Reset'),
                  ),
                  FilledButton(onPressed: widget.onDone, child: const Text('Done')),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Drag the stamp with one finger, resize it with two fingers.', style: TextStyle(fontSize: 12)),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // ---------------- presets + templates
                  _head('Layouts'),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    ActionChip(label: const Text('Classic'), onPressed: () => _set((s) => s.usePreset(StampPreset.classic))),
                    ActionChip(label: const Text('Compact'), onPressed: () => _set((s) => s.usePreset(StampPreset.compact))),
                    ActionChip(label: const Text('Map & details'), onPressed: () => _set((s) => s.usePreset(StampPreset.mapDetails))),
                  ]),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (final t in templates)
                      InputChip(
                        avatar: const Icon(Icons.bookmark_rounded, size: 16),
                        label: Text(t.name),
                        onPressed: () => _n.update(t.settings),
                        onDeleted: () => ref.read(stampTemplatesProvider.notifier).remove(t.name),
                      ),
                    ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: const Text('Save as template'), onPressed: _saveTemplate),
                  ]),

                  // ---------------- Fyleon logo
                  _head('Fyleon logo'),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(logoFree ? Icons.check_circle_rounded : Icons.workspace_premium_rounded, color: logoFree ? Colors.green : cs.primary),
                      title: Text(logoFree ? 'Logo hidden · ${LogoUnlock.format(LogoUnlock.remaining(unlock, now))} left' : 'Small Fyleon logo on the stamp'),
                      subtitle: Text(logoFree ? 'It comes back automatically.' : 'Watch one short ad to remove it for 1 hour.'),
                      trailing: logoFree
                          ? null
                          : FilledButton.tonal(
                              onPressed: _logoBusy ? null : _removeLogo,
                              child: _logoBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Remove'),
                            ),
                    ),
                  ),

                  // ---------------- what to show
                  _head('What to show (drag to reorder)'),
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorder: (a, b) {
                      final list = List<StampField>.of(s.order);
                      if (b > a) b -= 1;
                      final f = list.removeAt(a);
                      list.insert(b, f);
                      _set((s) => s.copyWith(order: list));
                    },
                    children: [
                      for (var i = 0; i < s.order.length; i++)
                        SwitchListTile(
                          key: ValueKey(s.order[i]),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(s.order[i].label),
                          secondary: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator_rounded)),
                          value: s.has(s.order[i]),
                          onChanged: (v) => _set((s) => s.withField(s.order[i], v)),
                        ),
                    ],
                  ),
                  if (s.has(StampField.weather))
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text('Weather is only printed when it is available and not older than 90 minutes.', style: TextStyle(fontSize: 12)),
                    ),

                  // ---------------- your own texts
                  _head('Your texts'),
                  _field(_title, 'Title (empty = "$defaultStampTitle")', (v) => _set((s) => s.copyWith(customTitle: v))),
                  _field(_note, 'Note / project / hashtag', (v) => _set((s) => s.copyWith(note: v))),
                  _field(_by, 'Captured by', (v) => _set((s) => s.copyWith(capturedBy: v))),

                  // ---------------- map + flag
                  _head('Map and flag'),
                  SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Map picture'), value: s.showMap, onChanged: (v) => _set((s) => s.copyWith(showMap: v))),
                  SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Country flag'), value: s.showFlag, onChanged: (v) => _set((s) => s.copyWith(showFlag: v))),
                  if (s.showMap) ...[
                    _choice<MapSide>('Map side', MapSide.values, s.mapSide, (v) => v == MapSide.left ? 'Left' : 'Right', (v) => _set((s) => s.copyWith(mapSide: v))),
                    _slider('Map size', s.mapScale, 0.7, 1.6, (v) => _set((s) => s.copyWith(mapScale: v), save: false), () => _n.commit()),
                  ],

                  // ---------------- size and position
                  _head('Size and position'),
                  _slider('Stamp width', s.widthFrac, 0.3, 0.98, (v) => _set((s) => s.copyWith(widthFrac: v), save: false), () => _n.commit()),
                  _choice<StampDensity>('Spacing', StampDensity.values, s.density,
                      (v) => switch (v) { StampDensity.compact => 'Tight', StampDensity.normal => 'Normal', StampDensity.relaxed => 'Airy' }, (v) => _set((s) => s.copyWith(density: v))),
                  _slider('Title size', s.titleScale, 0.6, 1.8, (v) => _set((s) => s.copyWith(titleScale: v), save: false), () => _n.commit()),
                  _slider('Text size', s.detailScale, 0.6, 1.8, (v) => _set((s) => s.copyWith(detailScale: v), save: false), () => _n.commit()),
                  _slider('Line spacing', s.lineSpacing, 0.8, 1.8, (v) => _set((s) => s.copyWith(lineSpacing: v), save: false), () => _n.commit()),

                  // ---------------- colours + box
                  _head('Colours and box'),
                  _swatches('Background', _bgColors, s.bgColor, (c) => _set((s) => s.copyWith(bgColor: c))),
                  _slider('Background see-through', s.bgOpacity, 0, 1, (v) => _set((s) => s.copyWith(bgOpacity: v), save: false), () => _n.commit()),
                  _swatches('Text', _textColors, s.textColor, (c) => _set((s) => s.copyWith(textColor: c))),
                  _swatches('Accent', _accentColors, s.accentColor, (c) => _set((s) => s.copyWith(accentColor: c))),
                  _slider('Corner radius', s.radius, 0, 40, (v) => _set((s) => s.copyWith(radius: v), save: false), () => _n.commit()),
                  _slider('Border', s.borderWidth, 0, 6, (v) => _set((s) => s.copyWith(borderWidth: v), save: false), () => _n.commit()),
                  if (s.borderWidth > 0) _swatches('Border colour', _textColors, s.borderColor, (c) => _set((s) => s.copyWith(borderColor: c))),
                  SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Shadow'), value: s.shadow, onChanged: (v) => _set((s) => s.copyWith(shadow: v))),

                  // ---------------- formats
                  _head('Formats'),
                  _choice<CoordFormat>('Coordinates', CoordFormat.values, s.coordFormat, (v) => v == CoordFormat.decimal ? '12.345678°' : '12°20′44″', (v) => _set((s) => s.copyWith(coordFormat: v))),
                  _choice<DateStyle>('Date', DateStyle.values, s.dateStyle, (v) => switch (v) { DateStyle.dmy => 'DD/MM/YYYY', DateStyle.mdy => 'MM/DD/YYYY', DateStyle.ymd => 'YYYY-MM-DD' }, (v) => _set((s) => s.copyWith(dateStyle: v))),
                  SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('24-hour clock'), value: s.hour24, onChanged: (v) => _set((s) => s.copyWith(hour24: v))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: Theme.of(context).colorScheme.primary)),
      );

  Widget _field(TextEditingController c, String hint, ValueChanged<String> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          maxLength: 80,
          decoration: InputDecoration(labelText: hint, isDense: true, border: const OutlineInputBorder(), counterText: ''),
          onChanged: onChanged,
        ),
      );

  Widget _slider(String label, double v, double min, double max, ValueChanged<double> onChanged, VoidCallback onEnd) => Row(
        children: [
          SizedBox(width: 128, child: Text(label, style: const TextStyle(fontSize: 13))),
          Expanded(child: Slider(value: v.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged, onChangeEnd: (_) => onEnd())),
        ],
      );

  Widget _choice<T>(String label, List<T> values, T current, String Function(T) text, ValueChanged<T> onPick) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(width: 96, child: Text(label, style: const TextStyle(fontSize: 13))),
            Expanded(
              child: Wrap(spacing: 6, children: [
                for (final v in values) ChoiceChip(label: Text(text(v), style: const TextStyle(fontSize: 12)), selected: v == current, onSelected: (_) => onPick(v)),
              ]),
            ),
          ],
        ),
      );

  Widget _swatches(String label, List<int> colors, int current, ValueChanged<int> onPick) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 96, child: Text(label, style: const TextStyle(fontSize: 13))),
            Expanded(
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                for (final c in colors)
                  GestureDetector(
                    onTap: () => onPick(c),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(color: c == current ? Theme.of(context).colorScheme.primary : Colors.grey.shade500, width: c == current ? 3 : 1),
                      ),
                    ),
                  ),
              ]),
            ),
          ],
        ),
      );
}
