import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../files/data/trash_service.dart';
import '../forge/forge_runner.dart';
import 'terminal_engine.dart';

/// The Fyleon terminal for one project. It starts only when this screen is opened and ends when it is closed.
/// Level 1: built-in commands (phone and desktop, inside the project folder). Level 2 (switch in the menu): real system
/// commands through the shell of this device; dangerous ones always ask first. No banner ad here.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.root});

  final String root;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _Line {
  const _Line(this.text, {this.kind = 0});

  final String text;

  /// 0 output, 1 typed command, 2 error / non-zero exit, 3 note
  final int kind;
}

class _TerminalScreenState extends State<TerminalScreen> {
  late TerminalSession _live;
  final _lines = <_Line>[];
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _systemShell = false;
  bool _running = false;
  bool _stop = false;
  int _historyPos = -1;

  bool get _hasShell => !Platform.isIOS;

  String get _platform => '${Platform.operatingSystem} ${Platform.operatingSystemVersion.split(' ').take(2).join(' ')}, ${Platform.numberOfProcessors} cores';

  TerminalSession _newSession({required bool systemShell, String? cwd, List<String> history = const []}) => TerminalSession(
        root: widget.root,
        hooks: TerminalHooks(
          confirm: _confirm,
          moveToTrash: (path) async {
            await moveToTrash(path);
          },
          shell: _hasShell ? const PlatformShell() : null,
          systemShellEnabled: systemShell,
          platformInfo: 'built-in terminal; $_platform',
        ),
      )
        ..cwd = cwd ?? widget.root
        ..history.addAll(history);

  @override
  void initState() {
    super.initState();
    _live = _newSession(systemShell: false);
    _add('Fyleon terminal. Built-in commands work on phone and desktop and stay inside the project. Type  help  to see them.', kind: 3);
  }

  @override
  void dispose() {
    _stop = true; // closing the screen stops a running command
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _rebuildSession() => _live = _newSession(systemShell: _systemShell, cwd: _live.cwd, history: _live.history);

  Future<bool> _confirm(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Please confirm'),
          content: SingleChildScrollView(child: Text(message)),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes'))],
        ),
      ) ??
      false;

  void _add(String text, {int kind = 0}) {
    if (!mounted) return;
    setState(() => _lines.add(_Line(text, kind: kind)));
    if (_lines.length > 3000) _lines.removeRange(0, _lines.length - 3000);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _submit([String? override]) async {
    final line = (override ?? _input.text).trim();
    if (line.isEmpty || _running) return;
    _input.clear();
    _historyPos = -1;
    _add('${_live.prompt} \$ $line', kind: 1);
    setState(() {
      _running = true;
      _stop = false;
    });
    final streamed = <String>[];
    final r = await _live.run(line, onLine: (l) {
      streamed.add(l);
      _add(l);
    }, cancelled: () => _stop);
    if (!mounted) return;
    if (r.clear) {
      setState(_lines.clear);
    }
    for (final l in r.lines) {
      _add(l, kind: r.code == 0 ? 0 : 2);
    }
    if (r.code != 0 && r.lines.isEmpty && streamed.isEmpty) _add('[exit ${r.code}]', kind: 2);
    setState(() => _running = false);
    _focus.requestFocus();
  }

  void _history(int dir) {
    final h = _live.history;
    if (h.isEmpty) return;
    _historyPos = (_historyPos + dir).clamp(-1, h.length - 1);
    final text = _historyPos < 0 ? '' : h[h.length - 1 - _historyPos];
    _input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  Future<void> _toggleSystem() async {
    if (_systemShell) {
      setState(() => _systemShell = false);
      _rebuildSession();
      _add('System commands are OFF. Only built-in commands.', kind: 3);
      return;
    }
    if (!_hasShell) {
      _add('This device has no system shell.', kind: 2);
      return;
    }
    final ok = await _confirm(Platform.isAndroid
        ? 'Switch on REAL system commands?\n\nAndroid\'s own small shell (sh and toybox) will run what you type, inside this project folder. It has no git, python, node or flutter. Dangerous commands still ask first. Everything stays inside Fyleon\'s permissions.'
        : 'Switch on REAL system commands?\n\nPrograms of your computer (git, flutter, python ...) will run what you type, in the current project folder, with YOUR user rights. Dangerous commands still ask first.');
    if (!ok || !mounted) return;
    setState(() => _systemShell = true);
    _rebuildSession();
    _add('System commands are ON. Unknown commands go to the real shell. Built-ins still win; use  sys <command>  to force the real one.', kind: 3);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Terminal - ${p.basename(widget.root)}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'system':
                  _toggleSystem();
                case 'clear':
                  setState(_lines.clear);
                case 'copy':
                  Clipboard.setData(ClipboardData(text: _lines.map((l) => l.text).join('\n')));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'system', checked: _systemShell, child: const Text('Real system commands')),
              const PopupMenuItem(value: 'clear', child: Text('Clear screen')),
              const PopupMenuItem(value: 'copy', child: Text('Copy everything')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Container(
            width: double.infinity,
            color: scheme.surfaceContainerHigh,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text('Built-in commands  |  inside the project  |  system commands: ${_systemShell ? 'ON' : (_hasShell ? 'off' : 'not available')}', style: const TextStyle(fontSize: 11)),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(10),
              itemCount: _lines.length,
              itemBuilder: (_, i) {
                final l = _lines[i];
                return SelectableText(
                  l.text,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: l.kind == 1 ? FontWeight.w800 : FontWeight.w400, color: l.kind == 2 ? scheme.error : (l.kind == 3 ? scheme.primary : null)),
                );
              },
            ),
          ),
          if (_running) const LinearProgressIndicator(minHeight: 2),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), children: [
              for (final q in ['ls', 'ls -la', 'pwd', 'cd ..', 'tree', 'help']) Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), child: ActionChip(label: Text(q), onPressed: _running ? null : () => _submit(q))),
              for (final k in ['/', '-', '.', '"']) Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), child: ActionChip(label: Text(k), onPressed: () => _input.text = '${_input.text}$k')),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, 6 + MediaQuery.of(context).viewInsets.bottom),
            child: Row(children: [
              Text('${_live.prompt} \$ ', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              Expanded(child: TextField(controller: _input, focusNode: _focus, enabled: !_running, autocorrect: false, enableSuggestions: false, style: const TextStyle(fontFamily: 'monospace'), decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'type a command'), onSubmitted: _submit)),
              IconButton(tooltip: 'Previous command', icon: const Icon(Icons.keyboard_arrow_up_rounded), onPressed: () => _history(1)),
              IconButton(tooltip: 'Next command', icon: const Icon(Icons.keyboard_arrow_down_rounded), onPressed: () => _history(-1)),
              _running ? IconButton(tooltip: 'Stop', icon: const Icon(Icons.stop_circle_rounded), onPressed: () => setState(() => _stop = true)) : IconButton(tooltip: 'Run', icon: const Icon(Icons.send_rounded), onPressed: _submit),
            ]),
          ),
        ]),
      ),
    );
  }
}
