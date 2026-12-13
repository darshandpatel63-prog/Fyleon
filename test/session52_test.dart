import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/codestudio/forge/forge_actions.dart';
import 'package:fyleon/features/codestudio/forge/forge_expr.dart';
import 'package:fyleon/features/codestudio/forge/forge_model.dart';
import 'package:fyleon/features/codestudio/forge/forge_parser.dart';
import 'package:fyleon/features/codestudio/forge/forge_runner.dart';
import 'package:fyleon/features/codestudio/forge/forge_templates.dart';

final known = defaultForgeRegistry().ids;

ForgeParseResult parse(String t) => parseForge(t, knownActions: known);

const header = 'schema: fyleon.forge/v1\nname: T\n';

class FakeShell implements ShellExecutor {
  FakeShell(this.code);

  final int code;
  final List<String> commands = [];

  @override
  Future<int> run(String command, {required String workspace, required Duration timeout, required bool Function() cancelled, required void Function(String) onLine}) async {
    commands.add(command);
    onLine('output of $command');
    return code;
  }
}

class LogsTokenAction extends ForgeAction {
  @override
  String get id => 'fyleon/leak@v1';
  @override
  String get summary => 'test';
  @override
  List<String> get inputsHelp => const [];
  @override
  bool get writes => false;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    c.log('token is ghp_${'a' * 36} ok');
    return {};
  }
}

