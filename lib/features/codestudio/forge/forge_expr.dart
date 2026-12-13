/// The small expression language of Fyleon Forge: `${{ inputs.name }}`, `${{ env.NAME }}`, `${{ workspace }}`,
/// `${{ steps.id.outputs.key }}` and conditions such as `inputs.mode == 'full' && success()`. No code is executed.

class ForgeExprError implements Exception {
  const ForgeExprError(this.message);

  final String message;

  @override
  String toString() => message;
}

class ForgeContext {
  ForgeContext({this.inputs = const {}, this.env = const {}, this.workspace = ''});

  final Map<String, String> inputs;
  final Map<String, String> env;
  final String workspace;
  final Map<String, Map<String, String>> stepOutputs = {};

  /// Status used by success() / failure() / cancelled().
  bool failed = false;
  bool cancelled = false;

  String lookup(String ref) {
    final r = ref.trim();
    if (r == 'workspace') return workspace;
    final parts = r.split('.');
    if (parts.length == 2 && parts[0] == 'inputs') {
      final v = inputs[parts[1]];
      if (v == null) throw ForgeExprError('Unknown input "${parts[1]}".');
      return v;
    }
    if (parts.length == 2 && parts[0] == 'env') {
      final v = env[parts[1]];
      if (v == null) throw ForgeExprError('Unknown environment value "${parts[1]}".');
      return v;
    }
    if (parts.length == 4 && parts[0] == 'steps' && parts[2] == 'outputs') {
      final v = stepOutputs[parts[1]]?[parts[3]];
      if (v == null) throw ForgeExprError('Step "${parts[1]}" has no output "${parts[3]}" (yet).');
      return v;
    }
    if (parts.first == 'secrets') throw const ForgeExprError('Secrets are not supported in this version of Forge.');
    throw ForgeExprError('Unknown value "$r". Use inputs.x, env.X, steps.id.outputs.key or workspace.');
  }
}

final _interp = RegExp(r'\$\{\{\s*(.*?)\s*\}\}');

/// Replaces every `${{ ... }}` in [text].
String interpolate(String text, ForgeContext ctx) => text.replaceAllMapped(_interp, (m) => ctx.lookup(m.group(1)!));

/// Names referenced by `${{ inputs.x }}` and `${{ env.X }}` in [text] (for the validator).
List<String> referencedRefs(String text) => [for (final m in _interp.allMatches(text)) m.group(1)!.trim()];

bool _truthy(String v) => v.isNotEmpty && v != 'false' && v != '0';

String _operand(String raw, ForgeContext ctx) {
  final t = raw.trim();
  if (t.length >= 2 && ((t.startsWith("'") && t.endsWith("'")) || (t.startsWith('"') && t.endsWith('"')))) return t.substring(1, t.length - 1);
  if (t == 'true' || t == 'false') return t;
  if (RegExp(r'^-?\d+(\.\d+)?$').hasMatch(t)) return t;
  return ctx.lookup(t);
}

bool _atom(String raw, ForgeContext ctx) {
  var t = raw.trim();
  var negate = false;
  while (t.startsWith('!')) {
    negate = !negate;
    t = t.substring(1).trim();
  }
  bool v;
  switch (t) {
    case 'always()':
      v = true;
    case 'success()':
      v = !ctx.failed && !ctx.cancelled;
    case 'failure()':
      v = ctx.failed;
    case 'cancelled()':
      v = ctx.cancelled;
    default:
      final m = RegExp(r'^(.+?)\s*(==|!=)\s*(.+)$').firstMatch(t);
      if (m != null) {
        final eq = _operand(m.group(1)!, ctx) == _operand(m.group(3)!, ctx);
        v = m.group(2) == '==' ? eq : !eq;
      } else {
        v = _truthy(_operand(t, ctx));
      }
  }
  return negate ? !v : v;
}

/// Evaluates a condition. `||` is weaker than `&&`; no parentheses. Throws [ForgeExprError] for unknown names.
bool evalCondition(String expr, ForgeContext ctx) {
  var e = expr.trim();
  final wrapped = RegExp(r'^\$\{\{\s*(.*?)\s*\}\}$').firstMatch(e);
  if (wrapped != null) e = wrapped.group(1)!;
  if (e.isEmpty) return true;
  for (final orPart in e.split('||')) {
    if (orPart.split('&&').every((a) => _atom(a, ctx))) return true;
  }
  return false;
}
