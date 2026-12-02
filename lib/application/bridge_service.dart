/// Family Bridge (foundation): approval on both sides, explicit participants,
/// leave at any time. Real cross-family networking comes with the mesh layer.
library;

import '../core/sync/op.dart';
import '../domain/bridge/bridge_link.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/repositories.dart';
import 'op_emitter.dart';
import 'service_error.dart';

/// The ONLY gate between a family and a bridge. Everything else about the
/// family (members, chats, locations, polls, vault...) must never cross.
abstract final class BridgeGuard {
  static const Set<String> allowedEntities = <String>{
    'bridgeMessage',
    'bridgeApproval',
  };

  static bool mayCross(String entity) => allowedEntities.contains(entity);

  static List<Op> filterForBridge(Iterable<Op> ops) => [
        for (final op in ops)
          if (mayCross(op.entity)) op,
      ];
}

final class BridgeService {
  BridgeService({
    required this.families,
    required this.bridges,
    required this.children,
    required this.emitter,
    required this.nowMs,
  });

  static const int maxLabelLength = 40;

  final FamilyRepository families;
  final BridgeRepository bridges;
  final ChildProfileRepository children;
  final OpEmitter emitter;
  final NowMs nowMs;

  /// A family manager proposes (this counts as our approval).
  Future<BridgeLink> propose({
    required String actorId,
    required String remoteFamilyLabel,
  }) async {
    final family = await _requireFamily();
    _requireManager(family, actorId);
    final label = remoteFamilyLabel.trim();
    if (label.isEmpty || label.length > maxLabelLength) {
      throw const ServiceException(ServiceError.invalid, 'bad label');
    }
    final link = BridgeLink(
      id: emitter.newId(),
      remoteFamilyLabel: label,
      createdAtMs: nowMs(),
      localApproved: true,
    );
    await bridges.save(link);
    await _log('bridgeApproval', link.id, actorId, {'label': label});
    return link;
  }

  Future<BridgeLink> approveLocal({
    required String actorId,
    required String bridgeId,
  }) async {
    final family = await _requireFamily();
    _requireManager(family, actorId);
    final link = await _require(bridgeId);
    final updated = link.copyWith(localApproved: true);
    await bridges.save(updated);
    await _log('bridgeApproval', bridgeId, actorId, {'side': 'local'});
    return updated;
  }

  /// Called by the sync layer when the other family approved.
  Future<BridgeLink> recordRemoteApproval(String bridgeId) async {
    final link = await _require(bridgeId);
    final updated = link.copyWith(remoteApproved: true);
    await bridges.save(updated);
    return updated;
  }

  /// Adults are added by a manager. A minor needs one of their parents.
  Future<BridgeLink> addParticipant({
    required String actorId,
    required String bridgeId,
    required String memberId,
  }) async {
    final family = await _requireFamily();
    final actor = _requireMember(family, actorId);
    final member = _requireMember(family, memberId);
    final link = await _require(bridgeId);
    if (link.leftAtMs != null) {
      throw const ServiceException(ServiceError.closed, 'bridge was left');
    }
    if (member.role.isMinor) {
      final profile = await children.find(memberId);
      if (profile == null || !profile.parentIds.contains(actorId)) {
        throw const ServiceException(ServiceError.notAllowed, 'parent needed');
      }
    } else if (!actor.role.canManageFamily && actorId != memberId) {
      throw const ServiceException(ServiceError.notAllowed, 'not allowed');
    }
    final updated =
        link.copyWith(participantIds: {...link.participantIds, memberId});
    await bridges.save(updated);
    await _log('bridgeApproval', bridgeId, actorId, {'add': memberId});
    return updated;
  }

  /// Either side can leave with one tap; participants are cleared.
  Future<BridgeLink> leave({
    required String actorId,
    required String bridgeId,
  }) async {
    final family = await _requireFamily();
    _requireManager(family, actorId);
    final link = await _require(bridgeId);
    final updated = link.copyWith(
      leftAtMs: nowMs(),
      participantIds: const <String>{},
    );
    await bridges.save(updated);
    await _log('bridgeApproval', bridgeId, actorId, {'left': true});
    return updated;
  }

  Future<bool> canSend({
    required String bridgeId,
    required String memberId,
  }) async {
    final link = await bridges.find(bridgeId);
    return link != null &&
        link.isActive &&
        link.participantIds.contains(memberId);
  }

  void _requireManager(Family family, String actorId) {
    final actor = _requireMember(family, actorId);
    if (!actor.role.canManageFamily) {
      throw const ServiceException(ServiceError.notAllowed, 'managers only');
    }
  }

  Member _requireMember(Family family, String id) {
    final member = family.memberById(id);
    if (member == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown member');
    }
    return member;
  }

  Future<BridgeLink> _require(String id) async {
    final link = await bridges.find(id);
    if (link == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown bridge');
    }
    return link;
  }

  Future<Family> _requireFamily() async {
    final family = await families.current();
    if (family == null) {
      throw const ServiceException(ServiceError.notFound, 'no family');
    }
    return family;
  }

  Future<void> _log(
    String entity,
    String id,
    String actorId,
    Map<String, Object?> payload,
  ) {
    return emitter.emit(
      entity: entity,
      entityId: id,
      kind: OpKind.set,
      authorMemberId: actorId,
      payload: payload,
    );
  }
}
