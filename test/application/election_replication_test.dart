import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/election.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/engines/vote/head_engine.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int hour = 60 * 60 * 1000;

/// A real election on device A, replayed on a device that starts with no
/// family and sees the ops in every order.
void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member aunt;
  late Member uncle;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    aunt = await a.addMember('Aunt', FamilyRole.adult, headId);
    uncle = await a.addMember('Uncle', FamilyRole.adult, headId);
    await a.addMember('Teen', FamilyRole.teen, headId);
  });

  Future<Election> start(ElectionMode mode, List<String> candidates) =>
      a.election.startElection(
        starterId: headId,
        mode: mode,
        candidateIds: candidates,
        closesAtMs: a.now + hour,
      );

  /// Replacing a head takes a no-confidence proposal first: 2/3 of adults
  /// (the head cannot vote) and 7 days; then a majority election without the
  /// old head. Candidates: Dad, Aunt, Uncle.
  Future<Election> startMajority() async {
    final proposal = await a.noConfidence.propose(dad.id);
    await a.noConfidence.approve(proposalId: proposal.id, voterId: aunt.id);
    await a.noConfidence.approve(proposalId: proposal.id, voterId: uncle.id);
    a.now += 8 * 24 * hour;
    return (await a.noConfidence.finalize(proposal.id))!;
  }

  Future<void> vote(Election e, Map<String, String> votes) async {
    for (final entry in votes.entries) {
      await a.election.castVote(
        electionId: e.id,
        voterId: entry.key,
        optionId: entry.value,
      );
    }
  }

  Future<void> closeTime(Election e) async => a.now = e.closesAtMs + hour;

  group('a finished election replicates', () {
    test('clear winner: the new head is the same on every device, any order',
        () async {
      final e = await startMajority();
      await vote(e, {
        headId: dad.id,
        dad.id: dad.id,
        uncle.id: dad.id,
        aunt.id: aunt.id,
      });
      await closeTime(e);
      // Any adult may write the result; here the aunt (a loser) does.
      final outcome = await a.election.finalize(e.id, actorId: aunt.id);
      expect(outcome.status, ElectionStatus.elected);
      final expected = snap(await a.families.current());
      final ops = await replicatedOps(a);

      final orders = <List<Op>>[
        ops,
        ops.reversed.toList(),
        for (var seed = 1; seed <= 15; seed++) ops.toList()..shuffle(Random(seed)),
      ];
      for (final order in orders) {
        final device = Receiver();
        await device.receive(order);
        expect(snap(await device.env.families.current()), expected);
        final family = (await device.env.families.current())!;
        expect(family.head!.id, dad.id);
        expect(family.memberById(headId)!.role, FamilyRole.adult);
        final seen = (await device.env.elections.find(e.id))!;
        expect(seen.finished, isTrue);
        expect(seen.ballots.length, 4);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
        expect(device.guarded.projectorErrors, 0);
      }
    });

    test('a tie creates the second round everywhere; the head stays',
        () async {
      final e = await startMajority();
      await vote(e, {
        headId: dad.id,
        dad.id: dad.id,
        uncle.id: aunt.id,
        aunt.id: aunt.id,
      });
      await closeTime(e);
      final outcome = await a.election.finalize(e.id, actorId: headId);
      expect(outcome.status, ElectionStatus.revote);
      final second = (await a.elections.active())!;
      expect(second.round, 2);

      final ops = await replicatedOps(a);
      for (final order in <List<Op>>[ops, ops.reversed.toList()]) {
        final device = Receiver();
        await device.receive(order);
        final seen = (await device.env.elections.find(second.id))!;
        expect(seen.round, 2);
        expect(seen.finished, isFalse);
        expect((await device.env.elections.find(e.id))!.finished, isTrue);
        expect((await device.env.families.current())!.head!.id, headId);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
      }
    });

    test('unanimous consent: everyone approves, the head changes', () async {
      final e = await start(ElectionMode.unanimousConsent, [dad.id]);
      await vote(e, {
        for (final id in [headId, dad.id, aunt.id, uncle.id])
          id: HeadElectionEngine.approveOption,
      });
      await closeTime(e);
      await a.election.finalize(e.id, actorId: dad.id);
      final device = Receiver();
      await device.receive((await replicatedOps(a)).reversed);
      expect((await device.env.families.current())!.head!.id, dad.id);
      expect(device.guarded.denied, 0);
    });
  });

  group('a head change is believed only after a recount', () {
    late Election e;
    late Receiver b;
    late String familyId;

    Op headOp(String target, {Map<String, Object?> extra = const {}}) => fake(
          'member',
          target,
          OpKind.set,
          uncle.id,
          <String, Object?>{
            'role': FamilyRole.head.name,
            'fromHead': headId,
            'election': e.id,
            ...extra,
          },
          wallMs: e.closesAtMs + hour,
        );

    setUp(() async {
      e = await startMajority();
      await vote(e, {headId: dad.id, dad.id: dad.id, aunt.id: aunt.id});
      familyId = (await a.families.current())!.id;
      expect(familyId, isNotEmpty);
      b = Receiver();
      await b.receive(await replicatedOps(a)); // family + election + 3 votes
    });

    Future<String> headNow() async =>
        (await b.env.families.current())!.head!.id;

    test('not the winner, with every vote in: denied', () async {
      // Uncle's vote is the last one: dad 3, aunt 1 (nobody missing).
      await vote(e, {uncle.id: dad.id});
      await b.receive(await replicatedOps(a));
      final result = await b.authorizer.authorize(headOp(aunt.id));
      expect(result.reason, 'not_the_winner');
      await b.guarded.apply(headOp(aunt.id));
      expect(await headNow(), headId);
    });

    test('a lead that missing votes could still flip waits, never applies',
        () async {
      // dad 2, aunt 1, uncle has not voted: 2 <= 1 + 1 -> unsettled.
      final result = await b.authorizer.authorize(headOp(dad.id));
      expect(result.reason, 'election_unsettled');
      await b.guarded.apply(headOp(dad.id));
      expect(await headNow(), headId);
      expect(b.guarded.pendingDeferred, 1);
    });

    test('an election that is not known yet waits', () async {
      final result = await b.authorizer.authorize(
        headOp(dad.id, extra: {'election': 'no-such-election'}),
      );
      expect(result.reason, 'election_unknown');
    });

    test('no election named at all: denied', () async {
      final op = fake('member', dad.id, OpKind.set, dad.id,
          {'role': 'head', 'fromHead': headId}, wallMs: e.closesAtMs + hour);
      expect((await b.authorizer.authorize(op)).reason,
          'headship_needs_election');
    });

    test('an election that started against another head is refused',
        () async {
      final result = await b.authorizer.authorize(
        headOp(dad.id, extra: {'fromHead': aunt.id}),
      );
      expect(result.reason, 'election_head_mismatch');
    });

    test('a child cannot write the result', () async {
      final teen = (await b.env.families.current())!
          .members
          .firstWhere((m) => m.role == FamilyRole.teen);
      final op = fake('member', dad.id, OpKind.set, teen.id,
          {'role': 'head', 'fromHead': headId, 'election': e.id},
          wallMs: e.closesAtMs + hour);
      expect((await b.authorizer.authorize(op)).reason, 'adults_only');
    });
  });

  group('forged election and vote ops', () {
    late Receiver b;
    late Election e;

    setUp(() async {
      e = await startMajority();
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> refused(Op op, String reason) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      await b.guarded.apply(op);
      expect(b.guarded.denied, greaterThan(0));
    }

    Map<String, Object?> payload(List<String> voters,
            {List<String>? candidates}) =>
        <String, Object?>{
          'mode': 'majorityVote',
          'candidates': candidates ?? <String>[dad.id],
          'voters': voters,
          'closesAt': a.now + 5 * hour,
          'round': 1,
          'currentHead': headId,
        };

    test('an election that leaves adults out', () async {
      await refused(
        fake('election', 'e2', OpKind.add, headId,
            payload(<String>[headId, dad.id])),
        'voters_exclude_adults',
      );
    });

    test('an election that lets a child vote', () async {
      final teen = (await b.env.families.current())!
          .members
          .firstWhere((m) => m.role == FamilyRole.teen);
      await refused(
        fake('election', 'e2', OpKind.add, headId,
            payload(<String>[headId, dad.id, aunt.id, uncle.id, teen.id])),
        'voters_not_adults',
      );
    });

    test('a candidate who may not vote, and a child starting one', () async {
      await refused(
        fake('election', 'e2', OpKind.add, headId,
            payload(<String>[headId, dad.id, aunt.id, uncle.id],
                candidates: <String>['stranger'])),
        'bad_shape',
      );
      final teen = (await b.env.families.current())!
          .members
          .firstWhere((m) => m.role == FamilyRole.teen);
      await refused(
        fake('election', 'e3', OpKind.add, teen.id,
            payload(<String>[headId, dad.id, aunt.id, uncle.id])),
        'adults_only',
      );
    });

    test('votes in another name, by a non-voter, late, or for no candidate',
        () async {
      await refused(
        fake('electionBallot', '${e.id}/${dad.id}', OpKind.set, aunt.id,
            {'option': dad.id}),
        'voter_mismatch',
      );
      final teen = (await b.env.families.current())!
          .members
          .firstWhere((m) => m.role == FamilyRole.teen);
      await refused(
        fake('electionBallot', '${e.id}/${teen.id}', OpKind.set, teen.id,
            {'option': dad.id}),
        'not_eligible',
      );
      await refused(
        fake('electionBallot', '${e.id}/${uncle.id}', OpKind.set, uncle.id,
            {'option': headId}), // the old head is not a candidate
        'bad_choice',
      );
      await refused(
        fake('electionBallot', '${e.id}/${uncle.id}', OpKind.set, uncle.id,
            {'option': dad.id},
            wallMs: e.closesAtMs + 1),
        'election_closed',
      );
    });

    test('a vote for an election nobody has heard of waits', () async {
      final op = fake('electionBallot', 'ghost/${uncle.id}', OpKind.set,
          uncle.id, {'option': dad.id});
      expect((await b.authorizer.authorize(op)).reason, 'election_unknown');
    });

    test('closing an election early, with votes missing, waits', () async {
      final op = fake('election', e.id, OpKind.set, headId,
          {'finished': true}, wallMs: a.now + 10);
      expect((await b.authorizer.authorize(op)).reason, 'election_open');
    });
  });

  test('two head changes against the same head: the earlier one wins on '
      'every device, in any order', () async {
    final ops = await replicatedOps(a);
    Op change(String target, int wall) => fake(
          'member',
          target,
          OpKind.set,
          headId,
          {'role': 'head', 'fromHead': headId, 'oldHeadBecomes': 'adult'},
          wallMs: wall,
        );
    final first = change(dad.id, 5000000);
    final second = change(aunt.id, 5000001);
    for (final order in <List<Op>>[
      [first, second],
      [second, first],
    ]) {
      final device = Receiver();
      await device.raw.restore(<Op>[...ops, ...order]);
      final family = (await device.env.families.current())!;
      expect(family.head!.id, dad.id);
      expect(family.memberById(aunt.id)!.role, FamilyRole.adult);
      expect(family.validate(), isEmpty);
    }
  });
}
