import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';

/// T-30 completeness guard, the other direction of
/// projector_entities_have_rules_test.dart:
///  1. every entity a service WRITES as an op has a receive rule (otherwise
///     other devices would silently deny it, or worse, a later projector
///     would apply it without rules);
///  2. every entity that has a receive rule is APPLIED by some projector
///     (a rule without a projector is dead code and a sign something is
///     missing).
void main() {
  final emitRe = RegExp(r"entity:\s*'(\w+)'");
  final logRe = RegExp(r"_log\(\s*'(\w+)'");
  final caseRe = RegExp(r"case '(\w+)'");
  final guardRe = RegExp(r"op\.entity\s*(?:!=|==)\s*'(\w+)'");

  Iterable<File> sources(bool Function(String path) keep) => <Directory>[
        Directory('lib/application'),
        Directory('lib/app'),
      ].expand((d) => d.listSync(recursive: true)).whereType<File>().where(
            (f) => f.path.endsWith('.dart') && keep(f.path),
          );

  test('every entity a service writes has receive rules', () {
    final written = <String>{};
    for (final file in sources((p) => !p.endsWith('projector.dart'))) {
      final text = file.readAsStringSync();
      written.addAll(emitRe.allMatches(text).map((m) => m.group(1)!));
      written.addAll(logRe.allMatches(text).map((m) => m.group(1)!));
    }
    expect(written, isNotEmpty, reason: 'scan found no emitted entities');
    expect(written.difference(FamilyOpAuthorizer.knownEntities), isEmpty,
        reason: 'ops written without receive rules');
  });

  test('every entity with receive rules is applied by a projector', () {
    final applied = <String>{};
    for (final file in sources(
      (p) => p.endsWith('projector.dart') && !p.endsWith('authorizing_projector.dart'),
    )) {
      final text = file.readAsStringSync();
      applied.addAll(caseRe.allMatches(text).map((m) => m.group(1)!));
      applied.addAll(guardRe.allMatches(text).map((m) => m.group(1)!));
    }
    expect(applied, isNotEmpty);
    expect(FamilyOpAuthorizer.knownEntities.difference(applied), isEmpty,
        reason: 'rules without a projector');
  });
}
