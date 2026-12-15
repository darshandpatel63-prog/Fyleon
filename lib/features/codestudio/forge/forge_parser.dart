import 'package:yaml/yaml.dart';

import 'forge_expr.dart';
import 'forge_model.dart';

/// Reads and validates a `.forge.yml` file. Never executes anything. [knownActions] = ids like "fyleon/zip-create@v1".
ForgeParseResult parseForge(String text, {required Set<String> knownActions}) {
  final issues = <ForgeIssue>[];
  void err(String m, {String where = '', int? line}) => issues.add(ForgeIssue(m, where: where, line: line));
  void warn(String m, {String where = ''}) => issues.add(ForgeIssue(m, error: false, where: where));

  dynamic doc;
  try {
    doc = loadYaml(text);
  } on YamlException catch (e) {
    err('The file is not valid YAML: ${e.message}', line: e.span == null ? null : e.span!.start.line + 1);
    return ForgeParseResult(null, issues);
  }
  if (doc is! YamlMap) {
    err('The file must be a YAML mapping (name: value pairs).');
    return ForgeParseResult(null, issues);
  }

  Object? plain(Object? v) {
    if (v is YamlMap) return {for (final e in v.entries) '${e.key}': plain(e.value)};
    if (v is YamlList) return [for (final e in v) plain(e)];
    return v;
  }

  final root = plain(doc) as Map<String, Object?>;
  const topKeys = {'schema', 'name', 'description', 'on', 'inputs', 'permissions', 'resources', 'env', 'jobs'};
  for (final k in root.keys) {
    if (!topKeys.contains(k)) err('Unknown key "$k". Allowed: ${topKeys.join(', ')}.');
  }
  if (root['schema'] != forgeSchemaId) err('"schema" must be "$forgeSchemaId" (this file says "${root['schema'] ?? 'nothing'}").');
  final name = root['name'];
  if (name is! String || name.trim().isEmpty) err('"name" is required.');

  // on: only manual runs exist in this version
  final on = root['on'];
  if (on != null) {
    if (on is Map) {
      for (final k in on.keys) {
        if (k != 'manual') warn('Trigger "$k" is not supported yet. Only "manual" exists; it is ignored.', where: 'on');
      }
    } else {
      err('"on" must be a mapping such as { manual: true }.', where: 'on');
    }
  }

  // inputs
  final inputs = <ForgeInput>[];
  final rawInputs = root['inputs'];
  if (rawInputs != null) {
    if (rawInputs is! Map) {
      err('"inputs" must be a mapping.', where: 'inputs');
    } else {
      rawInputs.forEach((k, v) {
        final w = 'inputs.$k';
        if (v is! Map) {
          err('Input "$k" must be a mapping with type / default.', where: w);
          return;
        }
        for (final kk in v.keys) {
          if (!const {'type', 'default', 'description', 'required', 'options'}.contains(kk)) err('Unknown key "$kk".', where: w);
        }
        final type = '${v['type'] ?? 'string'}';
        if (!const {'string', 'boolean', 'choice', 'number'}.contains(type)) err('Input type must be string, boolean, choice or number.', where: w);
        final opts = v['options'] is List ? [for (final o in v['options'] as List) '$o'] : <String>[];
        if (type == 'choice' && opts.isEmpty) err('A choice input needs "options".', where: w);
        inputs.add(ForgeInput(name: k, type: type, defaultValue: '${v['default'] ?? ''}', description: '${v['description'] ?? ''}', required: v['required'] == true, options: opts));
      });
    }
  }

  // permissions
  var perms = const ForgePermissions();
  final rawPerms = root['permissions'];
  if (rawPerms != null) {
    if (rawPerms is! Map) {
      err('"permissions" must be a mapping.', where: 'permissions');
    } else {
      for (final k in rawPerms.keys) {
        if (!const {'workspace', 'network', 'github'}.contains(k)) err('Unknown permission "$k".', where: 'permissions');
      }
      final ws = '${rawPerms['workspace'] ?? 'read'}';
      final net = '${rawPerms['network'] ?? 'deny'}';
      final gh = '${rawPerms['github'] ?? 'none'}';
      if (!const {'none', 'read', 'read-write'}.contains(ws)) err('workspace must be none, read or read-write.', where: 'permissions');
      if (!const {'deny', 'allow'}.contains(net)) err('network must be deny or allow.', where: 'permissions');
      if (!const {'none', 'read', 'write'}.contains(gh)) err('github must be none, read or write.', where: 'permissions');
      perms = ForgePermissions(workspace: ws, network: net, github: gh);
      if (net == 'allow') warn('General network access is not available to Forge steps in this version (GitHub actions use the "github" permission).', where: 'permissions');
    }
  }

  // resources
  var timeout = 10;
  final res = root['resources'];
  if (res != null) {
    if (res is! Map) {
      err('"resources" must be a mapping.', where: 'resources');
    } else {
      final t = res['timeout_minutes'];
      if (t != null) {
        if (t is int && t >= 1 && t <= 120) {
          timeout = t;
        } else {
          err('timeout_minutes must be a whole number from 1 to 120.', where: 'resources');
        }
      }
    }
  }

  // env
  final env = <String, String>{};
  final rawEnv = root['env'];
  if (rawEnv != null) {
    if (rawEnv is! Map) {
      err('"env" must be a mapping.', where: 'env');
    } else {
      rawEnv.forEach((k, v) {
        if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(k)) err('"$k" is not a valid environment name.', where: 'env');
        env['$k'] = '$v';
      });
    }
  }

  // jobs
  final jobs = <String, ForgeJob>{};
  final rawJobs = root['jobs'];
  if (rawJobs is! Map || rawJobs.isEmpty) {
    err('"jobs" is required and needs at least one job.');
  } else {
    rawJobs.forEach((jid, jv) {
      final jw = 'jobs.$jid';
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_-]*$').hasMatch(jid)) err('"$jid" is not a valid job id.', where: jw);
      if (jv is! Map) {
        err('Job "$jid" must be a mapping.', where: jw);
        return;
      }
      for (final k in jv.keys) {
        if (!const {'name', 'needs', 'if', 'steps'}.contains(k)) err('Unknown key "$k".', where: jw);
      }
      final needsRaw = jv['needs'];
      final needs = needsRaw == null ? <String>[] : (needsRaw is List ? [for (final n in needsRaw) '$n'] : ['$needsRaw']);
      final rawSteps = jv['steps'];
      final steps = <ForgeStep>[];
      if (rawSteps is! List || rawSteps.isEmpty) {
        err('Job "$jid" needs at least one step.', where: jw);
      } else {
        final seenIds = <String>{};
        for (var i = 0; i < rawSteps.length; i++) {
          final sw = '$jw.steps[${i + 1}]';
          final sv = rawSteps[i];
          if (sv is! Map) {
            err('A step must be a mapping.', where: sw);
            continue;
          }
          for (final k in sv.keys) {
            if (!const {'id', 'name', 'uses', 'with', 'run', 'if', 'continue-on-error', 'timeout-minutes'}.contains(k)) err('Unknown key "$k".', where: sw);
          }
          final uses = sv['uses'] is String ? sv['uses'] as String : null;
          final run = sv['run'] is String ? sv['run'] as String : null;
          if ((uses == null) == (run == null)) err('A step needs exactly one of "uses" or "run".', where: sw);
          if (uses != null) {
            if (!RegExp(r'^fyleon/[a-z0-9-]+@v\d+$').hasMatch(uses)) {
              err('"$uses" is not a Fyleon action. Write it like fyleon/zip-create@v1.', where: sw);
            } else if (!knownActions.contains(uses)) {
              err('Unknown action "$uses". Known: ${(knownActions.toList()..sort()).join(', ')}.', where: sw);
            }
          }
          if (run != null) warn('"run" needs a shell. It works only on desktop; on Android this step fails with a clear message.', where: sw);
          final id = sv['id'] is String ? sv['id'] as String : null;
          if (id != null) {
            if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_-]*$').hasMatch(id)) err('"$id" is not a valid step id.', where: sw);
            if (!seenIds.add(id)) err('Step id "$id" is used twice in this job.', where: sw);
          }
          final w = <String, String>{};
          final wv = sv['with'];
          if (wv != null) {
            if (wv is! Map) {
              err('"with" must be a mapping.', where: sw);
            } else {
              wv.forEach((k, v) => w['$k'] = '$v');
            }
          }
          final t = sv['timeout-minutes'];
          if (t != null && !(t is int && t >= 1 && t <= 120)) err('timeout-minutes must be 1 to 120.', where: sw);
          for (final text in [...w.values, if (run != null) run, if (sv['if'] is String) sv['if'] as String]) {
            for (final ref in referencedRefs(text)) {
              final parts = ref.split('.');
              if (parts.first == 'inputs' && parts.length == 2 && !inputs.any((x) => x.name == parts[1])) err('Unknown input "${parts[1]}".', where: sw);
              if (parts.first == 'env' && parts.length == 2 && !env.containsKey(parts[1])) warn('Environment value "${parts[1]}" is not defined in "env".', where: sw);
              if (parts.first == 'secrets') err('Secrets are not supported in this version.', where: sw);
            }
          }
          steps.add(ForgeStep(
            id: id,
            name: '${sv['name'] ?? uses ?? run ?? 'step ${i + 1}'}',
            uses: uses,
            run: run,
            withArgs: w,
            condition: sv['if'] == null ? null : '${sv['if']}',
            continueOnError: sv['continue-on-error'] == true,
            timeoutMinutes: t is int ? t : null,
          ));
        }
      }
      jobs['$jid'] = ForgeJob(id: '$jid', name: '${jv['name'] ?? jid}', needs: needs, condition: jv['if'] == null ? null : '${jv['if']}', steps: steps);
    });

    // needs: must exist, no cycles
    for (final j in jobs.values) {
      for (final n in j.needs) {
        if (!jobs.containsKey(n)) err('Job "${j.id}" needs "$n", which does not exist.', where: 'jobs.${j.id}');
        if (n == j.id) err('Job "${j.id}" cannot need itself.', where: 'jobs.${j.id}');
      }
    }
    if (_hasCycle(jobs)) err('The jobs wait for each other in a circle (needs).');
  }

  // permission check: write actions need workspace: read-write
  for (final j in jobs.values) {
    for (var i = 0; i < j.steps.length; i++) {
      final s = j.steps[i];
      if (s.uses != null && knownActions.contains(s.uses) && _writeActions.contains(s.uses!.split('@').first) && !perms.canWrite) {
        err('"${s.uses}" writes files, so the workflow needs "permissions: { workspace: read-write }".', where: 'jobs.${j.id}.steps[${i + 1}]');
      }
      if (s.uses != null && knownActions.contains(s.uses)) {
        final base = s.uses!.split('@').first;
        final w = 'jobs.${j.id}.steps[${i + 1}]';
        if (_githubWriteActions.contains(base) && perms.github != 'write') err('"${s.uses}" changes something on GitHub, so the workflow needs "permissions: { github: write }".', where: w);
        if (_githubReadActions.contains(base) && perms.github == 'none') err('"${s.uses}" reads from GitHub, so the workflow needs "permissions: { github: read }" (or write).', where: w);
      }
      if (s.run != null && !perms.canWrite) warn('A shell command can change files; consider "workspace: read-write" if it needs to.', where: 'jobs.${j.id}.steps[${i + 1}]');
    }
  }

  final wf = (name is String && name.trim().isNotEmpty && jobs.isNotEmpty)
      ? ForgeWorkflow(name: name.trim(), description: '${root['description'] ?? ''}', inputs: inputs, permissions: perms, timeoutMinutes: timeout, env: env, jobs: jobs)
      : null;
  return ForgeParseResult(wf, issues);
}