void main() {
  late Directory ws;
  setUp(() => ws = Directory.systemTemp.createTempSync('fyleon_forge_'));
  tearDown(() => ws.deleteSync(recursive: true));

  File put(String rel, String text) {
    final f = File('${ws.path}/$rel');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
    return f;
  }

  ForgeActionCall call(Map<String, String> args, {String writeMode = 'read-write', DateTime? now}) =>
      ForgeActionCall(args: args, workspace: ws.path, permissions: ForgePermissions(workspace: writeMode), log: (_) {}, now: () => now ?? DateTime(2026, 12, 10, 9, 5, 7));

  group('workflow file (parser + validator)', () {
    test('a valid workflow', () {
      final r = parse('$header''on: { manual: true }\npermissions: { workspace: read-write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n');
      expect(r.valid, isTrue, reason: r.issues.join('\n'));
      expect(r.workflow!.jobs.keys, ['a']);
      expect(r.workflow!.name, 'T');
      expect(r.workflow!.permissions.canWrite, isTrue);
    });

    test('YAML mistakes give a line number', () {
      final r = parse('schema: fyleon.forge/v1\nname: [unclosed\n');
      expect(r.valid, isFalse);
      expect(r.issues.first.message, contains('not valid YAML'));
      expect(r.issues.first.line, isNotNull);
    });

    test('schema, name and jobs are required; unknown keys are errors', () {
      expect(parse('name: T\njobs:\n  a:\n    steps:\n      - run: echo\n').issues.map((i) => i.message), contains(predicate<String>((m) => m.contains('"schema"'))));
      expect(parse('schema: fyleon.forge/v1\njobs: {}\n').valid, isFalse);
      expect(parse('${header}foo: 1\njobs:\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n').valid, isFalse);
    });

    test('unknown or badly written action', () {
      expect(parse('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/nothing@v1\n').valid, isFalse);
      expect(parse('${header}jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n').valid, isFalse);
    });

    test('a step needs exactly one of uses / run', () {
      expect(parse('${header}jobs:\n  a:\n    steps:\n      - name: nothing\n').valid, isFalse);
      expect(parse('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n        run: echo\n').valid, isFalse);
    });

    test('actions that write need workspace: read-write', () {
      final r = parse('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/zip-create@v1\n        with: { output: a.zip }\n');
      expect(r.valid, isFalse);
      expect(r.issues.map((i) => i.message).join(), contains('read-write'));
    });

    test('inputs: unknown reference is an error, declared one is fine, secrets are refused', () {
      const body = 'jobs:\n  a:\n    steps:\n      - uses: fyleon/zip-validate@v1\n        with: { path: "\${{ inputs.zip }}" }\n';
      expect(parse('$header$body').valid, isFalse);
      expect(parse('${header}inputs:\n  zip: { type: string }\n$body').valid, isTrue);
      expect(parse('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/zip-validate@v1\n        with: { path: "\${{ secrets.X }}" }\n').valid, isFalse);
    });

    test('job dependencies: missing job, self, circle', () {
      String wf(String needsA, String needsB) => '${header}jobs:\n  a:\n    needs: $needsA\n    steps:\n      - uses: fyleon/validate-json@v1\n  b:\n    needs: $needsB\n    steps:\n      - uses: fyleon/validate-json@v1\n';
      expect(parse(wf('[]', '[a]')).valid, isTrue);
      expect(parse(wf('[zzz]', '[]')).valid, isFalse);
      expect(parse(wf('[a]', '[]')).valid, isFalse);
      expect(parse(wf('[b]', '[a]')).valid, isFalse);
    });

    test('warnings: shell step, unsupported trigger', () {
      final r = parse('${header}on: { schedule: daily }\njobs:\n  a:\n    steps:\n      - run: echo hi\n');
      expect(r.valid, isTrue);
      expect(r.warnings, greaterThanOrEqualTo(2));
    });

    test('job order follows needs', () {
      final r = parse('${header}jobs:\n  b:\n    needs: [a]\n    steps:\n      - uses: fyleon/validate-json@v1\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n');
      expect(jobOrder(r.workflow!).map((j) => j.id), ['a', 'b']);
    });

    test('every template is valid; the Android one only warns about the shell', () {
      for (final t in forgeTemplates) {
        final r = parse(t.text);
        expect(r.valid, isTrue, reason: '${t.fileName}: ${r.issues.join('; ')}');
      }
      expect(parse(forgeTemplates.last.text).warnings, greaterThan(0));
    });
  });

  group('expressions', () {
    test('interpolation', () {
      final c = ForgeContext(inputs: {'v': '1.2'}, env: {'MODE': 'x'}, workspace: '/w')..stepOutputs['zip'] = {'path': 'a.zip'};
      expect(interpolate('app-\${{ inputs.v }}-\${{ env.MODE }}-\${{ steps.zip.outputs.path }}-\${{workspace}}', c), 'app-1.2-x-a.zip-/w');
      expect(() => interpolate('\${{ inputs.nope }}', c), throwsA(isA<ForgeExprError>()));
      expect(() => interpolate('\${{ secrets.A }}', c), throwsA(isA<ForgeExprError>()));
      expect(() => interpolate('\${{ steps.zip.outputs.missing }}', c), throwsA(isA<ForgeExprError>()));
    });

    test('conditions', () {
      final c = ForgeContext(inputs: {'mode': 'full', 'flag': 'true', 'off': 'false', 'empty': ''});
      expect(evalCondition("inputs.mode == 'full' && success()", c), isTrue);
      expect(evalCondition("inputs.mode != 'full'", c), isFalse);
      expect(evalCondition('inputs.flag', c), isTrue);
      expect(evalCondition('inputs.off', c), isFalse);
      expect(evalCondition('inputs.empty', c), isFalse);
      expect(evalCondition('!inputs.off', c), isTrue);
      expect(evalCondition("\${{ inputs.mode == 'x' || inputs.flag }}", c), isTrue);
      c.failed = true;
      expect(evalCondition('success()', c), isFalse);
      expect(evalCondition('failure()', c), isTrue);
      expect(evalCondition('always()', c), isTrue);
    });
  });

  group('actions stay inside the project and skip secrets', () {
    test('resolveInside', () {
      expect(resolveInside(ws.path, 'a/b.txt'), '${ws.path}/a/b.txt');
      for (final bad in ['../x', '/etc/passwd', 'C:\\x', 'a/../../x']) {
        expect(() => resolveInside(ws.path, bad), throwsA(isA<ForgeActionError>()), reason: bad);
      }
    });

    test('checksum: known hash, secrets skipped, output only with write permission', () async {
      put('a.txt', 'hello');
      put('sub/b.txt', 'x');
      put('.env', 'SECRET=1');
      final r = await ChecksumAction().run(call({'output': 'sums.txt'}));
      expect(r['count'], '2');
      final text = File('${ws.path}/sums.txt').readAsStringSync();
      expect(text, contains('2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824  a.txt'));
      expect(text.contains('.env'), isFalse);
      await expectLater(ChecksumAction().run(call({'output': 'o2.txt'}, writeMode: 'read')), throwsA(isA<ForgeActionError>()));
      expect((await ChecksumAction().run(call({}, writeMode: 'read')))['count'], '3'); // sums.txt now exists too
    });

    test('zip-create: packs, skips secrets and generated folders, refuses to overwrite', () async {
      put('index.html', '<h1>hi</h1>');
      put('src/app.js', '1');
      put('.env', 'SECRET=1');
      put('node_modules/x/index.js', 'x');
      put('.fyleon/forge/artifacts/old.zip', 'old');
      final r = await ZipCreateAction().run(call({'output': 'build/app.zip'}));
      expect(r['files'], '2');
      expect(File('${ws.path}/build/app.zip').existsSync(), isTrue);
      expect(File('${ws.path}/build/app.zip.fyleon-tmp').existsSync(), isFalse);
      await expectLater(ZipCreateAction().run(call({'output': 'build/app.zip'})), throwsA(isA<ForgeActionError>()));
      final again = await ZipCreateAction().run(call({'output': 'build/app.zip', 'overwrite': 'true'}));
      expect(again['files'], '2'); // the old ZIP is not packed into the new one
      await expectLater(ZipCreateAction().run(call({'output': 'build/app.txt'})), throwsA(isA<ForgeActionError>()));
    });

    test('zip-validate: good and broken files', () async {
      put('a.txt', 'a');
      await ZipCreateAction().run(call({'output': 'a.zip'}));
      expect((await ZipValidateAction().run(call({'path': 'a.zip'})))['files'], '1');
      put('broken.zip', 'this is not a zip');
      await expectLater(ZipValidateAction().run(call({'path': 'broken.zip'})), throwsA(isA<ForgeActionError>()));
      await expectLater(ZipValidateAction().run(call({'path': 'missing.zip'})), throwsA(isA<ForgeActionError>()));
    });

    test('backup-local: dated file in the default folder and the next backup does not contain the first', () async {
      put('a.txt', 'a');
      final r1 = await BackupLocalAction().run(call({'name': 'my backup'}));
      expect(r1['path'], '.fyleon/forge/artifacts/backups/my-backup-20261210-090507.zip');
      final r2 = await BackupLocalAction().run(call({'name': 'my backup'}, now: DateTime(2026, 12, 10, 9, 6, 0)));
      expect(r2['files'], '1');
    });

    test('validate-json', () async {
      put('ok.json', '{"a":1}');
      expect((await ValidateJsonAction().run(call({})))['checked'], '1');
      put('sub/bad.json', '{"a":}');
      await expectLater(ValidateJsonAction().run(call({})), throwsA(predicate((e) => e is ForgeActionError && e.message.contains('sub/bad.json'))));
    });

    test('file-copy: inside the project only, no secrets, no silent overwrite', () async {
      put('a.txt', 'A');
      put('.env', 'S=1');
      await FileCopyAction().run(call({'from': 'a.txt', 'to': 'copy/a.txt'}));
      expect(File('${ws.path}/copy/a.txt').readAsStringSync(), 'A');
      await expectLater(FileCopyAction().run(call({'from': 'a.txt', 'to': 'copy/a.txt'})), throwsA(isA<ForgeActionError>()));
      await FileCopyAction().run(call({'from': 'a.txt', 'to': 'copy/a.txt', 'overwrite': 'true'}));
      await expectLater(FileCopyAction().run(call({'from': '.env', 'to': 'e.txt'})), throwsA(isA<ForgeActionError>()));
      await expectLater(FileCopyAction().run(call({'from': 'a.txt', 'to': '../out.txt'})), throwsA(isA<ForgeActionError>()));
      await expectLater(FileCopyAction().run(call({'from': '../a.txt', 'to': 'x.txt'})), throwsA(isA<ForgeActionError>()));
    });
  });

  group('running workflows', () {
    ForgeWorkflow wf(String yaml) {
      final r = parse(yaml);
      expect(r.valid, isTrue, reason: r.issues.join('\n'));
      return r.workflow!;
    }

    test('the backup template runs end to end, outputs flow between steps, log is written', () async {
      put('a.txt', 'a');
      final t = forgeTemplates.firstWhere((x) => x.fileName == 'project-backup.forge.yml');
      final lines = <String>[];
      final rep = await ForgeRunner().run(wf(t.text), workspace: ws.path, onLine: lines.add);
      expect(rep.success, isTrue, reason: lines.join('\n'));
      expect(rep.steps.map((s) => s.status), [StepStatus.success, StepStatus.success]);
      expect(Directory('${ws.path}/.fyleon/forge/artifacts/backups').listSync().length, 1);
      expect(File(rep.logPath!).readAsStringSync(), contains('Workflow finished: success.'));
    });

    test('a failing step fails the job, skips the rest, skips jobs that need it; always() still runs', () async {
      put('bad.json', '{"a":}');
      final w = wf('${header}permissions: { workspace: read-write }\njobs:\n  check:\n    steps:\n      - uses: fyleon/validate-json@v1\n      - name: not reached\n        uses: fyleon/checksum@v1\n      - name: cleanup note\n        if: always()\n        uses: fyleon/checksum@v1\n  after:\n    needs: [check]\n    steps:\n      - uses: fyleon/checksum@v1\n');
      final rep = await ForgeRunner().run(w, workspace: ws.path, persistLog: false);
      expect(rep.success, isFalse);
      expect(rep.failedJobs, ['check']);
      final by = {for (final s in rep.steps) '${s.job}/${s.name}': s.status};
      expect(by['check/fyleon/validate-json@v1'], StepStatus.failed);
      expect(by['check/not reached'], StepStatus.skipped);
      expect(by['check/cleanup note'], StepStatus.success);
      expect(rep.steps.last.job, 'after');
      expect(rep.steps.last.status, StepStatus.skipped);
    });

    test('continue-on-error keeps the job going and the job counts as ok', () async {
      put('bad.json', '{"a":}');
      final w = wf('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n        continue-on-error: true\n      - uses: fyleon/checksum@v1\n');
      final rep = await ForgeRunner().run(w, workspace: ws.path, persistLog: false);
      expect(rep.success, isTrue);
      expect(rep.steps.map((s) => s.status), [StepStatus.failed, StepStatus.success]);
    });

    test('inputs: required, choice, boolean', () async {
      final w = wf('${header}inputs:\n  zip: { type: string, required: true }\n  mode: { type: choice, options: [a, b], default: a }\n  flag: { type: boolean }\njobs:\n  x:\n    steps:\n      - uses: fyleon/checksum@v1\n');
      final runner = ForgeRunner();
      expect((await runner.run(w, workspace: ws.path, persistLog: false)).error, contains('"zip" is required'));
      expect((await runner.run(w, workspace: ws.path, inputs: {'zip': 'a.zip', 'mode': 'zzz'}, persistLog: false)).error, contains('choices'));
      expect((await runner.run(w, workspace: ws.path, inputs: {'zip': 'a.zip'}, persistLog: false)).success, isTrue);
      expect(runner.resolveInputs(w.copyWith(), {'zip': 'a', 'flag': 'yes'})['flag'], 'false');
    });

    test('cancel stops before the next step', () async {
      final w = wf('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/checksum@v1\n      - uses: fyleon/checksum@v1\n');
      var asked = 0;
      final rep = await ForgeRunner().run(w, workspace: ws.path, persistLog: false, cancelled: () => ++asked > 2);
      expect(rep.cancelled, isTrue);
      expect(rep.success, isFalse);
      expect(rep.steps.any((s) => s.status == StepStatus.cancelled), isTrue);
    });

    test('shell steps: refused on devices without a shell, run through the executor otherwise', () async {
      final w = wf('${header}jobs:\n  a:\n    steps:\n      - run: echo hello\n');
      final no = await ForgeRunner(shell: const UnsupportedShell()).run(w, workspace: ws.path, persistLog: false);
      expect(no.success, isFalse);
      expect(no.steps.single.message, contains('not available on this device'));
      final shell = FakeShell(0);
      final yes = await ForgeRunner(shell: shell).run(w, workspace: ws.path, persistLog: false);
      expect(yes.success, isTrue);
      expect(shell.commands, ['echo hello']);
      final bad = await ForgeRunner(shell: FakeShell(2)).run(w, workspace: ws.path, persistLog: false);
      expect(bad.steps.single.message, contains('code 2'));
    });

    test('tokens never appear in the log', () async {
      // the default validator does not know the test action, so parse with a registry that does
      final r = parseForge('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/leak@v1\n', knownActions: {'fyleon/leak@v1'});
      expect(r.valid, isTrue, reason: r.issues.join('\n'));
      final lines = <String>[];
      await ForgeRunner(registry: ForgeRegistry([LogsTokenAction()])).run(r.workflow!, workspace: ws.path, persistLog: false, onLine: lines.add);
      expect(lines.join('\n').contains('ghp_'), isFalse);
      expect(lines.join('\n'), contains('***'));
    });

    test('only the newest 20 logs are kept', () async {
      final w = wf('${header}jobs:\n  a:\n    steps:\n      - uses: fyleon/checksum@v1\n');
      var t = DateTime(2026, 12, 10, 8);
      final runner = ForgeRunner(now: () => t = t.add(const Duration(seconds: 1)));
      for (var i = 0; i < 23; i++) {
        await runner.run(w, workspace: ws.path);
      }
      expect(Directory('${ws.path}/.fyleon/forge/logs').listSync().length, 20);
    });

    test('templates are saved without overwriting and the folder is created only then', () async {
      expect(Directory('${ws.path}/.fyleon').existsSync(), isFalse);
      expect(listForgeWorkflows(ws.path), isEmpty);
      final p1 = await saveForgeTemplate(ws.path, forgeTemplates.first);
      final p2 = await saveForgeTemplate(ws.path, forgeTemplates.first);
      expect(p1.endsWith('project-checks.forge.yml'), isTrue);
      expect(p2.endsWith('project-checks-2.forge.yml'), isTrue);
      expect(listForgeWorkflows(ws.path).length, 2);
    });
  });
}
