import 'package:flutter/material.dart';

import 'project_scan.dart';

/// What the user tapped in the report: open this file at this line.
class ProblemTarget {
  const ProblemTarget(this.path, this.line);

  final String path; // relative, "/" separators
  final int line;
}

/// Project (or ZIP) problem report. Starts the scan only when opened. Pops with a [ProblemTarget] when a problem is tapped.
class ProblemsScreen extends StatefulWidget {
  const ProblemsScreen({super.key, required this.title, required this.run, this.onReport});

  final String title;
  final Future<ProjectReport> Function() run;
  final ValueChanged<ProjectReport>? onReport;

  @override
  State<ProblemsScreen> createState() => _ProblemsScreenState();
}

class _ProblemsScreenState extends State<ProblemsScreen> {
  ProjectReport? _report;
  String? _failed;
  bool _errorsOnly = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _report = null;
      _failed = null;
    });
    try {
      final r = await widget.run();
      widget.onReport?.call(r);
      if (mounted) setState(() => _report = r);
    } catch (_) {
      if (mounted) setState(() => _failed = 'The check could not finish.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _report;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [IconButton(tooltip: 'Check again', icon: const Icon(Icons.refresh_rounded), onPressed: _scan)],
      ),
      body: SafeArea(
        child: _failed != null
            ? Center(child: Text(_failed!))
            : r == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          r.clean
                              ? 'No problems found in ${r.scanned} files.'
                              : '${r.errors} errors, ${r.warnings} warnings in ${r.files.length} of ${r.scanned} files.',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'These are quick checks (brackets, JSON, HTML tags, Python indentation, YAML, merge-conflict markers, missing linked files). '
                          'They are not a compiler, so a clean report does not prove the code runs.${r.truncated ? ' The scan stopped at $maxScanFiles files.' : ''}',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                      if (!r.clean)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FilterChip(label: const Text('Errors only'), selected: _errorsOnly, onSelected: (v) => setState(() => _errorsOnly = v)),
                          ),
                        ),
                      for (final f in r.files)
                        if (!_errorsOnly || f.errors > 0)
                          ExpansionTile(
                            initiallyExpanded: r.files.length <= 3,
                            leading: Icon(f.errors > 0 ? Icons.error_rounded : Icons.warning_amber_rounded, color: f.errors > 0 ? scheme.error : Colors.orange),
                            title: Text(f.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${f.errors} errors, ${f.warnings} warnings'),
                            children: [
                              for (final pr in f.problems)
                                if (!_errorsOnly || pr.error)
                                  ListTile(
                                    dense: true,
                                    leading: Icon(pr.error ? Icons.error_outline_rounded : Icons.warning_amber_rounded, size: 18, color: pr.error ? scheme.error : Colors.orange),
                                    title: Text(pr.message),
                                    subtitle: Text('Line ${pr.line}, column ${pr.col}'),
                                    onTap: () => Navigator.pop(context, ProblemTarget(f.path, pr.line)),
                                  ),
                            ],
                          ),
                    ],
                  ),
      ),
    );
  }
}