/// Actions that write files (they need workspace: read-write). Kept here so the validator can check without running anything.
const _writeActions = {'fyleon/zip-create', 'fyleon/backup-local', 'fyleon/file-copy', 'fyleon/github-download-artifact'};

/// GitHub actions by the level they need ("github: write" also allows the read ones).
const _githubWriteActions = {'fyleon/github-backup', 'fyleon/github-trigger-workflow', 'fyleon/github-create-release', 'fyleon/github-create-issue'};
const _githubReadActions = {'fyleon/github-run-result', 'fyleon/github-download-artifact', 'fyleon/github-repo-status'};

bool _hasCycle(Map<String, ForgeJob> jobs) {
  final state = <String, int>{}; // 1 = visiting, 2 = done
  bool visit(String id) {
    if (state[id] == 2) return false;
    if (state[id] == 1) return true;
    state[id] = 1;
    for (final n in jobs[id]?.needs ?? const <String>[]) {
      if (jobs.containsKey(n) && visit(n)) return true;
    }
    state[id] = 2;
    return false;
  }

  return jobs.keys.any(visit);
}

/// Jobs in an order where every job comes after the jobs it needs (file order otherwise). Throws on a cycle.
List<ForgeJob> jobOrder(ForgeWorkflow wf) {
  final out = <ForgeJob>[];
  final done = <String>{};
  void add(ForgeJob j, Set<String> path) {
    if (done.contains(j.id)) return;
    if (!path.add(j.id)) throw const ForgeExprError('The jobs wait for each other in a circle.');
    for (final n in j.needs) {
      final dep = wf.jobs[n];
      if (dep != null) add(dep, path);
    }
    done.add(j.id);
    out.add(j);
  }

  for (final j in wf.jobs.values) {
    add(j, <String>{});
  }
  return out;
}
