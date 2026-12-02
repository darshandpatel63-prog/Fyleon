/// Receive-side rules for `bridgeApproval` ops between the devices of one
/// family (the same checks as BridgeService). Anything that is not one of the
/// four known shapes is refused.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';
import 'bridge_service.dart';
import 'op_authorizer.dart';

final class BridgeRules {
  const BridgeRules({required this.bridges, required this.children});

  final BridgeRepository bridges;
  final ChildProfileRepository children;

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
    final p = op.payload;
    if (p['label'] != null) {
      final label = p['label'];
      if (label is! String ||
          label.trim().isEmpty ||
          label.trim().length > BridgeService.maxLabelLength) {
        return const OpAuth.deny('bad_shape');
      }
      return author.role.canManageFamily
          ? const OpAuth.allow()
          : const OpAuth.deny('managers_only');
    }
    final isSide = p['side'] == 'local';
    final isLeave = p['left'] == true;
    final add = p['add'];
    if (!isSide && !isLeave && add is! String) {
      return const OpAuth.deny('bad_shape');
    }
    if (add is String) {
      return _add(op, family, author, add);
    }
    if (!author.role.canManageFamily) {
      return const OpAuth.deny('managers_only');
    }
    return await bridges.find(op.entityId) == null
        ? const OpAuth.defer('bridge_unknown')
        : const OpAuth.allow();
  }

  /// Adults are added by a manager (or add themselves); a minor needs a parent.
  Future<OpAuth> _add(Op op, Family family, Member author, String id) async {
    final member = family.memberById(id);
    if (member == null) {
      return const OpAuth.defer('member_unknown');
    }
    if (await bridges.find(op.entityId) == null) {
      return const OpAuth.defer('bridge_unknown');
    }
    if (!member.role.isMinor) {
      return author.role.canManageFamily || author.id == id
          ? const OpAuth.allow()
          : const OpAuth.deny('not_allowed');
    }
    if (member.role != FamilyRole.littleOne) {
      return const OpAuth.deny('parent_needed'); // no profile exists for a teen
    }
    final profile = await children.find(id);
    if (profile == null) {
      return const OpAuth.defer('child_profile_unknown');
    }
    return profile.parentIds.contains(author.id)
        ? const OpAuth.allow()
        : const OpAuth.deny('parent_needed');
  }
}
