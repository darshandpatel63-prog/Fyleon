import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/application/service_error.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/bridge/bridge_link.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int day = 24 * 60 * 60 * 1000;

String linkText(BridgeLink? l) => l == null
    ? 'none'
    : '${l.id} "${l.remoteFamilyLabel}" at ${l.createdAtMs} local ${l.localApproved} '
        'remote ${l.remoteApproved} left ${l.leftAtMs} '
        'with ${(l.participantIds.toList()..sort())}';

/// The Family Bridge between the devices of ONE family. (The other family's
/// approval needs cross-family trust and is not replicated.)
void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member aunt;
  late Member teen;
  late Member kid;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    aunt = await a.addMember('Aunt', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
    kid = await a.addMember('Kid', FamilyRole.littleOne, headId);
    await a.childSetup.setup(parentId: dad.id, childId: kid.id);
  });

  Op f(String id, String author, Map<String, Object?> payload,
          {int wall = 3 * day, OpKind kind = OpKind.set}) =>
      fake('bridgeApproval', id, kind, author, payload, wallMs: wall);

  group('the link replicates', () {
    test('proposal, approval, participants: same everywhere, any order',
        () async {
      final link = await a.bridge.propose(
        actorId: headId,
        remoteFamilyLabel: 'Sharma #4821',
      );
      await a.bridge.addParticipant(
          actorId: headId, bridgeId: link.id, memberId: dad.id);
      await a.bridge.addParticipant(
          actorId: aunt.id, bridgeId: link.id, memberId: aunt.id);
      await a.bridge.addParticipant(
          actorId: dad.id, bridgeId: link.id, memberId: kid.id);
      await a.bridge.approveLocal(actorId: headId, bridgeId: link.id);
      final expected = linkText(await a.bridges.find(link.id));
      expect(expected, contains('local true'));

      final ops = await replicatedOps(a);
      final orders = <List<Op>>[
        ops,
        ops.reversed.toList(),
        for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
      ];
      for (final order in orders) {
        final device = Receiver();
        await device.receive(order);
        expect(linkText(await device.env.bridges.find(link.id)), expected);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
      }
    });

    test("this device's own record of the other family's approval survives",
        () async {
      final link = await a.bridge.propose(
          actorId: headId, remoteFamilyLabel: 'Sharma #4821');
      final device = Receiver();
      await device.receive(await replicatedOps(a));
      await device.env.bridge.recordRemoteApproval(link.id);
      await device.receive([
        f(link.id, headId, {'add': dad.id}, wall: 4 * day),
      ]);
      final seen = (await device.env.bridges.find(link.id))!;
      expect(seen.remoteApproved, isTrue);
      expect(seen.participantIds, <String>{dad.id});
      // The other devices never heard of it (it is not an op).
      expect((await a.bridges.find(link.id))!.remoteApproved, isFalse);
    });

    test('leaving is final: nobody is added afterwards, in any order',
        () async {
      final link = await a.bridge.propose(
          actorId: headId, remoteFamilyLabel: 'Sharma #4821');
      await a.bridge.addParticipant(
          actorId: headId, bridgeId: link.id, memberId: dad.id);
      await a.bridge.leave(actorId: headId, bridgeId: link.id);
      final late = f(link.id, headId, {'add': aunt.id}, wall: 9 * day);
      final base = await replicatedOps(a);
      for (final order in <List<Op>>[
        [...base, late],
        [late, ...base.reversed],
      ]) {
        final device = Receiver();
        await device.receive(order);
        final seen = (await device.env.bridges.find(link.id))!;
        expect(seen.leftAtMs, isNotNull);
        expect(seen.participantIds, isEmpty);
        expect(seen.isActive, isFalse);
      }
    });

    test('the service itself refuses to add someone to a bridge that was left',
        () async {
      final link = await a.bridge.propose(
          actorId: headId, remoteFamilyLabel: 'Sharma #4821');
      await a.bridge.leave(actorId: headId, bridgeId: link.id);
      await expectLater(
        a.bridge.addParticipant(
            actorId: headId, bridgeId: link.id, memberId: dad.id),
        failsWith(ServiceError.closed),
      );
    });
  });

  group('the rules', () {
    late Receiver b;
    late String id;
    setUp(() async {
      final link = await a.bridge.propose(
          actorId: headId, remoteFamilyLabel: 'Sharma #4821');
      id = link.id;
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> check(Op op, String reason, AuthDecision decision) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      expect(result.decision, decision);
    }

    test('only managers propose, approve or leave', () async {
      const deny = AuthDecision.deny;
      await check(f('new', dad.id, {'label': 'X #1'}), 'managers_only', deny);
      await check(f(id, dad.id, {'side': 'local'}), 'managers_only', deny);
      await check(f(id, dad.id, {'left': true}), 'managers_only', deny);
      await check(f('new', headId, {'label': ' '}), 'bad_shape', deny);
      await check(f('new', headId, {'label': 'x' * 41}), 'bad_shape', deny);
      await check(f('ghost', headId, {'side': 'local'}), 'bridge_unknown',
          AuthDecision.defer);
      await check(f(id, headId, {'colour': 'red'}), 'bad_shape', deny);
      await check(f(id, headId, {'label': 'X #1'}, kind: OpKind.add),
          'kind_not_supported', deny);
    });

    test('who may be added: adults by a manager (or themselves); a Little One '
        'only by a parent; a teen not at all', () async {
      const deny = AuthDecision.deny;
      await check(f(id, aunt.id, {'add': dad.id}), 'not_allowed', deny);
      await check(f(id, aunt.id, {'add': teen.id}), 'parent_needed', deny);
      await check(f(id, aunt.id, {'add': kid.id}), 'parent_needed', deny);
      await check(f(id, dad.id, {'add': 'ghost'}), 'member_unknown',
          AuthDecision.defer);
      for (final ok in <Op>[
        f(id, aunt.id, {'add': aunt.id}),
        f(id, headId, {'add': dad.id}),
        f(id, dad.id, {'add': kid.id}),
      ]) {
        expect((await b.authorizer.authorize(ok)).decision, AuthDecision.allow);
      }
    });
  });
}
