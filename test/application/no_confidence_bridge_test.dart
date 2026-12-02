import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/bridge_service.dart';
import 'package:tuviboo/application/service_error.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/time/hlc.dart';
import 'package:tuviboo/domain/family/no_confidence.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/engines/vote/head_engine.dart';

import 'test_env.dart';

const int day = 24 * hour;

void main() {
  group('NoConfidenceService', () {
    test('2/3 of adults + 7 days starts an election; a new head can win',
        () async {
      final env = Env();
      final headId = await env.startFamily();
      final a = await env.addMember('A', FamilyRole.adult, headId);
      final b = await env.addMember('B', FamilyRole.adult, headId);
      final c = await env.addMember('C', FamilyRole.adult, headId);

      final proposal = await env.noConfidence.propose(a.id);
      expect(await env.noConfidence.statusOf(proposal.id),
          NoConfidenceStatus.notReached);
      await env.noConfidence.approve(proposalId: proposal.id, voterId: b.id);
      await env.noConfidence.approve(proposalId: proposal.id, voterId: c.id);
      expect(await env.noConfidence.statusOf(proposal.id),
          NoConfidenceStatus.cooling);
      await expectLater(
        env.noConfidence.finalize(proposal.id),
        failsWith(ServiceError.closed),
      );

      env.now += 7 * day;
      final election = await env.noConfidence.finalize(proposal.id);
      expect(election, isNotNull);
      expect(election!.mode, ElectionMode.majorityVote);
      expect(election.candidateIds.toSet(), {a.id, b.id, c.id});
      expect(election.candidateIds.contains(headId), isFalse);

      for (final voter in [headId, a.id, b.id, c.id]) {
        await env.election.castVote(
          electionId: election.id,
          voterId: voter,
          optionId: c.id,
        );
      }
      final outcome = await env.election.finalize(election.id);
      expect(outcome.status, ElectionStatus.elected);
      final family = await env.families.current();
      expect(family!.head!.id, c.id);
      expect(family.memberById(headId)!.role, FamilyRole.adult);
    });

    test('the head and minors cannot propose or approve', () async {
      final env = Env();
      final headId = await env.startFamily();
      final a = await env.addMember('A', FamilyRole.adult, headId);
      final teen = await env.addMember('Teen', FamilyRole.teen, headId);
      await expectLater(
        env.noConfidence.propose(headId),
        failsWith(ServiceError.notAllowed),
      );
      await expectLater(
        env.noConfidence.propose(teen.id),
        failsWith(ServiceError.notAllowed),
      );
      final proposal = await env.noConfidence.propose(a.id);
      await expectLater(
        env.noConfidence.approve(proposalId: proposal.id, voterId: headId),
        failsWith(ServiceError.notAllowed),
      );
      await expectLater(
        env.noConfidence.approve(proposalId: proposal.id, voterId: teen.id),
        failsWith(ServiceError.notAllowed),
      );
      await expectLater(
        env.noConfidence.propose(a.id),
        failsWith(ServiceError.invalid),
      );
    });

    test('a proposal that never reaches 2/3 expires after 30 days', () async {
      final env = Env();
      final headId = await env.startFamily();
      final a = await env.addMember('A', FamilyRole.adult, headId);
      await env.addMember('B', FamilyRole.adult, headId);
      final proposal = await env.noConfidence.propose(a.id);
      env.now += 31 * day;
      expect(await env.noConfidence.finalize(proposal.id), isNull);
      expect(await env.proposals.active(), isNull);
      expect((await env.proposals.find(proposal.id))!.status,
          ProposalStatus.expired);
    });
  });

  group('BridgeService', () {
    test('a bridge becomes active only when both sides approved', () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      await expectLater(
        env.bridge.propose(actorId: dad.id, remoteFamilyLabel: 'Shah #K2M4'),
        failsWith(ServiceError.notAllowed),
      );
      await expectLater(
        env.bridge.propose(actorId: headId, remoteFamilyLabel: ' '),
        failsWith(ServiceError.invalid),
      );
      final link = await env.bridge
          .propose(actorId: headId, remoteFamilyLabel: 'Shah #K2M4');
      expect(link.isActive, isFalse);
      final active = await env.bridge.recordRemoteApproval(link.id);
      expect(active.isActive, isTrue);
    });

    test('participants: adults by a manager, minors only via a parent',
        () async {
      final env = Env();
      final headId = await env.startFamily();
      final dad = await env.addMember('Dad', FamilyRole.adult, headId);
      final kid = await env.addMember('Kid', FamilyRole.littleOne, headId);
      final link = await env.bridge
          .propose(actorId: headId, remoteFamilyLabel: 'Shah #K2M4');
      await env.bridge.recordRemoteApproval(link.id);
      await env.bridge
          .addParticipant(actorId: headId, bridgeId: link.id, memberId: dad.id);
      await expectLater(
        env.bridge.addParticipant(
            actorId: headId, bridgeId: link.id, memberId: kid.id),
        failsWith(ServiceError.notAllowed),
      );
      await env.childSetup.setup(parentId: headId, childId: kid.id);
      await env.bridge
          .addParticipant(actorId: headId, bridgeId: link.id, memberId: kid.id);
      expect(await env.bridge.canSend(bridgeId: link.id, memberId: dad.id),
          isTrue);
      expect(await env.bridge.canSend(bridgeId: link.id, memberId: headId),
          isFalse);
    });

    test('leaving closes the bridge and clears participants', () async {
      final env = Env();
      final headId = await env.startFamily();
      final link = await env.bridge
          .propose(actorId: headId, remoteFamilyLabel: 'Shah #K2M4');
      await env.bridge.recordRemoteApproval(link.id);
      await env.bridge.addParticipant(
          actorId: headId, bridgeId: link.id, memberId: headId);
      expect(await env.bridge.canSend(bridgeId: link.id, memberId: headId),
          isTrue);
      final left = await env.bridge.leave(actorId: headId, bridgeId: link.id);
      expect(left.isActive, isFalse);
      expect(left.participantIds, isEmpty);
      expect(await env.bridge.canSend(bridgeId: link.id, memberId: headId),
          isFalse);
    });
  });

  group('BridgeGuard', () {
    Op op(String entity) => Op(
          stamp: const Hlc(1, 0, 'a'),
          entity: entity,
          entityId: 'id',
          kind: OpKind.set,
          authorMemberId: 'm',
          payload: const <String, Object?>{},
        );

    test('only bridge entities may cross to another family', () {
      for (final entity in [
        'family',
        'member',
        'join',
        'chat',
        'message',
        'poll',
        'ballot',
        'election',
        'electionBallot',
        'status',
        'task',
        'locationConsent',
        'child',
        'noConfidence',
        'noConfidenceVote',
      ]) {
        expect(BridgeGuard.mayCross(entity), isFalse, reason: entity);
      }
      expect(BridgeGuard.mayCross('bridgeMessage'), isTrue);
    });

    test('filterForBridge drops everything else', () {
      final kept = BridgeGuard.filterForBridge(
        [op('message'), op('bridgeMessage'), op('locationConsent')],
      );
      expect(kept.map((o) => o.entity).toList(), ['bridgeMessage']);
    });
  });
}
