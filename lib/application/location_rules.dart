/// Receive-side rules for `locationConsent` ops. Whose location it is decides
/// who may speak for it: the owner, or, for a Little One, a parent in the
/// child's profile (the same rule as LocationService). Nobody else can open
/// someone's location to a viewer.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/location/location_share.dart';
import '../domain/repositories.dart';
import 'op_authorizer.dart';

final class LocationRules {
  const LocationRules({required this.children});

  final ChildProfileRepository children;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    final parts = op.entityId.split('>');
    if (parts.length != 2 || parts[0] == parts[1]) {
      return const OpAuth.deny('bad_shape');
    }
    if (op.kind != OpKind.set && op.kind != OpKind.remove) {
      return const OpAuth.deny('kind_not_supported');
    }
    if (op.kind == OpKind.set && !_validGrant(op)) {
      return const OpAuth.deny('bad_shape');
    }
    final owner = family.memberById(parts[0]);
    final viewer = family.memberById(parts[1]);
    if (owner == null || viewer == null) {
      return const OpAuth.defer('member_unknown');
    }
    if (author.id == owner.id) {
      return const OpAuth.allow();
    }
    if (!owner.role.isMinor) {
      return const OpAuth.deny('not_the_owner');
    }
    final profile = await children.find(owner.id);
    if (profile == null) {
      return const OpAuth.defer('child_profile_unknown');
    }
    return profile.parentIds.contains(author.id)
        ? const OpAuth.allow()
        : const OpAuth.deny('not_the_owner');
  }

  bool _validGrant(Op op) {
    final mode = op.payload['mode'];
    final expires = op.payload['expiresAt'];
    if (mode is! String || !ShareMode.values.any((m) => m.name == mode)) {
      return false;
    }
    if (expires != null && (expires is! int || expires <= op.stamp.wallMs)) {
      return false;
    }
    // A temporary share always ends.
    return mode != ShareMode.temporary.name || expires != null;
  }
}
