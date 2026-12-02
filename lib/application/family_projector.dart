/// Applies replicated family ops (`family`, `member`, `join`) on this device.
///
/// Unlike chat or suvichar, a [Family] has no per-field version stamps, so
/// this projector KEEPS the family ops it has seen and rebuilds the family
/// from them in HLC order every time. That makes it:
///  - idempotent (the same op twice changes nothing),
///  - order independent (any arrival order gives the same family),
///  - deterministic (every device ends with the same members and roles).
///
/// Rules of the fold:
///  - the first `family` op (by HLC) fixes the family id; the name is
///    last-write-wins;
///  - a removed member stays removed (a late or replayed add never brings the
///    person back);
///  - a role `set` for a member that has not arrived yet waits: the next
///    rebuild applies it as soon as the member is there;
///  - a join request is decided once; the first decision wins.
///
/// Only ops that passed authorization (remote) or were written by this device
/// (through `OpEmitter.localProjector`) may reach here. After a restart the
/// bootstrap must replay stored ops through the guarded projector first
/// (the op-log also holds ops that were denied).
library;

import 'dart:convert';

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/family/family.dart';
import '../domain/family/join_request.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';

final class FamilyProjector implements OpProjector {
  FamilyProjector({required this.families, required this.joinRequests});

  final FamilyRepository families;
  final JoinRequestRepository joinRequests;

  final List<Op> _log = <Op>[];
  final Set<String> _seen = <String>{};

  /// Ops the last rebuild skipped because their payload was malformed.
  int ignoredInLastFold = 0;

  /// Rebuilds that did not give a valid family (for example no head), so
  /// nothing was saved.
  int invalidFolds = 0;

  @override
  Future<void> apply(Op op) async {
    if (op.entity != 'family' && op.entity != 'member' && op.entity != 'join') {
      return;
    }
    if (!_seen.add(op.id)) {
      return;
    }
    _log.add(op);
    _log.sort((a, b) => a.stamp.compareTo(b.stamp));
    await _publish();
  }

  /// Loads many ops at once (for example at startup), then rebuilds once.
  Future<void> restore(Iterable<Op> ops) async {
    for (final op in ops) {
      if ((op.entity == 'family' ||
              op.entity == 'member' ||
              op.entity == 'join') &&
          _seen.add(op.id)) {
        _log.add(op);
      }
    }
    _log.sort((a, b) => a.stamp.compareTo(b.stamp));
    await _publish();
  }

  Future<void> _publish() async {
    final state = _fold();
    ignoredInLastFold = state.ignored;
    final family = state.build();
    if (family != null) {
      if (family.validate().isEmpty) {
        final current = await families.current();
        if (current == null ||
            jsonEncode(current.toJson()) != jsonEncode(family.toJson())) {
          await families.save(family);
        }
      } else {
        invalidFolds++;
      }
    }
    for (final request in state.joins.values) {
      final stored = await joinRequests.find(request.id);
      if (stored == null ||
          jsonEncode(stored.toJson()) != jsonEncode(request.toJson())) {
        await joinRequests.save(request);
      }
    }
  }

  _FoldState _fold() {
    final state = _FoldState();
    for (final op in _log) {
      try {
        switch (op.entity) {
          case 'family':
            state.familyOp(op);
          case 'member':
            state.memberOp(op);
          case 'join':
            state.joinOp(op);
        }
      } on Object {
        // Malformed payload from a peer: skip this op, keep the rest.
        state.ignored++;
      }
    }
    return state;
  }
}

final class _FoldState {
  String? familyId;
  String? name;
  int? createdAt;
  final Map<String, Member> members = <String, Member>{};
  final Set<String> removed = <String>{};
  final Map<String, JoinRequest> joins = <String, JoinRequest>{};
  int ignored = 0;

  Family? build() {
    final id = familyId;
    final familyName = name;
    if (id == null || familyName == null || members.isEmpty) {
      return null;
    }
    return Family(
      id: id,
      name: familyName,
      createdAtMs: createdAt ?? 0,
      members: members.values.toList(),
    );
  }

  void familyOp(Op op) {
    if (op.kind != OpKind.set) {
      ignored++;
      return;
    }
    familyId ??= op.entityId;
    if (op.entityId != familyId) {
      ignored++;
      return;
    }
    final newName = op.payload['name'];
    if (newName is String && newName.trim().isNotEmpty) {
      name = newName;
    }
    final created = op.payload['createdAt'];
    createdAt ??= created is int ? created : op.stamp.wallMs;
  }

  void memberOp(Op op) {
    final id = op.entityId;
    switch (op.kind) {
      case OpKind.add:
        final member = Member.fromJson(op.payload);
        if (member.id != id) {
          ignored++;
          return;
        }
        if (removed.contains(id) || members.containsKey(id)) {
          return;
        }
        members[id] = member;
      case OpKind.set:
        final target = members[id];
        final role = FamilyRole.fromName(op.payload['role'] as String);
        if (target == null) {
          return; // waits: the next rebuild applies it once the member is here
        }
        if (role == FamilyRole.head) {
          // A head change names the head it replaces. If another change
          // already won (earlier HLC), this one is out of date on EVERY
          // device, so all of them skip it the same way.
          final from = op.payload['fromHead'];
          if (from is String) {
            final current = members.values
                .where((m) => m.role == FamilyRole.head)
                .map((m) => m.id)
                .toList();
            if (current.isEmpty || current.first != from) {
              return;
            }
          }
          final asked = op.payload['oldHeadBecomes'];
          var demoted = FamilyRole.adult;
          if (asked is String) {
            final parsed = FamilyRole.fromName(asked);
            if (parsed.isAdult && parsed != FamilyRole.head) {
              demoted = parsed;
            }
          }
          for (final entry in members.entries.toList()) {
            if (entry.key != id && entry.value.role == FamilyRole.head) {
              members[entry.key] = entry.value.copyWith(role: demoted);
            }
          }
        }
        members[id] = target.copyWith(role: role);
      case OpKind.remove:
        members.remove(id);
        removed.add(id);
      default:
        ignored++;
    }
  }

  void joinOp(Op op) {
    final id = op.entityId;
    switch (op.kind) {
      case OpKind.add:
        final request = JoinRequest.fromJson(op.payload);
        if (request.id != id) {
          ignored++;
          return;
        }
        joins.putIfAbsent(id, () => request);
      case OpKind.set:
        final request = joins[id];
        if (request == null || !request.isPending) {
          return;
        }
        final status = op.payload['status'];
        final next = JoinStatus.values.where((s) => s.name == status);
        if (next.isEmpty || next.first == JoinStatus.pending) {
          ignored++;
          return;
        }
        joins[id] = request.decide(next.first, op.authorMemberId, op.stamp.wallMs);
      default:
        ignored++;
    }
  }
}
