import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/join_request.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member teen;
  late Member little;
  late Receiver b;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
    little = await a.addMember('Little', FamilyRole.littleOne, headId);
    b = Receiver();
  });

  group('a device with no family learns it from ops', () {
    test('in order: same family, same requests, nothing denied', () async {
      await b.receive(await structureOps(a));
      expect(snap(await b.env.families.current()),
          snap(await a.families.current()));
      expect(b.guarded.denied, 0);
      expect(b.guarded.pendingDeferred, 0);
      expect(b.raw.ignoredInLastFold, 0);
      expect(b.raw.invalidFolds, 0);
      expect(await b.env.joins.pending(), isEmpty); // all three were approved
    });

    test('reverse order gives the same family', () async {
      await b.receive((await structureOps(a)).reversed);
      expect(snap(await b.env.families.current()),
          snap(await a.families.current()));
      expect(b.guarded.denied, 0);
      expect(b.guarded.pendingDeferred, 0);
    });

    test('20 random orders all give the same family and join requests',
        () async {
      final ops = await structureOps(a);
      final expected = snap(await a.families.current());
      for (var seed = 1; seed <= 20; seed++) {
        final device = Receiver();
        await device.receive(ops.toList()..shuffle(Random(seed)));
        expect(snap(await device.env.families.current()), expected,
            reason: 'seed $seed');
        expect(device.guarded.denied, 0, reason: 'seed $seed');
        expect(device.guarded.pendingDeferred, 0, reason: 'seed $seed');
      }
    });

    test('the same op twice changes nothing (projector level)', () async {
      final ops = await structureOps(a);
      await b.raw.restore(ops);
      final first = snap(await b.env.families.current());
      for (final op in ops) {
        await b.raw.apply(op);
      }
      expect(snap(await b.env.families.current()), first);
    });

    test('join requests keep their status and who decided', () async {
      final request = await a.family.requestToJoin(
        familyId: (await a.families.current())!.id,
        displayName: 'Cousin',
      );
      final declined = await a.family.requestToJoin(
        familyId: (await a.families.current())!.id,
        displayName: 'Stranger',
      );
      await a.family.declineJoin(requestId: declined.id, approverId: dad.id);
      await b.receive((await structureOps(a)).reversed);
      expect(snapJoin(await b.env.joins.find(request.id)),
          snapJoin(await a.joins.find(request.id)));
      final seenDeclined = await b.env.joins.find(declined.id);
      expect(seenDeclined!.status, JoinStatus.declined);
      expect(seenDeclined.decidedBy, dad.id);
      expect(
        (await b.env.joins.pending()).map((r) => r.id).toList(),
        <String>[request.id],
      );
    });
  });

  group('changes after the family exists', () {
    test('the latest role change wins, whatever the arrival order', () async {
      await a.family
          .changeRole(actorId: headId, targetId: dad.id, newRole: FamilyRole.coHead);
      await a.family
          .changeRole(actorId: headId, targetId: dad.id, newRole: FamilyRole.adult);
      final ops = await structureOps(a);
      for (final order in <List<Op>>[ops, ops.reversed.toList()]) {
        final device = Receiver();
        await device.receive(order);
        final seen = (await device.env.families.current())!.memberById(dad.id)!;
        expect(seen.role, FamilyRole.adult);
        expect(device.guarded.denied, 0);
      }
    });

    test('a removed member stays removed, even if the add arrives last',
        () async {
      await a.family.removeMember(actorId: headId, targetId: teen.id);
      final ops = await structureOps(a);
      for (final order in <List<Op>>[ops, ops.reversed.toList()]) {
        final device = Receiver();
        await device.receive(order);
        final family = (await device.env.families.current())!;
        expect(family.memberById(teen.id), isNull);
        expect(family.members.length, 3);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
      }
    });

    test('headship handover (projector level) demotes the old head',
        () async {
      await a.family.transferHeadship(
        newHeadId: dad.id,
        oldHeadBecomes: FamilyRole.coHead,
      );
      await b.raw.restore(await structureOps(a));
      final family = (await b.env.families.current())!;
      expect(family.head!.id, dad.id);
      expect(family.memberById(headId)!.role, FamilyRole.coHead);
      expect(family.validate(), isEmpty);
      expect(snap(family), snap(await a.families.current()));
    });

    test('a headship change without an election result is denied',
        () async {
      await a.family.transferHeadship(newHeadId: dad.id);
      await b.receive(await structureOps(a));
      expect(b.guarded.denied, 1);
      expect((await b.env.families.current())!.head!.id, headId);
    });

    test('a rename by the head replicates', () async {
      final id = (await a.families.current())!.id;
      await b.receive(await structureOps(a));
      final rename = fake('family', id, OpKind.set, headId, {'name': 'Patel Parivar'});
      await b.receive([rename]);
      expect((await b.env.families.current())!.name, 'Patel Parivar');
      expect(b.guarded.denied, 0);
    });
  });

  group('robustness', () {
    test('ops from before the family exists wait, they are not lost', () async {
      final ops = await structureOps(a);
      final dadAdd = ops.firstWhere(
          (op) => op.entity == 'member' && op.entityId == dad.id);
      await b.guarded.apply(dadAdd);
      expect(b.guarded.pendingDeferred, 1);
      expect(await b.env.families.current(), isNull);
      await b.receive(ops);
      expect(b.guarded.pendingDeferred, 0);
      expect(snap(await b.env.families.current()),
          snap(await a.families.current()));
    });

    test('a malformed op is skipped, the rest still applies', () async {
      await b.raw.restore(<Op>[
        ...await structureOps(a),
        fake('member', 'broken', OpKind.add, headId, {'id': 'broken'}),
        fake('join', 'jx', OpKind.add, 'jx', {'nonsense': true}),
        fake('family', 'second', OpKind.set, headId, {'name': 'Second'}),
      ]);
      expect(b.raw.ignoredInLastFold, 3);
      expect(snap(await b.env.families.current()),
          snap(await a.families.current()));
    });

    test('a result without a head is not saved', () async {
      await b.raw.restore(await structureOps(a));
      final before = snap(await b.env.families.current());
      await b.raw.apply(fake('member', headId, OpKind.remove, headId, {}));
      expect(b.raw.invalidFolds, 1);
      expect(snap(await b.env.families.current()), before);
    });

    test('a removed person cannot come back through a later add op', () async {
      await a.family.removeMember(actorId: headId, targetId: teen.id);
      await b.receive(await structureOps(a));
      expect((await b.env.families.current())!.memberById(teen.id), isNull);
      // A later (even correctly signed) add for the same id changes nothing.
      final replay = fake(
        'member',
        teen.id,
        OpKind.add,
        headId,
        Member(
          id: teen.id,
          displayName: 'Teen',
          role: FamilyRole.teen,
          joinedAtMs: 9,
        ).toJson(),
        wallMs: 3000000,
      );
      await b.receive([replay]);
      expect((await b.env.families.current())!.memberById(teen.id), isNull);
    });

    test('restore rebuilds the same family as live replication', () async {
      final ops = await structureOps(a);
      await b.raw.restore(ops.reversed);
      expect(snap(await b.env.families.current()),
          snap(await a.families.current()));
      expect(little.role, FamilyRole.littleOne);
    });
  });
}
