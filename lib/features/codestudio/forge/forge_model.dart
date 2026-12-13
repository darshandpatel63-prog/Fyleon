/// Fyleon Forge: our own local workflow engine. Files live in `<project>/.fyleon/forge/workflows/*.forge.yml` (or .forge.yaml).
/// NOT GitHub Actions YAML and NOT compatible with it. GitHub workflows stay in `.github/workflows/` and run on GitHub.

const forgeSchemaId = 'fyleon.forge/v1';
const forgeWorkflowDir = '.fyleon/forge/workflows';
const forgeLogDir = '.fyleon/forge/logs';
const forgeArtifactDir = '.fyleon/forge/artifacts';

class ForgeInput {
  const ForgeInput({required this.name, this.type = 'string', this.defaultValue = '', this.description = '', this.required = false, this.options = const []});

  final String name;
  final String type; // string | boolean | choice | number
  final String defaultValue;
  final String description;
  final bool required;
  final List<String> options;
}

class ForgePermissions {
  const ForgePermissions({this.workspace = 'read', this.network = 'deny', this.github = 'none'});

  final String workspace; // none | read | read-write
  final String network; // deny | allow
  final String github; // none | read | write

  bool get canWrite => workspace == 'read-write';
}

class ForgeStep {
  const ForgeStep({this.id, required this.name, this.uses, this.run, this.withArgs = const {}, this.condition, this.continueOnError = false, this.timeoutMinutes});

  final String? id;
  final String name;
  final String? uses; // fyleon/<action>@v<N>
  final String? run; // shell command (desktop only)
  final Map<String, String> withArgs;
  final String? condition;
  final bool continueOnError;
  final int? timeoutMinutes;
}

class ForgeJob {
  const ForgeJob({required this.id, required this.name, this.needs = const [], this.condition, required this.steps});

  final String id;
  final String name;
  final List<String> needs;
  final String? condition;
  final List<ForgeStep> steps;
}

class ForgeWorkflow {
  const ForgeWorkflow({required this.name, this.description = '', this.inputs = const [], this.permissions = const ForgePermissions(), this.timeoutMinutes = 10, this.env = const {}, required this.jobs});

  final String name;
  final String description;
  final List<ForgeInput> inputs;
  final ForgePermissions permissions;
  final int timeoutMinutes;
  final Map<String, String> env;
  final Map<String, ForgeJob> jobs; // insertion order = file order

  ForgeWorkflow copyWith() => ForgeWorkflow(name: name, description: description, inputs: inputs, permissions: permissions, timeoutMinutes: timeoutMinutes, env: env, jobs: jobs);

  Iterable<ForgeStep> get allSteps => jobs.values.expand((j) => j.steps);
  bool get usesShell => allSteps.any((s) => s.run != null);
}

class ForgeIssue {
  const ForgeIssue(this.message, {this.error = true, this.where = '', this.line});

  final String message;
  final bool error;

  /// e.g. "jobs.build.steps[2]"
  final String where;
  final int? line;

  @override
  String toString() => '${error ? 'Error' : 'Warning'}${line == null ? '' : ' (line $line)'}${where.isEmpty ? '' : ' at $where'}: $message';
}

class ForgeParseResult {
  const ForgeParseResult(this.workflow, this.issues);

  final ForgeWorkflow? workflow;
  final List<ForgeIssue> issues;

  int get errors => issues.where((i) => i.error).length;
  int get warnings => issues.length - errors;
  bool get valid => workflow != null && errors == 0;
}
