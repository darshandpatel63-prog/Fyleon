import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../files/domain/file_item.dart';
import '../format_scaffold.dart';
import '../parsers/csv_parser.dart';
import '../parsers/doc_parsers.dart';

class _Csv {
  const _Csv(this.rows, this.delimiter, this.truncated);

  final List<List<String>> rows;
  final String delimiter;
  final bool truncated;
}

const _maxRows = 200000;

Future<_Csv> _loadCsv(String path) async {
  final bytes = await File(path).readAsBytes();
  final text = utf8.decode(bytes, allowMalformed: true);
  final ext = path.split('.').last.toLowerCase();
  final d = detectDelimiter(text, ext: ext);
  final rows = parseDelimited(text, delimiter: d, maxRows: _maxRows);
  return _Csv(rows, d, rows.length >= _maxRows);
}

Future<List<SheetData>> _loadOds(String path) async => parseOds(await File(path).readAsBytes());

/// CSV / TSV: sticky header row, row numbers, tap a header to sort, search, first row as header on / off.
class CsvViewerScreen extends StatelessWidget {
  const CsvViewerScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: item,
      body: FormatLoader<_Csv>(
        load: () => compute(_loadCsv, item.path),
        builder: (context, data) => TableView(
          rows: data.rows,
          note: '${data.rows.length} rows - separator ${data.delimiter == '\t' ? 'tab' : '"${data.delimiter}"'}${data.truncated ? ' - stopped at $_maxRows rows' : ''}',
        ),
      ),
    );
  }
}

/// OpenDocument spreadsheet: one tab per sheet.
class OdsViewerScreen extends StatelessWidget {
  const OdsViewerScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: item,
      body: FormatLoader<List<SheetData>>(
        load: () => compute(_loadOds, item.path),
        builder: (context, sheets) {
          if (sheets.isEmpty) return const FormatMessage(icon: Icons.table_chart_outlined, text: 'No sheets in this file.');
          return DefaultTabController(
            length: sheets.length,
            child: Column(
              children: [
                if (sheets.length > 1) TabBar(isScrollable: true, tabs: [for (final s in sheets) Tab(text: s.name)]),
                Expanded(
                  child: TabBarView(
                    physics: const NeverScrollableScrollPhysics(), // horizontal swipes scroll the table
                    children: [for (final s in sheets) TableView(rows: s.rows, firstRowHeader: false, note: '${s.rows.length} rows')],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _colName(int i) {
  var n = i;
  var s = '';
  do {
    s = String.fromCharCode(65 + n % 26) + s;
    n = n ~/ 26 - 1;
  } while (n >= 0);
  return s;
}

/// Big tables stay smooth: only visible rows are built; all columns scroll together sideways.
class TableView extends StatefulWidget {
  const TableView({super.key, required this.rows, this.firstRowHeader = true, this.note});

  final List<List<String>> rows;
  final bool firstRowHeader;
  final String? note;

  @override
  State<TableView> createState() => _TableViewState();
}

class _TableViewState extends State<TableView> {
  late bool _header = widget.firstRowHeader && widget.rows.length > 1;
  int? _sortCol;
  bool _asc = true;
  String _q = '';
  late List<double> _widths = _measure();
  final _h = ScrollController();

  int get _cols => widget.rows.fold(0, (a, r) => math.max(a, r.length));

  List<double> _measure() {
    final w = List<double>.filled(_cols, 60);
    for (final r in widget.rows.take(300)) {
      for (var c = 0; c < r.length; c++) {
        final len = r[c].split('\n').first.length;
        w[c] = math.max(w[c], math.min(320, 24 + len * 8.0));
      }
    }
    return w;
  }

  List<List<String>> get _body {
    var rows = _header ? widget.rows.sublist(1) : widget.rows;
    if (_q.isNotEmpty) {
      final q = _q.toLowerCase();
      rows = rows.where((r) => r.any((c) => c.toLowerCase().contains(q))).toList();
    }
    final sc = _sortCol;
    if (sc != null) {
      rows = [...rows]..sort((a, b) {
          final r = compareCells(sc < a.length ? a[sc] : '', sc < b.length ? b[sc] : '');
          return _asc ? r : -r;
        });
    }
    return rows;
  }

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (widget.rows.isEmpty) return const FormatMessage(icon: Icons.table_rows_outlined, text: 'This table is empty.');
    final cols = _cols;
    if (_widths.length != cols) _widths = _measure();
    final header = _header ? widget.rows.first : [for (var i = 0; i < cols; i++) _colName(i)];
    final body = _body;
    const numW = 56.0;
    final total = numW + _widths.fold(0.0, (a, b) => a + b);
    Widget cell(String t, double w, {bool head = false, int? col}) => GestureDetector(
          onTap: col == null
              ? null
              : () => setState(() {
                    if (_sortCol == col) {
                      _asc = !_asc;
                    } else {
                      _sortCol = col;
                      _asc = true;
                    }
                  }),
          onLongPress: head
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: t));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cell copied'), duration: Duration(seconds: 1)));
                },
          child: Container(
            width: w,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(border: Border(right: BorderSide(color: scheme.outlineVariant, width: 0.5))),
            child: Row(
              children: [
                Expanded(
                  child: Text(t, maxLines: head ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: head ? FontWeight.w800 : FontWeight.w400, fontSize: 13)),
                ),
                if (col != null && _sortCol == col) Icon(_asc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14),
              ],
            ),
          ),
        );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded), hintText: 'Search in the table', border: OutlineInputBorder()),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(label: const Text('Header'), selected: _header, onSelected: (v) => setState(() => _header = v)),
            ],
          ),
        ),
        if (widget.note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text('${widget.note}${_q.isEmpty ? '' : ' - ${body.length} found'}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
          ),
        Expanded(
          child: Scrollbar(
            controller: _h,
            child: SingleChildScrollView(
              controller: _h,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: total,
                child: Column(
                  children: [
                    Container(
                      color: scheme.surfaceContainerHighest,
                      child: Row(children: [
                        cell('#', numW, head: true),
                        for (var c = 0; c < cols; c++) cell(c < header.length ? header[c] : '', _widths[c], head: true, col: c),
                      ]),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: body.length,
                        itemExtent: 44,
                        itemBuilder: (context, i) {
                          final r = body[i];
                          return Container(
                            decoration: BoxDecoration(
                              color: i.isOdd ? scheme.surfaceContainerLow : null,
                              border: Border(bottom: BorderSide(color: scheme.outlineVariant, width: 0.5)),
                            ),
                            child: Row(children: [
                              cell('${i + 1}', numW, head: true),
                              for (var c = 0; c < cols; c++) cell(c < r.length ? r[c] : '', _widths[c]),
                            ]),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
