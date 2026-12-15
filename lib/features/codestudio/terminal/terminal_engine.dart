import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../forge/forge_runner.dart' show ShellExecutor;
import 'terminal_parse.dart';

/// The Fyleon terminal, level 1: built-in commands written in Dart. They work the same on Android and on desktop, stay INSIDE the
/// project folder, and never pretend: a command that does not exist says so. A real system shell is only used when it is
/// enabled (always asked first on dangerous commands). Nothing starts until the terminal screen is opened.

class TerminalResult {
  const TerminalResult(this.code, this.lines, {this.clear = false});

  final int code;
  final List<String> lines;
  final bool clear;
}

class TerminalHooks {
  const TerminalHooks({required this.confirm, required this.moveToTrash, this.shell, this.systemShellEnabled = false, this.platformInfo = ''});

  /// Asks the user (a dialog in the app). Must return false when the user says no.
  final Future<bool> Function(String message) confirm;

  /// Fyleon Trash (restore for 30 days). `rm` never deletes for good.
  final Future<void> Function(String absPath) moveToTrash;

  /// A real shell, or null when this device has none. Used only when [systemShellEnabled].
  final ShellExecutor? shell;
  final bool systemShellEnabled;
  final String platformInfo;
}

const _maxCatBytes = 1024 * 1024;

class TerminalSession {
  TerminalSession({required this.root, required this.hooks}) : cwd = p.normalize(root);

  final String root;
  final TerminalHooks hooks;
  String cwd;
  final List<String> history = [];

  /// Prompt path: "/" is the project folder.
  String get prompt {
    final rel = p.relative(cwd, from: root).replaceAll('\\', '/');
    return rel == '.' ? '/' : '/$rel';
  }

  static const builtIns = ['help', 'pwd', 'cd', 'ls', 'cat', 'head', 'tail', 'mkdir', 'touch', 'cp', 'mv', 'rm', 'echo', 'grep', 'find', 'wc', 'tree', 'sha256sum', 'info', 'history', 'clear', 'date', 'sys'];

  /// Absolute path of [arg] (relative to the current folder; "/x" means project/x). Throws when it leaves the project.
  String resolve(String arg) {
    final base = arg.startsWith('/') ? p.join(root, arg.substring(1)) : p.join(cwd, arg);
    final full = p.normalize(base);
    if (!(p.equals(full, root) || p.isWithin(root, full))) throw const _TermError('That path is outside the project. The terminal stays inside the project folder.');
    return full;
  }

  Future<TerminalResult> run(String line, {void Function(String)? onLine, bool Function()? cancelled}) async {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return const TerminalResult(0, []);
    history.add(trimmed);
    if (history.length > 200) history.removeAt(0);
    List<String> words;
    try {
      words = splitCommandLine(trimmed);
    } on FormatException catch (e) {
      return TerminalResult(2, [e.message]);
    }
    if (words.isEmpty) return const TerminalResult(0, []);
    final cmd = words.first;
    final args = words.sublist(1);
    try {
      if (cmd == 'sys') return await _external(args.join(' '), trimmed, onLine, cancelled);
      if (builtIns.contains(cmd)) {
        if (usesShellSyntax(trimmed) && cmd != 'echo' && cmd != 'grep' && cmd != 'find') {
          return const TerminalResult(2, ['The built-in terminal does not understand pipes, redirects, ";", "&&" or \$variables. Run one command at a time, or use "sys <command>" on a computer with a real shell.']);
        }
        return await _builtIn(cmd, args);
      }
      if (hooks.systemShellEnabled && hooks.shell != null) return await _external(trimmed, trimmed, onLine, cancelled);
      return TerminalResult(127, ['$cmd: command not found.', 'Built-in commands: ${builtIns.where((c) => c != 'sys').join(', ')}.', hooks.shell == null ? 'This device has no system shell, so only the built-in commands exist here.' : 'Real system commands are switched off. Switch them on in the terminal menu (you will be asked before dangerous ones).']);
    } on _TermError catch (e) {
      return TerminalResult(1, [e.message]);
    } on FileSystemException catch (e) {
      return TerminalResult(1, ['${e.message}${e.path == null ? '' : ': ${p.relative(e.path!, from: root)}'}']);
    }
  }

