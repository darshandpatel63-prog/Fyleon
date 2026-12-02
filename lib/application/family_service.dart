/// Family lifecycle: create, join requests, roles, headship.
/// Rules: docs/specs/01_FAMILY_ROLES_VOTING.md.
library;

import '../core/identity/family_id.dart';
import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/join_request.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';
import 'op_emitter.dart';
import 'service_error.dart';

/// Number of member colors in the UI palette.
const int kMemberColorCount = 6;

final class FamilyService {
  FamilyService({
    required this.families,
    required this.joinRequests,
    required this.emitter,
    required this.nowMs,
  });

  final FamilyRepository families;
  final JoinRequestRepository joinRequests;
  final OpEmitter emitter;
  final NowMs nowMs;

  Future<Family> createFamily({
    required String familyName,
    required String founderName,
  }) async {
    final name = normalizeFamilyName(familyName);
    final founder = founderName.trim();
    if (name.isEmpty || founder.isEmpty) {
      throw const ServiceException(ServiceError.invalid, 'empty name');
    }
    final founderId = emitter.newId();
    final familyId = emitter.newId();
    final head = Member(
      id: founderId,
      displayName: founder,
      role: FamilyRole.head,
      joinedAtMs: nowMs(),
    );
    final family = Family(
      id: familyId,
      name: name,
      createdAtMs: nowMs(),
      members: [head],
    );
    await families.save(family);
    await emitter.emit(
      entity: 'family',
      entityId: familyId,
      kind: OpKind.set,
      authorMemberId: founderId,
      payload: {'name': name, 'createdAt': family.createdAtMs},
    );
    await emitter.emit(
      entity: 'member',
      entityId: founderId,
      kind: OpKind.add,
      authorMemberId: founderId,
      payload: head.toJson(),
    );
    return family;
  }

  Future<JoinRequest> requestToJoin({
    required String familyId,
    required String displayName,
    FamilyRole requestedRole = FamilyRole.adult,
  }) async {
    final family = await _requireFamily();
    if (family.id != familyId) {
      throw const ServiceException(ServiceError.notFound, 'unknown family');
    }
    final name = displayName.trim();
    if (name.isEmpty || requestedRole == FamilyRole.head) {
      throw const ServiceException(ServiceError.invalid, 'bad request');
    }
    final request = JoinRequest(
      id: emitter.newId(),
      familyId: familyId,
      displayName: name,
      requestedAtMs: nowMs(),
      requestedRole: requestedRole,
    );
    await joinRequests.save(request);
    await emitter.emit(
      entity: 'join',
      entityId: request.id,
      kind: OpKind.add,
      authorMemberId: request.id,
      payload: request.toJson(),
    );
    return request;
  }

  /// An adult approves. Co-head needs a manager; head is only by election.
  Future<Member> approveJoin({
    required String requestId,
    required String approverId,
    FamilyRole? role,
  }) async {
    final family = await _requireFamily();
    final approver = _requireMember(family, approverId);
    if (!approver.role.isAdult) {
      throw const ServiceException(ServiceError.notAllowed, 'adults only');
    }
    final request = await _requirePending(requestId);
    final finalRole = role ?? request.requestedRole;
    if (finalRole == FamilyRole.head) {
      throw const ServiceException(ServiceError.invalid, 'head by election');
    }
    if (finalRole == FamilyRole.coHead && !approver.role.canManageFamily) {
      throw const ServiceException(ServiceError.notAllowed, 'managers only');
    }
    final member = Member(
      id: emitter.newId(),
      displayName: request.displayName,
      role: finalRole,
      joinedAtMs: nowMs(),
      colorIndex: family.members.length % kMemberColorCount,
    );
    await families.save(family.withMembers([...family.members, member]));
    await joinRequests.save(
      request.decide(JoinStatus.approved, approverId, nowMs()),
    );
    await emitter.emit(
      entity: 'member',
      entityId: member.id,
      kind: OpKind.add,
      authorMemberId: approverId,
      payload: member.toJson(),
    );
    // Other devices must also see the request as decided.
    await emitter.emit(
      entity: 'join',
      entityId: request.id,
      kind: OpKind.set,
      authorMemberId: approverId,
      payload: {'status': JoinStatus.approved.name},
    );
    return member;
  }

  Future<void> declineJoin({
    required String requestId,
    required String approverId,
  }) async {
    final family = await _requireFamily();
    final approver = _requireMember(family, approverId);
    if (!approver.role.isAdult) {
      throw const ServiceException(ServiceError.notAllowed, 'adults only');
    }
    final request = await _requirePending(requestId);
    await joinRequests.save(
      request.decide(JoinStatus.declined, approverId, nowMs()),
    );
    await emitter.emit(
      entity: 'join',
      entityId: requestId,
      kind: OpKind.set,
      authorMemberId: approverId,
      payload: {'status': 'declined'},
    );
  }

