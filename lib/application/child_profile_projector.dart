/// Applies replicated child-profile ops (`child`): the parents, the contact
/// allow-list and the daily limit of a Little One.
///
/// Like the family, the profile is rebuilt from the ops seen for that child,
/// in HLC order, so any arrival order gives the same profile. THE FOLD decides
/// who may change it (the receive rules only check shape and roles, because a
/// decision that depended on arrival order could differ between devices):
///  - the first setup creates the profile;
///  - after that only a current parent changes it (a later setup, allow-list
///    or limit from anybody else is ignored by every device alike).
///
/// Known limit: whoever sets a child up first becomes the parent (as in the
/// service), and no manager override exists yet.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/kids/child_profile.dart';
import '../domain/repositories.dart';

Set<String> _ids(Object? value) => <String>{
      for (final id in value! as List<Object?>) id! as String,
    };

/// Null when no valid setup exists yet.
ChildProfile? reduceChildProfile(String childId, List<Op> ops) {
  final ordered = List<Op>.of(ops)
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
  ChildProfile? profile;
  for (final op in ordered) {
    if (op.kind != OpKind.set) {
      continue;
    }
    try {
      final p = op.payload;
      if (p['parents'] != null) {
        if (profile == null || profile.parentIds.contains(op.authorMemberId)) {
          profile = ChildProfile(
            memberId: childId,
            parentIds: _ids(p['parents']),
            contactAllowList: _ids(p['allow'] ?? const <String>[]),
            dailyLimitMinutes: (p['limit'] as int?) ?? 60,
          );
        }
      } else if (profile != null &&
          profile.parentIds.contains(op.authorMemberId)) {
        profile = profile.copyWith(
          contactAllowList: p['allow'] == null ? null : _ids(p['allow']),
          dailyLimitMinutes: p['limit'] as int?,
        );
      }
    } on Object {
      continue;
    }
  }
  return profile;
}

final class ChildProfileProjector implements OpProjector {
  ChildProfileProjector({required this.children});

  final ChildProfileRepository children;

  final Map<String, List<Op>> _logs = <String, List<Op>>{};
  final Set<String> _seen = <String>{};

  @override
  Future<void> apply(Op op) async {
    if (op.entity != 'child' || !_seen.add(op.id)) {
      return;
    }
    final log = _logs.putIfAbsent(op.entityId, () => <Op>[])..add(op);
    await _publish(op.entityId, log);
  }

  /// Loads many ops (for example at startup), then rebuilds each child once.
  Future<void> restore(Iterable<Op> ops) async {
    for (final op in ops) {
      if (op.entity == 'child' && _seen.add(op.id)) {
        _logs.putIfAbsent(op.entityId, () => <Op>[]).add(op);
      }
    }
    for (final entry in _logs.entries) {
      await _publish(entry.key, entry.value);
    }
  }

  Future<void> _publish(String childId, List<Op> log) async {
    final profile = reduceChildProfile(childId, log);
    if (profile != null) {
      await children.save(profile);
    }
  }
}