  Future<TerminalResult> _external(String command, String original, void Function(String)? onLine, bool Function()? cancelled) async {
    final sh = hooks.shell;
    if (sh == null) return const TerminalResult(127, ['This device has no system shell. Only built-in commands exist.']);
    if (!hooks.systemShellEnabled) return const TerminalResult(1, ['Real system commands are switched off. Switch them on in the terminal menu first.']);
    if (command.trim().isEmpty) return const TerminalResult(2, ['sys needs a command, for example: sys git --version']);
    if (isDangerousShellCommand(command) && !await hooks.confirm('DANGEROUS COMMAND\n\n$command\n\nThis can delete data or change the computer and cannot be undone by Fyleon. Run it?')) {
      return const TerminalResult(1, ['Cancelled. The command was not run.']);
    }
    final lines = <String>[];
    final code = await sh.run(command, workspace: cwd, timeout: const Duration(minutes: 2), cancelled: cancelled ?? () => false, onLine: (l) {
      lines.add(l);
      onLine?.call(l);
    });
    return TerminalResult(code, onLine == null ? lines : const []);
  }

  Future<TerminalResult> _builtIn(String cmd, List<String> a) async {
    final flags = a.where((x) => x.startsWith('-') && x.length > 1 && !RegExp(r'^-\d').hasMatch(x)).toList();
    final rest = a.where((x) => !flags.contains(x)).toList();
    bool has(String f) => flags.any((x) => x.startsWith('-') && !x.startsWith('--') && x.contains(f));
    switch (cmd) {
      case 'help':
        return TerminalResult(0, _help(rest.isEmpty ? null : rest.first));
      case 'pwd':
        return TerminalResult(0, [prompt]);
      case 'clear':
        return const TerminalResult(0, [], clear: true);
      case 'date':
        return TerminalResult(0, [DateTime.now().toIso8601String()]);
      case 'history':
        return TerminalResult(0, [for (var i = 0; i < history.length; i++) '${i + 1}  ${history[i]}']);
      case 'info':
        return TerminalResult(0, ['Project: ${p.basename(root)}', 'Folder: $prompt', 'Platform: ${hooks.platformInfo}', 'Commands: built-in (Dart) ${hooks.systemShellEnabled && hooks.shell != null ? '+ system shell ON' : '(system shell off or not available)'}', 'The terminal stays inside the project folder.']);
      case 'echo':
        return TerminalResult(0, [a.join(' ')]);
      case 'cd':
        final target = rest.isEmpty ? root : resolve(rest.first);
        if (!Directory(target).existsSync()) throw _TermError('${rest.first}: not a folder.');
        cwd = target;
        return const TerminalResult(0, []);
      case 'ls':
        return TerminalResult(0, _ls(rest.isEmpty ? cwd : resolve(rest.first), all: has('a'), long: has('l')));
      case 'cat':
        if (rest.isEmpty) throw const _TermError('cat: which file?');
        return TerminalResult(0, [for (final f in rest) ..._readLines(resolve(f))]);
      case 'head':
      case 'tail':
        if (rest.isEmpty) throw _TermError('$cmd: which file?');
        final n = _numberFlag(a) ?? 10;
        final ls = _readLines(resolve(rest.last));
        return TerminalResult(0, cmd == 'head' ? ls.take(n).toList() : ls.skip(ls.length > n ? ls.length - n : 0).toList());
      case 'mkdir':
        if (rest.isEmpty) throw const _TermError('mkdir: folder name?');
        for (final d in rest) {
          final dir = Directory(resolve(d));
          if (dir.existsSync() && !has('p')) throw _TermError('$d: already exists.');
          dir.createSync(recursive: has('p'));
        }
        return const TerminalResult(0, []);
      case 'touch':
        if (rest.isEmpty) throw const _TermError('touch: file name?');
        for (final f in rest) {
          final file = File(resolve(f));
          if (file.existsSync()) {
            file.setLastModifiedSync(DateTime.now());
          } else {
            file.createSync(recursive: false);
          }
        }
        return const TerminalResult(0, []);
      case 'cp':
        return _cp(rest, recursive: has('r') || has('R'));
      case 'mv':
        return _mv(rest);
      case 'rm':
        return _rm(rest, recursive: has('r') || has('R'));
      case 'grep':
        return _grep(rest, ignoreCase: has('i'), numbers: has('n'), recursive: has('r'));
      case 'find':
        return _find(a);
      case 'wc':
        if (rest.isEmpty) throw const _TermError('wc: which file?');
        return TerminalResult(0, [
          for (final f in rest) () {
            final text = utf8.decode(_readBytes(resolve(f)), allowMalformed: true);
            final bytes = File(resolve(f)).lengthSync();
            return '${text.isEmpty ? 0 : text.split('\n').length - (text.endsWith('\n') ? 1 : 0)} ${text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length} $bytes $f';
          }(),
        ]);
      case 'sha256sum':
        if (rest.isEmpty) throw const _TermError('sha256sum: which file?');
        return TerminalResult(0, [for (final f in rest) '${sha256.convert(_readBytes(resolve(f), limit: 200 * 1024 * 1024))}  $f']);
      case 'tree':
        final depth = _numberFlag(a, names: const ['-L']) ?? 2;
        String? dirArg;
        for (var i = 0; i < a.length; i++) {
          if (a[i] == '-L') {
            i++; // the number after -L is not a folder
            continue;
          }
          if (!a[i].startsWith('-')) dirArg = a[i];
        }
        final start = dirArg == null ? cwd : resolve(dirArg);
        final out = <String>['${p.basename(start)}/'];
        _tree(Directory(start), '', depth, out);
        return TerminalResult(0, out.take(400).toList());
    }
    return TerminalResult(127, ['$cmd: not implemented']);
  }

