import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/application/service_error.dart';
import 'package:tuviboo/engines/vote/head_engine.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/no_confidence.dart';
import 'package:tuviboo/domain/family/role.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int hour = 60 * 60 * 1000;
const int day = 24 * hour;

/// Replacing a head: a no-confidence proposal (2/3 of adults, head cannot
/// vote, 7 days), then a majority election without the old head. Every
/// device re-checks the proposal before it believes the election.
void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member aunt;
  late Member uncle;
  late Member teen;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    aunt = await a.addMember('Aunt', FamilyRole.adult, headId);
    uncle = await a.addMember('Uncle', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
  });

  Future<Receiver> receiverNow() async {
    final device = Receiver();
    await device.receive(await replicatedOps(a));
    return device;
  }

  test('the local service refuses a majority election without a proposal',
      () async {
    await expectLater(
      a.election.startElection(
        starterId: dad.id,
        mode: ElectionMode.majorityVote,
        candidateIds: <String>[dad.id],
        closesAtMs: a.now + hour,
      ),
      failsWith(ServiceError.notAllowed),
    );
    // Everyone agreeing (unanimous consent) is a different, allowed way.
    final handover = await a.election.startElection(
      starterId: headId,
      mode: ElectionMode.unanimousConsent,
      candidateIds: <String>[dad.id],
      closesAtMs: a.now + hour,
    );
    expect(handover.round, 1);
  });

  test('proposal, election and the new head reach a new device in any order',
      () async {
    final p = await a.noConfidence.propose(dad.id);
    await a.noConfidence.approve(proposalId: p.id, voterId: aunt.id);
    await a.noConfidence.approve(proposalId: p.id, voterId: uncle.id);
    a.now += 8 * day;
    final e = (await a.noConfidence.finalize(p.id, actorId: aunt.id))!;
    for (final entry in {
      headId: dad.id,
      dad.id: dad.id,
      aunt.id: dad.id,
      uncle.id: aunt.id,
    }.entries) {
      await a.election.castVote(
        electionId: e.id,
        voterId: entry.key,
        optionId: entry.value,
      );
    }
    a.now = e.closesAtMs + hour;
    await a.election.finalize(e.id, actorId: uncle.id);
    final expected = snap(await a.families.current());
    final ops = await replicatedOps(a);

    final orders = <List<Op>>[
      ops,
      ops.reversed.toList(),
      for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
    ];
    for (final order in orders) {
      final device = Receiver();
      await device.receive(order);
      expect(snap(await device.env.families.current()), expected);
      expect((await device.env.families.current())!.head!.id, dad.id);
      final seen = (await device.env.proposals.find(p.id))!;
      expect(seen.status, ProposalStatus.passed);
      expect(seen.approverIds, <String>{dad.id, aunt.id, uncle.id});
      expect(device.guarded.denied, 0);
      expect(device.guarded.pendingDeferred, 0);
      expect(device.guarded.projectorErrors, 0);
    }
  });

  test('a proposal that ran out of time is expired everywhere', () async {
    final p = await a.noConfidence.propose(dad.id);
    a.now += 31 * day;
    expect(await a.noConfidence.finalize(p.id, actorId: aunt.id), isNull);
    final ops = await replicatedOps(a);
    for (final order in <List<Op>>[ops, ops.reversed.toList()]) {
      final device = Receiver();
      await device.receive(order);
      expect((await device.env.proposals.find(p.id))!.status,
          ProposalStatus.expired);
      expect(device.guarded.denied, 0);
    }
  });

  group('forged proposals and approvals', () {
    late NoConfidenceProposal p;
    late Receiver b;

    setUp(() async {
      p = await a.noConfidence.propose(dad.id);
      b = await receiverNow();
    });

    Future<void> refused(Op op, String reason) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      final before = b.guarded.denied;
      await b.guarded.apply(op);
      if (result.decision.name == 'deny') {
        expect(b.guarded.denied, before + 1);
      }
    }

    Op propose(String author, String target) => fake(
          'noConfidence',
          'p2',
          OpKind.add,
          author,
          {'target': target},
        );

    Op approval(String voter, {String? author, int? wallMs}) => fake(
          'noConfidenceVote',
          '${p.id}/$voter',
          OpKind.set,
          author ?? voter,
          {},
          wallMs: wallMs ?? 2000000,
        );

    test('the head, a child, or a wrong target cannot propose', () async {
      await refused(propose(headId, headId), 'not_allowed');
      await refused(propose(teen.id, headId), 'not_allowed');
      await refused(propose(aunt.id, dad.id), 'head_mismatch');
    });

    test('approvals: own name only, adults only, never the head', () async {
      await refused(approval(uncle.id, author: aunt.id), 'voter_mismatch');
      await refused(approval(teen.id), 'not_allowed');
      await refused(approval(headId), 'not_allowed');
      await refused(approval(uncle.id, wallMs: 40 * day), 'proposal_expired');
      final ghost = fake('noConfidenceVote', 'ghost/${uncle.id}', OpKind.set,
          uncle.id, {});
      expect((await b.authorizer.authorize(ghost)).reason, 'proposal_unknown');
      expect((await b.authorizer.authorize(approval(uncle.id))).decision.name,
          'allow');
    });

    test('"passed" is believed only with 2/3 approvals AND 7 days', () async {
      Op passed(int wall) => fake('noConfidence', p.id, OpKind.set, aunt.id,
          {'status': 'passed'}, wallMs: wall);
      // Only Dad approved so far: not reached (votes may still arrive).
      expect((await b.authorizer.authorize(passed(9 * day))).reason,
          'approvals_unproven');
      await a.noConfidence.approve(proposalId: p.id, voterId: aunt.id);
      await a.noConfidence.approve(proposalId: p.id, voterId: uncle.id);
      b = await receiverNow();
      expect((await b.authorizer.authorize(passed(2 * day))).reason,
          'cooling_period');
      expect((await b.authorizer.authorize(passed(9 * day))).decision.name,
          'allow');
      await refused(
        fake('noConfidence', p.id, OpKind.set, aunt.id, {'status': 'expired'},
            wallMs: 9 * day),
        'not_expired_yet',
      );
    });
  });

  group('a majority election needs a proposal that really passed', () {
    late Receiver b;
    late String pid;

    Map<String, Object?> electionPayload({
      String? proposal,
      List<String>? candidates,
      String mode = 'majorityVote',
    }) =>
        <String, Object?>{
          'mode': mode,
          'candidates': candidates ?? <String>[dad.id, aunt.id],
          'voters': <String>[headId, dad.id, aunt.id, uncle.id],
          'closesAt': 60 * day,
          'round': 1,
          'currentHead': headId,
          if (proposal != null) 'proposal': proposal,
        };

    Op start(Map<String, Object?> payload, {int wallMs = 9 * day}) =>
        fake('election', 'e-new', OpKind.add, dad.id, payload, wallMs: wallMs);

    Future<void> setUpProposal({required int approvals}) async {
      final p = await a.noConfidence.propose(dad.id);
      pid = p.id;
      if (approvals >= 2) {
        await a.noConfidence.approve(proposalId: p.id, voterId: aunt.id);
      }
      if (approvals >= 3) {
        await a.noConfidence.approve(proposalId: p.id, voterId: uncle.id);
      }
      b = await receiverNow();
    }

    test('no proposal at all: denied; unanimous consent needs none', () async {
      await setUpProposal(approvals: 3);
      expect((await b.authorizer.authorize(start(electionPayload()))).reason,
          'needs_no_confidence');
      final unanimous = start(electionPayload(
        mode: 'unanimousConsent',
        candidates: <String>[dad.id],
      ));
      expect((await b.authorizer.authorize(unanimous)).decision.name, 'allow');
    });

    test('a proposal that is not there yet waits', () async {
      await setUpProposal(approvals: 3);
      final result = await b.authorizer
          .authorize(start(electionPayload(proposal: 'nope')));
      expect(result.reason, 'proposal_unknown');
    });

    test('too few approvals wait; cooling time is a firm no', () async {
      await setUpProposal(approvals: 1);
      expect(
        (await b.authorizer.authorize(start(electionPayload(proposal: pid))))
            .reason,
        'approvals_unproven',
      );
      await a.noConfidence.approve(proposalId: pid, voterId: aunt.id);
      await a.noConfidence.approve(proposalId: pid, voterId: uncle.id);
      b = await receiverNow();
      expect(
        (await b.authorizer.authorize(
                start(electionPayload(proposal: pid), wallMs: 2 * day)))
            .reason,
        'cooling_period',
      );
    });

    test('passed: allowed, but the old head may not stand', () async {
      await setUpProposal(approvals: 3);
      final ok = start(electionPayload(proposal: pid));
      expect((await b.authorizer.authorize(ok)).decision.name, 'allow');
      final standing = start(electionPayload(
        proposal: pid,
        candidates: <String>[headId, dad.id],
      ));
      expect((await b.authorizer.authorize(standing)).reason,
          'proposal_mismatch');
    });
  });
}
