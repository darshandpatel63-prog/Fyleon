import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/security/secret_store.dart';
import 'forge_actions.dart';
import 'forge_expr.dart';
import 'forge_model.dart';
import 'forge_parser.dart';

/// Runs shell steps. Only desktop platforms can; on Android / iOS a step with "run" fails with a plain message.
abstract class ShellExecutor {
  Future<int> run(String command, {required String workspace, required Duration timeout, required bool Function() cancelled, required void Function(String) onLine});
}

class UnsupportedShell implements ShellExecutor {
  const UnsupportedShell();

  @override
  Future<int> run(String command, {required String workspace, required Duration timeout, required bool Function() cancelled, required void Function(String) onLine}) =>
      throw const ForgeActionError('Shell commands ("run") are not available on this device. Use "uses: fyleon/..." steps, or run this workflow on a desktop computer.');
}

/// Windows, macOS and Linux. Not used on Android or iOS. The command runs in the project folder; its output is logged.
class PlatformShell implements ShellExecutor {
  const PlatformShell();

  @override
  Future<int> run(String command, {required String workspace, required Duration timeout, required bool Function() cancelled, required void Function(String) onLine}) async {
    final isWin = Platform.isWindows;
    final proc = await Process.start(isWin ? 'cmd' : 'sh', isWin ? ['/c', command] : ['-c', command], workingDirectory: workspace);
    void pipe(Stream<List<int>> s) => s.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
    pipe(proc.stdout);
    pipe(proc.stderr);
    final watchdog = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (cancelled()) proc.kill();
    });
    try {
      return await proc.exitCode.timeout(timeout, onTimeout: () {
        proc.kill();
        throw const ForgeActionError('The command took too long and was stopped.');
      });
    } finally {
      watchdog.cancel();
    }
  }
}

ShellExecutor platformShell() => (Platform.isAndroid || Platform.isIOS) ? const UnsupportedShell() : const PlatformShell();

enum StepStatus { success, failed, skipped, cancelled }

class StepReport {
  const StepReport(this.job, this.name, this.status, [this.message = '', this.remote = false]);

  /// true = this step talked to GitHub (shown as GITHUB); false = it ran on this device only.
  final bool remote;

  final String job;
  final String name;
  final StepStatus status;
  final String message;
}

class RunReport {
  RunReport(this.workflow, this.startedAt);

  final String workflow;
  final DateTime startedAt;
  DateTime? finishedAt;
  final List<StepReport> steps = [];
  final List<String> failedJobs = [];
  bool cancelled = false;
  String? error; // before any step (bad input, circular jobs ...)
  String? logPath;

  bool get success => error == null && !cancelled && failedJobs.isEmpty;
}

class ForgeRunner {
  ForgeRunner({ForgeRegistry? registry, ShellExecutor? shell, DateTime Function()? now}) : registry = registry ?? defaultForgeRegistry(), shell = shell ?? platformShell(), _now = now ?? DateTime.now;

  final ForgeRegistry registry;
  final ShellExecutor shell;
  final DateTime Function() _now;

  /// Values for the workflow inputs: given value or default; required / choice / boolean / number are checked. Throws [ForgeExprError].
  Map<String, String> resolveInputs(ForgeWorkflow wf, Map<String, String> given) {
    final out = <String, String>{};
    for (final i in wf.inputs) {
      var v = given[i.name] ?? i.defaultValue;
      if (i.type == 'boolean') v = (v == 'true') ? 'true' : 'false';
      if (i.required && v.trim().isEmpty) throw ForgeExprError('The input "${i.name}" is required.');
      if (i.type == 'choice' && v.isNotEmpty && !i.options.contains(v)) throw ForgeExprError('"$v" is not one of the choices for "${i.name}" (${i.options.join(', ')}).');
      if (i.type == 'number' && v.isNotEmpty && double.tryParse(v) == null) throw ForgeExprError('The input "${i.name}" must be a number.');
      out[i.name] = v;
    }
    return out;
  }