  // ---------------------------------------------------------------- helpers

  List<String> _help(String? topic) {
    const docs = {
      'ls': 'ls [-a] [-l] [folder] - list files (-a hidden, -l size and date)',
      'cd': 'cd [folder] - go to a folder (never outside the project)',
      'cat': 'cat file... - show a text file (up to 1 MB)',
      'head': 'head [-n N] file - first N lines (default 10)',
      'tail': 'tail [-n N] file - last N lines',
      'mkdir': 'mkdir [-p] folder... - make folders',
      'touch': 'touch file... - make an empty file',
      'cp': 'cp [-r] from to - copy (asks before replacing)',
      'mv': 'mv from to - move / rename (asks before replacing)',
      'rm': 'rm [-r] path... - move to the Fyleon Trash (asks first, restorable for 30 days)',
      'grep': 'grep [-i] [-n] [-r] text [path...] - find text in files (plain text, not a pattern)',
      'find': 'find [folder] [-name *.dart] - find files by name',
      'wc': 'wc file... - lines, words, bytes',
      'tree': 'tree [folder] [-L depth] - folder tree',
      'sha256sum': 'sha256sum file... - checksum',
      'sys': 'sys <command> - run a REAL system command (needs a computer with a shell, or the system shell switched on)',
      'info': 'info - platform and what this terminal can do',
    };
    if (topic != null) return [docs[topic] ?? '$topic: no help for this.'];
    return ['Fyleon terminal - built-in commands (work on phone and desktop):', ...docs.values.map((d) => '  $d'), '  pwd, echo, date, history, clear', 'No pipes or redirects. The terminal stays inside the project folder.'];
  }

  int? _numberFlag(List<String> a, {List<String> names = const ['-n']}) {
    for (var i = 0; i < a.length - 1; i++) {
      if (names.contains(a[i])) return int.tryParse(a[i + 1]);
    }
    for (final x in a) {
      final m = RegExp(r'^-(\d+)$').firstMatch(x);
      if (m != null) return int.parse(m.group(1)!);
    }
    return null;
  }

  List<int> _readBytes(String path, {int limit = _maxCatBytes}) {
    final f = File(path);
    if (!f.existsSync()) throw _TermError('${p.relative(path, from: root)}: no such file.');
    if (f.lengthSync() > limit) throw _TermError('${p.basename(path)}: too big (limit ${limit ~/ (1024 * 1024)} MB).');
    return f.readAsBytesSync();
  }

