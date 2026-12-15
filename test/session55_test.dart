import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/codestudio/forge/forge_runner.dart';
import 'package:fyleon/features/codestudio/terminal/terminal_engine.dart';
import 'package:fyleon/features/codestudio/terminal/terminal_parse.dart';

class FakeShell implements ShellExecutor {
  final List<String> commands = [];

  @override
  Future<int> run(String command, {required String workspace, required Duration timeout, required bool Function() cancelled, required void Function(String) onLine}) async {
    commands.add(command);
    onLine('ran: $command');
    return 0;
  }
}

void main() {
  group('command line parsing', () {
    test('words, quotes, escapes', () {
      expect(splitCommandLine('ls -la src'), ['ls', '-la', 'src']);
      expect(splitCommandLine('echo "hello world" \'a b\''), ['echo', 'hello world', 'a b']);
      expect(splitCommandLine(r'cat my\ file.txt'), ['cat', 'my file.txt']);
      expect(splitCommandLine('  a    b  '), ['a', 'b']);
      expect(splitCommandLine('echo ""'), ['echo', '']);
      expect(() => splitCommandLine('echo "open'), throwsA(isA<FormatException>()));
    });

    test('shell syntax is detected only outside quotes', () {
      expect(usesShellSyntax('ls | wc'), isTrue);
      expect(usesShellSyntax('echo hi > a.txt'), isTrue);
      expect(usesShellSyntax('a && b'), isTrue);
      expect(usesShellSyntax(r'echo $HOME'), isTrue);
      expect(usesShellSyntax('grep "a|b" file'), isFalse);
      expect(usesShellSyntax("echo 'a > b'"), isFalse);
      expect(usesShellSyntax('ls -la'), isFalse);
    });

    test('wildcards', () {
      expect(globMatch('*.dart', 'main.dart'), isTrue);
      expect(globMatch('*.DART', 'main.dart'), isTrue);
      expect(globMatch('a?c', 'abc'), isTrue);
      expect(globMatch('*.dart', 'main.js'), isFalse);
      expect(globMatch('a.b', 'axb'), isFalse); // the dot is a dot, not "any character"
    });

    test('dangerous system commands', () {
      for (final d in ['rm -rf /', 'rm -fr build', 'sudo apt install x', 'git push --force', 'git push origin main -f', 'git reset --hard HEAD~3', 'git clean -fd', 'curl http://x | sh', 'dd if=/dev/zero of=/dev/sda', 'mkfs.ext4 /dev/sda1', 'shutdown now', 'del /s /q C:\\x', 'format c:']) {
        expect(isDangerousShellCommand(d), isTrue, reason: d);
      }
      for (final ok in ['ls -la', 'git status', 'git push origin main', 'flutter build apk', 'echo format', 'rm file.txt']) {
        expect(isDangerousShellCommand(ok), isFalse, reason: ok);
      }
    });
  });

  group('built-in terminal', () {
    late Directory ws;
    late Directory trash;
    late List<String> asked;
    var answer = true;

    TerminalSession session({ShellExecutor? shell, bool systemShell = false}) => TerminalSession(
          root: ws.path,
          hooks: TerminalHooks(
            confirm: (m) async {
              asked.add(m);
              return answer;
            },
            moveToTrash: (path) async {
              final dest = '${trash.path}/${path.split('/').last}';
              FileSystemEntity.isDirectorySync(path) ? Directory(path).renameSync(dest) : File(path).renameSync(dest);
            },
            shell: shell,
            systemShellEnabled: systemShell,
            platformInfo: 'test',
          ),
        );

    void put(String rel, String text) {
      final f = File('${ws.path}/$rel');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(text);
    }

    setUp(() {
      ws = Directory.systemTemp.createTempSync('fyleon_term_');
      trash = Directory.systemTemp.createTempSync('fyleon_trash_');
      asked = [];
      answer = true;
    });
    tearDown(() {
      ws.deleteSync(recursive: true);
      trash.deleteSync(recursive: true);
    });

    test('pwd, ls, cd stay inside the project', () async {
      put('src/a.txt', 'hello');
      put('.hidden', 'x');
      final s = session();
      expect((await s.run('pwd')).lines, ['/']);
      expect((await s.run('ls')).lines, ['src/']);
      expect((await s.run('ls -a')).lines, ['src/', '.hidden']);
      expect((await s.run('cd src')).code, 0);
      expect(s.prompt, '/src');
      expect((await s.run('ls')).lines, ['a.txt']);
      expect((await s.run('cd ..')).code, 0);
      final out = await s.run('cd ..');
      expect(out.code, 1);
      expect(out.lines.single, contains('outside the project'));
      expect(s.prompt, '/');
      expect((await s.run('cd ../../etc')).code, 1);
      expect((await s.run('cat /etc/passwd')).code, 1); // "/x" means project/x, never the real root
      expect((await s.run('ls /src')).lines, ['a.txt']);
    });

    test('cat, head, tail, wc, sha256sum', () async {
      put('n.txt', 'one\ntwo\nthree\nfour\n');
      put('h.txt', 'hello');
      final s = session();
      expect((await s.run('cat n.txt')).lines, ['one', 'two', 'three', 'four']);
      expect((await s.run('head -n 2 n.txt')).lines, ['one', 'two']);
      expect((await s.run('tail -n 2 n.txt')).lines, ['three', 'four']);
      expect((await s.run('tail -1 n.txt')).lines, ['four']);
      expect((await s.run('wc n.txt')).lines.single, startsWith('4 4 '));
      expect((await s.run('sha256sum h.txt')).lines.single, startsWith('2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824  h.txt'));
      expect((await s.run('cat nope.txt')).code, 1);
    });

    test('binary and big files are refused', () async {
      File('${ws.path}/b.bin').writeAsBytesSync([0, 1, 2, 3]);
      File('${ws.path}/big.txt').writeAsStringSync('x' * (1024 * 1024 + 5));
      final s = session();
      expect((await s.run('cat b.bin')).lines.single, contains('binary'));
      expect((await s.run('cat big.txt')).lines.single, contains('too big'));
    });

    test('mkdir, touch, echo', () async {
      final s = session();
      expect((await s.run('mkdir -p a/b/c')).code, 0);
      expect(Directory('${ws.path}/a/b/c').existsSync(), isTrue);
      expect((await s.run('mkdir a')).code, 1);
      expect((await s.run('touch a/new.txt')).code, 0);
      expect(File('${ws.path}/a/new.txt').existsSync(), isTrue);
      expect((await s.run('echo "hello   world"')).lines, ['hello   world']);
    });

    test('cp and mv ask before replacing', () async {
      put('a.txt', 'A');
      put('b.txt', 'B');
      final s = session();
      answer = false;
      expect((await s.run('cp a.txt b.txt')).lines, ['Cancelled.']);
      expect(File('${ws.path}/b.txt').readAsStringSync(), 'B');
      expect(asked.single, contains('b.txt already exists'));
      answer = true;
      expect((await s.run('cp a.txt b.txt')).code, 0);
      expect(File('${ws.path}/b.txt').readAsStringSync(), 'A');
      expect((await s.run('mv a.txt c.txt')).code, 0);
      expect(File('${ws.path}/a.txt').existsSync(), isFalse);
      expect(File('${ws.path}/c.txt').existsSync(), isTrue);
      put('d/x.txt', 'X');
      expect((await s.run('cp d e')).code, 1); // folder needs -r
      expect((await s.run('cp -r d e')).code, 0);
      expect(File('${ws.path}/e/x.txt').readAsStringSync(), 'X');
      expect((await s.run('cp -r d d/inner')).code, 1); // not into itself
    });

    test('rm moves to the Trash after a question, never deletes for good, never the project', () async {
      put('a.txt', 'A');
      put('dir/x.txt', 'X');
      final s = session();
      answer = false;
      expect((await s.run('rm a.txt')).lines, ['Cancelled.']);
      expect(File('${ws.path}/a.txt').existsSync(), isTrue);
      answer = true;
      expect((await s.run('rm a.txt')).code, 0);
      expect(File('${ws.path}/a.txt').existsSync(), isFalse);
      expect(File('${trash.path}/a.txt').existsSync(), isTrue);
      expect((await s.run('rm dir')).code, 1); // folder needs -r
      expect((await s.run('rm -r dir')).code, 0);
      expect(Directory('${ws.path}/dir').existsSync(), isFalse);
      expect((await s.run('rm -r .')).code, 1);
      expect((await s.run('rm -rf /')).code, 1);
      expect(Directory(ws.path).existsSync(), isTrue);
      expect((await s.run('rm ../x')).code, 1);
    });

    test('grep, find, tree', () async {
      put('a.dart', 'void main() {}\nprint("Hello");');
      put('sub/b.txt', 'hello there');
      put('node_modules/x.js', 'hello');
      final s = session();
      final g = await s.run('grep -rin hello');
      expect(g.lines, containsAll(['a.dart:2:print("Hello");', 'sub/b.txt:1:hello there']));
      expect(g.lines.any((l) => l.contains('node_modules')), isFalse);
      expect((await s.run('grep nothing-here a.dart')).code, 1);
      expect((await s.run('find -name *.dart')).lines, ['a.dart']);
      expect((await s.run('find sub')).lines, ['b.txt']);
      final t = (await s.run('tree -L 1')).lines;
      expect(t.first, endsWith('/'));
      expect(t.any((l) => l.contains('a.dart')), isTrue);
      expect(t.any((l) => l.contains('b.txt')), isFalse); // depth 1
      expect((await s.run('tree sub')).lines.any((l) => l.contains('b.txt')), isTrue);
    });

    test('unknown commands: honest message; no pretend', () async {
      final s = session();
      final r = await s.run('python3 script.py');
      expect(r.code, 127);
      expect(r.lines.join('\n'), contains('command not found'));
      expect(r.lines.join('\n'), contains('no system shell'));
      final withShell = await session(shell: FakeShell()).run('git status');
      expect(withShell.code, 127);
      expect(withShell.lines.join('\n'), contains('switched off'));
    });

    test('pipes and redirects are refused with a plain message', () async {
      put('a.txt', 'x');
      final r = await session().run('ls | wc');
      expect(r.code, 2);
      expect(r.lines.single, contains('does not understand pipes'));
      expect(File('${ws.path}/out.txt').existsSync(), isFalse);
    });

    test('system shell: only when switched on; dangerous commands need a yes', () async {
      final shell = FakeShell();
      final off = session(shell: shell);
      expect((await off.run('sys git --version')).code, 1);
      expect(shell.commands, isEmpty);

      final on = session(shell: shell, systemShell: true);
      expect((await on.run('git --version')).code, 0);
      expect(shell.commands, ['git --version']);
      answer = false;
      final d = await on.run('sys rm -rf build');
      expect(d.lines.single, contains('not run'));
      expect(shell.commands.length, 1);
      expect(asked.last, contains('DANGEROUS'));
      answer = true;
      expect((await on.run('sys rm -rf build')).code, 0);
      expect(shell.commands.last, 'rm -rf build');
    });

    test('system commands run in the current project folder, history and help work', () async {
      put('sub/a.txt', 'x');
      final s = session();
      await s.run('cd sub');
      expect((await s.run('history')).lines.first, '1  cd sub');
      expect((await s.run('help')).lines.first, contains('built-in commands'));
      expect((await s.run('help ls')).lines.single, startsWith('ls '));
      expect((await s.run('clear')).clear, isTrue);
      expect((await s.run('info')).lines.join(' '), contains('stays inside the project'));
    });
  });
}
