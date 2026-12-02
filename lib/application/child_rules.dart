/// Receive-side rules for `child` ops, and the Little One safety checks other
/// rules use (chat creation, status audience, a parent's birthday change).
///
/// What a profile may say is checked here (shape, roles). WHO may change an
/// existing profile is decided by the fold in child_profile_projector.dart,
/// the same on every device.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/role.dart';
import 'child_profile_service.dart';
import 'op_authorizer.dart';

final class ChildRules {
  const ChildRules();

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final child = family.memberById(op.entityId);
    if (child == null) {
      return const OpAuth.defer('member_unknown');
    }
    if (child.role != FamilyRole.littleOne) {
      return const OpAuth.deny('not_a_little_one');
    }
    if (!author.role.isAdult) {
      return const OpAuth.deny('adults_only');
    }
    final parents = op.payload['parents'];
    final allow = op.payload['allow'];
    final limit = op.payload['limit'];
    if (parents == null && allow == null && limit == null) {
      return const OpAuth.deny('bad_shape');
    }
    if (limit != null &&
        (limit is! int ||
            limit < 1 ||
            limit > ChildProfileService.maxDailyLimitMinutes)) {
      return const OpAuth.deny('bad_shape');
    }
    var waiting = false;
    if (parents != null) {
      if (parents is! List<Object?> ||
          parents.isEmpty ||
          parents.any((id) => id is! String)) {
        return const OpAuth.deny('bad_shape');
      }
      final ids = parents.cast<String>();
      if (!ids.contains(author.id)) {
        return const OpAuth.deny('author_not_parent');
      }
      for (final id in ids) {
        final member = family.memberById(id);
        if (member == null) {
          waiting = true;
        } else if (!member.role.isAdult) {
          return const OpAuth.deny('bad_parents');
        }
      }
    }
    if (allow != null) {
      if (allow is! List<Object?> || allow.any((id) => id is! String)) {
        return const OpAuth.deny('bad_shape');
      }
      for (final id in allow.cast<String>()) {
        if (id == child.id) {
          return const OpAuth.deny('bad_allow_list');
        }
        if (family.memberById(id) == null) {
          waiting = true;
        }
      }
    }
    return waiting ? const OpAuth.defer('member_unknown') : const OpAuth.allow();
  }
}
