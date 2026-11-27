import 'package:flutter/material.dart';

import '../../shared/widgets/bottom_safe.dart';
import 'format_catalog.dart';

/// Settings > Supported formats (blueprint section 11): search by name or extension, category chips,
/// what Fyleon can do per format family (Inspect / View / View + edit) and honest notes.
class SupportedFormatsScreen extends StatefulWidget {
  const SupportedFormatsScreen({super.key});

  @override
  State<SupportedFormatsScreen> createState() => _SupportedFormatsScreenState();
}

class _SupportedFormatsScreenState extends State<SupportedFormatsScreen> {
  String _q = '';
  FormatCategory? _cat;
  ReadLevel? _level;

  Color _levelColor(ReadLevel l, ColorScheme s) => switch (l) {
        ReadLevel.edit => const Color(0xFF1F9D55),
        ReadLevel.view => s.primary,
        ReadLevel.inspect => s.onSurfaceVariant,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = searchFormats(_q, category: _cat).where((f) => _level == null || f.level == _level).toList();
    final viewCount = formatCatalog.where((f) => f.level != ReadLevel.inspect).fold<int>(0, (a, f) => a + f.extensions.length);
    return Scaffold(
      appBar: AppBar(title: const Text('Supported formats')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded), hintText: 'Format or extension (.dwg, gpx, font...)', border: OutlineInputBorder()),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '$catalogExtensionCount extensions known - $viewCount open in a real viewer, the rest in the Inspector (type, facts, hex, checksums, "Open with").',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final l in ReadLevel.values.reversed)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(label: Text(l.label), selected: _level == l, onSelected: (v) => setState(() => _level = v ? l : null)),
                  ),
                const VerticalDivider(),
                for (final c in FormatCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(c.label), selected: _cat == c, onSelected: (v) => setState(() => _cat = v ? c : null)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text('Not in the list yet. Fyleon still shows its type, size, hex and checksums.', textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)))
                : ListView.builder(
                    padding: EdgeInsets.only(bottom: bottomInset(context) + 24),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final f = list[i];
                      final col = _levelColor(f.level, scheme);
                      return ListTile(
                        title: Row(
                          children: [
                            Expanded(child: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(border: Border.all(color: col), borderRadius: BorderRadius.circular(10)),
                              child: Text(f.level.label, style: TextStyle(color: col, fontSize: 11.5, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${f.category.label}\n${f.extensions.map((e) => '.$e').join('  ')}${f.note.isEmpty ? '' : '\n${f.note}'}',
                          style: const TextStyle(fontSize: 12.5, height: 1.35),
                        ),
                        isThreeLine: true,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
