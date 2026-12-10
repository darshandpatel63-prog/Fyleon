import 'package:flutter/material.dart';

import 'line_diff.dart';
import 'local_history.dart';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// Shows saved versions of the file. Returns the text to restore (or null). Restoring only fills the editor; the user still taps Save.
Future<String?> showHistorySheet(BuildContext context, {required LocalHistory history, required String filePath, required String currentText}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _HistorySheet(history: history, filePath: filePath, currentText: currentText),
  );
}

class _HistorySheet extends StatefulWidget {
  const _HistorySheet({required this.history, required this.filePath, required this.currentText});

  final LocalHistory history;
  final String filePath;
  final String currentText;

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  List<HistoryEntry>? _entries;
  HistoryEntry? _selected;
  String _old = '';
  DiffResult? _diff;

  @override
  void initState() {
    super.initState();
    widget.history.list(widget.filePath).then((l) {
      if (mounted) setState(() => _entries = l);
    });
  }

  Future<void> _select(HistoryEntry e) async {
    final text = await widget.history.read(e);
    if (!mounted) return;
    setState(() {
      _selected = e;
      _old = text;
      _diff = diffLines(text, widget.currentText);
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.75;
    final entries = _entries;
    Widget body;
    if (entries == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (entries.isEmpty) {
      body = const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No older versions yet.\nA version is kept every time you save.', textAlign: TextAlign.center)));
    } else if (_selected == null) {
      body = ListView(children: [
        for (final e in entries)
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: Text(_ago(e.time)),
            subtitle: Text('${e.size} bytes'),
            onTap: () => _select(e),
          ),
      ]);
    } else {
      final d = _diff!;
      body = Column(children: [
        ListTile(
          dense: true,
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => setState(() => _selected = null)),
          title: Text(d.tooLarge ? 'Too big to compare line by line' : (d.identical ? 'Same as now' : 'Red = in old version, green = in current text (+${d.added} / -${d.removed})')),
        ),
        Expanded(
          child: d.tooLarge
              ? const SizedBox.shrink()
              : ListView.builder(
                  itemCount: d.lines.length,
                  itemBuilder: (ctx, i) {
                    final l = d.lines[i];
                    final color = switch (l.kind) {
                      DiffKind.added => Colors.green.withValues(alpha: 0.22),
                      DiffKind.removed => Colors.red.withValues(alpha: 0.22),
                      DiffKind.same => null,
                    };
                    final mark = switch (l.kind) { DiffKind.added => '+ ', DiffKind.removed => '- ', DiffKind.same => '  ' };
                    return Container(
                      color: color,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
                      child: Text('$mark${l.text}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: d.identical ? null : () => Navigator.pop(context, _old),
              icon: const Icon(Icons.restore_rounded),
              label: const Text('Restore this version into the editor'),
            ),
          ),
        ),
      ]);
    }
    return SizedBox(height: height, child: body);
  }
}