  List<String> _readLines(String path) {
    final bytes = _readBytes(path);
    if (bytes.take(4000).contains(0)) throw _TermError('${p.basename(path)}: binary file.');
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = const LineSplitter().convert(text);
    return lines;
  }

  List<String> _ls(String path, {required bool all, required bool long}) {
    if (File(path).existsSync()) return [p.basename(path)];
    final dir = Directory(path);
    if (!dir.existsSync()) throw _TermError('${p.relative(path, from: root)}: no such folder.');
    final items = dir.listSync(followLinks: false).where((e) => all || !p.basename(e.path).startsWith('.')).toList()
      ..sort((x, y) {
        final dx = x is Directory ? 0 : 1;
        final dy = y is Directory ? 0 : 1;
        return dx != dy ? dx - dy : p.basename(x.path).toLowerCase().compareTo(p.basename(y.path).toLowerCase());
      });
    return [
      for (final e in items)
        long
            ? '${e is Directory ? 'd' : '-'} ${(e is File ? e.lengthSync() : 0).toString().padLeft(9)} ${e.statSync().modified.toIso8601String().substring(0, 16).replaceAll('T', ' ')} ${p.basename(e.path)}${e is Directory ? '/' : ''}'
            : '${p.basename(e.path)}${e is Directory ? '/' : ''}',
    ];
  }