  Future<Family> changeRole({
    required String actorId,
    required String targetId,
    required FamilyRole newRole,
  }) async {
    final family = await _requireFamily();
    final actor = _requireMember(family, actorId);
    final target = _requireMember(family, targetId);
    if (!actor.role.canManageFamily) {
      throw const ServiceException(ServiceError.notAllowed, 'managers only');
    }
    if (target.role == FamilyRole.head) {
      throw const ServiceException(ServiceError.notAllowed, 'use election');
    }
    if (newRole == FamilyRole.head) {
      throw const ServiceException(ServiceError.invalid, 'head by election');
    }
    final touchesCoHead =
        newRole == FamilyRole.coHead || target.role == FamilyRole.coHead;
    if (touchesCoHead && !actor.role.isHead) {
      throw const ServiceException(ServiceError.notAllowed, 'head only');
    }
    if (target.role == newRole) {
      return family;
    }
    final updated = family.withMembers([
      for (final m in family.members)
        if (m.id == targetId) m.copyWith(role: newRole) else m,
    ]);
    await families.save(updated);
    await emitter.emit(
      entity: 'member',
      entityId: targetId,
      kind: OpKind.set,
      authorMemberId: actorId,
      payload: {'role': newRole.name},
    );
    return updated;
  }

  Future<Family> removeMember({
    required String actorId,
    required String targetId,
  }) async {
    final family = await _requireFamily();
    final actor = _requireMember(family, actorId);
    final target = _requireMember(family, targetId);
    if (!actor.role.canManageFamily) {
      throw const ServiceException(ServiceError.notAllowed, 'managers only');
    }
    if (target.role == FamilyRole.head ||
        (target.role == FamilyRole.coHead && !actor.role.isHead)) {
      throw const ServiceException(ServiceError.notAllowed, 'cannot remove');
    }
    return _withoutMember(family, targetId, actorId);
  }

  /// A member leaves. The head must hand over headship first.
  Future<Family> leaveFamily(String memberId) async {
    final family = await _requireFamily();
    final member = _requireMember(family, memberId);
    if (member.role == FamilyRole.head) {
      throw const ServiceException(ServiceError.notAllowed, 'hand over first');
    }
    return _withoutMember(family, memberId, memberId);
  }

  /// Used by the election service only. The old head becomes
  /// [oldHeadBecomes] (an adult role, not head).
  ///
  /// [electionId] names the election that justifies it: other devices check
  /// that election's result themselves before they believe this op.
  /// [actorId] is who writes the op (any adult; defaults to the new head).
  Future<Family> transferHeadship({
    required String newHeadId,
    FamilyRole oldHeadBecomes = FamilyRole.adult,
    String? actorId,
    String? electionId,
  }) async {
    final family = await _requireFamily();
    final newHead = _requireMember(family, newHeadId);
    if (!newHead.role.isAdult) {
      throw const ServiceException(ServiceError.invalid, 'head must be adult');
    }
    if (!oldHeadBecomes.isAdult || oldHeadBecomes == FamilyRole.head) {
      throw const ServiceException(ServiceError.invalid, 'bad demotion');
    }
    if (newHead.role == FamilyRole.head) {
      return family;
    }
    final oldHeadId = family.head?.id;
    final updated = family.withMembers([
      for (final m in family.members)
        if (m.id == newHeadId)
          m.copyWith(role: FamilyRole.head)
        else if (m.role == FamilyRole.head)
          m.copyWith(role: oldHeadBecomes)
        else
          m,
    ]);
    await families.save(updated);
    await emitter.emit(
      entity: 'member',
      entityId: newHeadId,
      kind: OpKind.set,
      authorMemberId: actorId ?? newHeadId,
      payload: {
        'role': FamilyRole.head.name,
        'oldHeadBecomes': oldHeadBecomes.name,
        'fromHead': oldHeadId,
        if (electionId != null) 'election': electionId,
      },
    );
    return updated;
  }

  Future<Family> _withoutMember(
    Family family,
    String targetId,
    String actorId,
  ) async {
    final updated = family.withMembers([
      for (final m in family.members)
        if (m.id != targetId) m,
    ]);
    await families.save(updated);
    await emitter.emit(
      entity: 'member',
      entityId: targetId,
      kind: OpKind.remove,
      authorMemberId: actorId,
    );
    return updated;
  }

  Future<Family> _requireFamily() async {
    final family = await families.current();
    if (family == null) {
      throw const ServiceException(ServiceError.notFound, 'no family');
    }
    return family;
  }

  Member _requireMember(Family family, String id) {
    final member = family.memberById(id);
    if (member == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown member');
    }
    return member;
  }

  Future<JoinRequest> _requirePending(String requestId) async {
    final request = await joinRequests.find(requestId);
    if (request == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown request');
    }
    if (!request.isPending) {
      throw const ServiceException(ServiceError.invalid, 'already decided');
    }
    return request;
  }
}