  Future<RunReport> run(
    ForgeWorkflow wf, {
    required String workspace,
    Map<String, String> inputs = const {},
    bool Function()? cancelled,
    void Function(String line)? onLine,
    bool persistLog = true,
    ForgeGitHub? github,
    bool githubWritesConfirmed = false,
    Future<void> Function(Duration)? sleep,
  }) async {
    final started = _now();
    final report = RunReport(wf.name, started);
    final lines = <String>[];
    IOSink? sink;

    String two(int v) => v.toString().padLeft(2, '0');
    void log(String m) {
      final t = _now();
      final line = redactSecrets('${two(t.hour)}:${two(t.minute)}:${two(t.second)} $m');
      lines.add(line);
      onLine?.call(line);
      sink?.writeln(line);
    }

    if (persistLog) {
      try {
        final dir = Directory(p.join(workspace, forgeLogDir));
        await dir.create(recursive: true);
        final safe = wf.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
        final f = File(p.join(dir.path, '$safe-${started.year}${two(started.month)}${two(started.day)}-${two(started.hour)}${two(started.minute)}${two(started.second)}.log'));
        sink = f.openWrite();
        report.logPath = f.path;
      } catch (_) {
        sink = null; // a log that cannot be written must not stop the workflow
      }
    }

    try {
      log('Workflow "${wf.name}" started. Permissions: workspace=${wf.permissions.workspace}, network=${wf.permissions.network}, github=${wf.permissions.github}');
      late final Map<String, String> resolved;
      late final List<ForgeJob> order;
      try {
        resolved = resolveInputs(wf, inputs);
        order = jobOrder(wf);
      } on ForgeExprError catch (e) {
        report.error = e.message;
        log('Cannot start: ${e.message}');
        return report;
      }
      final context = ForgeContext(inputs: resolved, env: {for (final e in wf.env.entries) e.key: _safeInterpolate(e.value, resolved, workspace)}, workspace: workspace);

      final deadline = started.add(Duration(minutes: wf.timeoutMinutes));
      final jobStatus = <String, bool>{}; // true = success
      bool stop() => (cancelled?.call() ?? false) || _now().isAfter(deadline);

      for (final job in order) {
        if (stop()) {
          report.cancelled = true;
          log(_now().isAfter(deadline) ? 'Stopped: the workflow time limit (${wf.timeoutMinutes} min) was reached.' : 'Cancelled.');
          break;
        }
        context
          ..failed = job.needs.any((n) => jobStatus[n] != true)
          ..cancelled = false;
        try {
          final run = job.condition == null ? !context.failed : evalCondition(job.condition!, context);
          if (!run) {
            log('[${job.id}] skipped');
            report.steps.add(StepReport(job.id, '(job)', StepStatus.skipped, 'condition or a needed job failed'));
            jobStatus[job.id] = false;
            continue;
          }
        } on ForgeExprError catch (e) {
          log('[${job.id}] condition error: ${e.message}');
          report.failedJobs.add(job.id);
          jobStatus[job.id] = false;
          continue;
        }
        log('[${job.id}] ${job.name}');
        context.failed = false; // steps decide from here
        var jobOk = true;
        for (final step in job.steps) {
          if (stop()) {
            report.cancelled = true;
            report.steps.add(StepReport(job.id, step.name, StepStatus.cancelled));
            log('[${job.id}] cancelled before "${step.name}"');
            jobOk = false;
            break;
          }
          try {
            final runIt = step.condition == null ? !context.failed : evalCondition(step.condition!, context);
            if (!runIt) {
              log('[${job.id}] - ${step.name}: skipped');
              report.steps.add(StepReport(job.id, step.name, StepStatus.skipped));
              continue;
            }
            log('[${job.id}] > ${step.name}');
            final timeout = Duration(minutes: step.timeoutMinutes ?? wf.timeoutMinutes);
            Map<String, String> outputs = const {};
            var remote = false;
            if (step.uses != null) {
              final action = registry.find(step.uses!);
              if (action == null) throw ForgeActionError('Unknown action "${step.uses}".');
              if (action.writes && !wf.permissions.canWrite) throw ForgeActionError('"${action.id}" writes files but the workflow has no "workspace: read-write".');
              final level = action.githubLevel;
              if (level != null) {
                remote = true;
                final have = wf.permissions.github;
                if (have == 'none' || (level == 'write' && have != 'write')) throw ForgeActionError('"${action.id}" needs "permissions: { github: $level }".');
                if (github == null || !github.connected) throw const ForgeActionError('GitHub is not connected. Open Code Studio > GitHub and connect, then run this again. Local steps do not need GitHub.');
                if (level == 'write' && !githubWritesConfirmed) throw const ForgeActionError('This step changes something on GitHub and needs your confirmation when you press Run.');
                log('    (this step runs on GITHUB)');
              }
              final args = {for (final e in step.withArgs.entries) e.key: interpolate(e.value, context)};
              outputs = await action.run(ForgeActionCall(args: args, workspace: workspace, permissions: wf.permissions, log: (m) => log('    $m'), now: _now, github: github, githubWritesConfirmed: githubWritesConfirmed, cancelled: stop, sleep: sleep ?? ((d) => Future<void>.delayed(d)))).timeout(timeout, onTimeout: () => throw const ForgeActionError('The step took too long and was stopped.'));
            } else {
              final cmd = interpolate(step.run!, context);
              final code = await shell.run(cmd, workspace: workspace, timeout: timeout, cancelled: stop, onLine: (l) => log('    $l'));
              if (code != 0) throw ForgeActionError('The command ended with code $code.');
            }
            if (step.id != null) context.stepOutputs[step.id!] = outputs;
            report.steps.add(StepReport(job.id, step.name, StepStatus.success, '', remote));
          } on ForgeActionError catch (e) {
            _fail(report, job, step, e.message, log, context, step.continueOnError, () => jobOk = false);
          } on ForgeExprError catch (e) {
            _fail(report, job, step, e.message, log, context, step.continueOnError, () => jobOk = false);
          } on FileSystemException catch (e) {
            _fail(report, job, step, 'File problem: ${e.message}', log, context, step.continueOnError, () => jobOk = false);
          } catch (_) {
            _fail(report, job, step, 'The step stopped unexpectedly.', log, context, step.continueOnError, () => jobOk = false);
          }
        }
        jobStatus[job.id] = jobOk;
        if (!jobOk && !report.cancelled) report.failedJobs.add(job.id);
        log('[${job.id}] ${jobOk ? 'done' : 'FAILED'}');
      }
      log(report.success ? 'Workflow finished: success.' : (report.cancelled ? 'Workflow stopped.' : 'Workflow finished: FAILED.'));
      return report;
    } finally {
      report.finishedAt = _now();
      await sink?.flush();
      await sink?.close();
      if (persistLog) await _pruneLogs(workspace);
    }
  }

  String _safeInterpolate(String v, Map<String, String> inputs, String workspace) {
    try {
      return interpolate(v, ForgeContext(inputs: inputs, workspace: workspace));
    } on ForgeExprError {
      return v;
    }
  }

  void _fail(RunReport r, ForgeJob job, ForgeStep step, String message, void Function(String) log, ForgeContext ctx, bool keepGoing, void Function() markJobFailed) {
    log('[${job.id}] x ${step.name}: $message');
    r.steps.add(StepReport(job.id, step.name, StepStatus.failed, message));
    if (!keepGoing) {
      ctx.failed = true;
      markJobFailed();
    }
  }

  /// Keeps the newest 20 run logs.
  Future<void> _pruneLogs(String workspace) async {
    try {
      final dir = Directory(p.join(workspace, forgeLogDir));
      if (!await dir.exists()) return;
      final files = (await dir.list().where((e) => e is File && e.path.endsWith('.log')).toList()).cast<File>();
      files.sort((a, b) => b.path.compareTo(a.path));
      for (final old in files.skip(20)) {
        await old.delete();
      }
    } catch (_) {}
  }
}