  void _tree(Directory d, String prefix, int depth, List<String> out) {
    if (depth <= 0 || out.length > 400) return;
    final items = d.listSync(followLinks: false).where((e) => !p.basename(e.path).startsWith('.') && !const {'node_modules', 'build'}.contains(p.basename(e.path))).toList()
      ..sort((x, y) => p.basename(x.path).toLowerCase().compareTo(p.basename(y.path).toLowerCase()));
    for (var i = 0; i < items.length; i++) {
      final last = i == items.length - 1;
      final e = items[i];
      out.add('$prefix${last ? '`-- ' : '|-- '}${p.basename(e.path)}${e is Directory ? '/' : ''}');
      if (e is Directory) _tree(e, '$prefix${last ? '    ' : '|   '}', depth - 1, out);
    }
  }

  Future<TerminalResult> _cp(List<String> rest, {required bool recursive}) async {
    if (rest.length != 2) throw const _TermError('cp: use  cp [-r] from to');
    final from = resolve(rest[0]);
    var to = resolve(rest[1]);
    final isDir = Directory(from).existsSync();
    if (!isDir && !File(from).existsSync()) throw _TermError('${rest[0]}: no such file or folder.');
    if (isDir && !recursive) throw _TermError('${rest[0]} is a folder. Use cp -r.');
    if (Directory(to).existsSync()) to = p.join(to, p.basename(from));
    if (p.equals(from, to) || (isDir && p.isWithin(from, to))) throw const _TermError('cp: cannot copy a folder into itself.');
    if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound && !await hooks.confirm('${p.relative(to, from: root)} already exists. Replace it?')) {
      return const TerminalResult(1, ['Cancelled.']);
    }
    if (isDir) {
      void copyDir(Directory s, Directory d) {
        d.createSync(recursive: true);
        for (final e in s.listSync(followLinks: false)) {
          final target = p.join(d.path, p.basename(e.path));
          if (e is Directory) {
            copyDir(e, Directory(target));
          } else if (e is File) {
            e.copySync(target);
          }
        }
      }

      copyDir(Directory(from), Directory(to));
    } else {
      Directory(p.dirname(to)).createSync(recursive: true);
      File(from).copySync(to);
    }
    return const TerminalResult(0, []);
  }

  Future<TerminalResult> _mv(List<String> rest) async {
    if (rest.length != 2) throw const _TermError('mv: use  mv from to');
    final from = resolve(rest[0]);
    var to = resolve(rest[1]);
    if (p.equals(from, root)) throw const _TermError('mv: the project folder itself cannot be moved.');
    final type = FileSystemEntity.typeSync(from);
    if (type == FileSystemEntityType.notFound) throw _TermError('${rest[0]}: no such file or folder.');
    if (Directory(to).existsSync()) to = p.join(to, p.basename(from));
    if (p.isWithin(from, to)) throw const _TermError('mv: cannot move a folder into itself.');
    if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound && !await hooks.confirm('${p.relative(to, from: root)} already exists. Replace it?')) {
      return const TerminalResult(1, ['Cancelled.']);
    }
    Directory(p.dirname(to)).createSync(recursive: true);
    if (type == FileSystemEntityType.directory) {
      Directory(from).renameSync(to);
    } else {
      File(from).renameSync(to);
    }
    return const TerminalResult(0, []);
  }

  Future<TerminalResult> _rm(List<String> rest, {required bool recursive}) async {
    if (rest.isEmpty) throw const _TermError('rm: which file?');
    final targets = <String>[];
    for (final r in rest) {
      final path = resolve(r);
      if (p.equals(path, root) || p.equals(path, cwd) && p.equals(cwd, root)) throw const _TermError('rm: the project folder itself is never removed.');
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.notFound) throw _TermError('$r: no such file or folder.');
      if (type == FileSystemEntityType.directory && !recursive) throw _TermError('$r is a folder. Use rm -r.');
      targets.add(path);
    }
    final names = targets.map((t) => p.relative(t, from: root)).join('\n');
    if (!await hooks.confirm('Move to the Fyleon Trash (you can restore it for 30 days)?\n\n$names')) return const TerminalResult(1, ['Cancelled.']);
    for (final t in targets) {
      await hooks.moveToTrash(t);
      if (p.isWithin(t, cwd) || p.equals(t, cwd)) cwd = root;
    }
    return TerminalResult(0, ['Moved ${targets.length} item(s) to the Trash.']);
  }

  TerminalResult _grep(List<String> rest, {required bool ignoreCase, required bool numbers, required bool recursive}) {
    if (rest.isEmpty) throw const _TermError('grep: what to look for?');
    final needle = ignoreCase ? rest.first.toLowerCase() : rest.first;
    final paths = rest.length > 1 ? rest.sublist(1).map(resolve).toList() : [cwd];
    final out = <String>[];
    void scan(File f) {
      if (out.length >= 200 || f.lengthSync() > _maxCatBytes) return;
      final bytes = f.readAsBytesSync();
      if (bytes.take(4000).contains(0)) return;
      final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
      for (var i = 0; i < lines.length && out.length < 200; i++) {
        if ((ignoreCase ? lines[i].toLowerCase() : lines[i]).contains(needle)) out.add('${p.relative(f.path, from: cwd)}:${numbers ? '${i + 1}:' : ''}${lines[i]}');
      }
    }

    void walk(Directory d) {
      for (final e in d.listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (!name.startsWith('.') && !const {'node_modules', 'build'}.contains(name)) walk(e);
        } else if (e is File) {
          scan(e);
        }
      }
    }

    for (final path in paths) {
      if (File(path).existsSync()) {
        scan(File(path));
      } else if (Directory(path).existsSync()) {
        if (!recursive && rest.length > 1) throw _TermError('${p.relative(path, from: cwd)} is a folder. Use grep -r.');
        walk(Directory(path));
      } else {
        throw _TermError('${p.relative(path, from: root)}: no such file or folder.');
      }
    }
    return TerminalResult(out.isEmpty ? 1 : 0, out);
  }

  TerminalResult _find(List<String> a) {
    String start = cwd;
    String? name;
    for (var i = 0; i < a.length; i++) {
      if (a[i] == '-name' && i + 1 < a.length) {
        name = a[++i];
      } else if (!a[i].startsWith('-')) {
        start = resolve(a[i]);
      }
    }
    if (!Directory(start).existsSync()) throw const _TermError('find: no such folder.');
    final out = <String>[];
    void walk(Directory d) {
      for (final e in d.listSync(followLinks: false)) {
        if (out.length >= 300) return;
        final base = p.basename(e.path);
        if (name == null || globMatch(name, base)) out.add(p.relative(e.path, from: start).replaceAll('\\', '/'));
        if (e is Directory && !const {'.git', 'node_modules', 'build', '.dart_tool'}.contains(base)) walk(e);
      }
    }

    walk(Directory(start));
    out.sort();
    return TerminalResult(0, out);
  }
}

class _TermError implements Exception {
  const _TermError(this.message);

  final String message;
}
