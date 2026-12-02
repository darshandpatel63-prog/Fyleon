import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/location/location_share.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int hour = 60 * 60 * 1000;
const int day = 24 * hour;

Future<String> consentsText(Env env) async {
  final lines = <String>[
    for (final c in await env.locations.consents())
      '${c.ownerId}>${c.viewerId} ${c.mode.name} from ${c.grantedAtMs} '
          'to ${c.expiresAtMs} revoked ${c.revokedAtMs}',
  ]..sort();
  return lines.join('\n');
}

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
  });

  Op f(String owner, String viewer, OpKind kind, String author,
          {Map<String, Object?>? payload, int wall = 3 * day}) =>
      fake('locationConsent', '$owner>$viewer', kind, author,
          payload ?? <String, Object?>{}, wallMs: wall);

  Map<String, Object?> grant(String mode, {int? expires}) =>
      <String, Object?>{'mode': mode, 'expiresAt': expires};

  group('consent replicates', () {
    test('grants, revokes and re-grants: same answer everywhere, any order',
        () async {
      await a.childSetup.setup(parentId: dad.id, childId: kid.id);
      Future<void> grantTo(String owner, String viewer, {String? by}) =>
          a.location.grantConsent(
            actorId: by ?? owner,
            ownerId: owner,
            viewerId: viewer,
            mode: ShareMode.continuous,
          );
      await grantTo(dad.id, headId);
      await a.location.revokeConsent(
          actorId: dad.id, ownerId: dad.id, viewerId: headId);
      await grantTo(dad.id, headId); // Dad changes his mind again
      await grantTo(aunt.id, dad.id);
      await a.location.revokeConsent(
          actorId: aunt.id, ownerId: aunt.id, viewerId: dad.id);
      await a.location.grantConsent(
        actorId: teen.id,
        ownerId: teen.id,
        viewerId: dad.id,
        mode: ShareMode.temporary,
        durationMs: hour,
      );
      await grantTo(kid.id, dad.id, by: dad.id); // a parent decides for the kid

      final expected = await consentsText(a);
      final ops = await replicatedOps(a);
      final orders = <List<Op>>[
        ops,
        ops.reversed.toList(),
        for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
      ];
      for (final order in orders) {
        final device = Receiver();
        await device.receive(order);
        expect(await consentsText(device.env), expected);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
      }
    });

    test('an OLD grant that arrives late never undoes a newer revoke',
        () async {
      final b = Receiver();
      await b.receive(await replicatedOps(a));
      final oldGrant = f(dad.id, headId, OpKind.set, dad.id,
          payload: grant('continuous'), wall: 3 * day);
      final revoke = f(dad.id, headId, OpKind.remove, dad.id, wall: 4 * day);
      for (final order in <List<Op>>[
        [oldGrant, revoke],
        [revoke, oldGrant],
      ]) {
        final device = Receiver();
        await device.receive(await replicatedOps(a));
        await device.receive(order);
        final c = (await device.env.locations.consents()).single;
        expect(c.isActive(5 * day), isFalse);
        expect(device.guarded.denied, 0);
      }
      expect(b.guarded.denied, 0);
    });

    test('a newer grant after a revoke opens it again', () async {
      final device = Receiver();
      await device.receive(await replicatedOps(a));
      await device.receive([
        f(dad.id, headId, OpKind.remove, dad.id, wall: 4 * day),
        f(dad.id, headId, OpKind.set, dad.id,
            payload: grant('continuous'), wall: 5 * day),
        f(dad.id, headId, OpKind.set, dad.id,
            payload: grant('continuous'), wall: 3 * day),
      ]);
      expect((await device.env.locations.consents()).single.isActive(6 * day),
          isTrue);
    });
  });

  group('who may speak for a location', () {
    late Receiver b;
    setUp(() async {
      await a.childSetup.setup(parentId: dad.id, childId: kid.id);
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> check(Op op, String reason, AuthDecision decision) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      expect(result.decision, decision);
    }

    test('only the owner, or a parent of a Little One', () async {
      const deny = AuthDecision.deny;
      await check(f(dad.id, aunt.id, OpKind.set, aunt.id,
              payload: grant('continuous')),
          'not_the_owner', deny);
      await check(f(dad.id, aunt.id, OpKind.remove, aunt.id), 'not_the_owner',
          deny);
      await check(f(kid.id, aunt.id, OpKind.set, aunt.id,
              payload: grant('continuous')),
          'not_the_owner', deny);
      await check(f(teen.id, aunt.id, OpKind.set, dad.id,
              payload: grant('continuous')),
          'child_profile_unknown', AuthDecision.defer);
      for (final ok in <Op>[
        f(dad.id, aunt.id, OpKind.set, dad.id, payload: grant('continuous')),
        f(teen.id, aunt.id, OpKind.set, teen.id, payload: grant('continuous')),
        f(kid.id, aunt.id, OpKind.set, dad.id, payload: grant('continuous')),
        f(kid.id, aunt.id, OpKind.remove, dad.id),
      ]) {
        expect((await b.authorizer.authorize(ok)).decision, AuthDecision.allow);
      }
    });

    test('shape: not yourself, a real mode, a temporary share must end',
        () async {
      const deny = AuthDecision.deny;
      await check(f(dad.id, dad.id, OpKind.set, dad.id,
              payload: grant('continuous')),
          'bad_shape', deny);
      await check(f(dad.id, aunt.id, OpKind.set, dad.id, payload: grant('always')),
          'bad_shape', deny);
      await check(f(dad.id, aunt.id, OpKind.set, dad.id,
              payload: grant('temporary')),
          'bad_shape', deny);
      await check(f(dad.id, aunt.id, OpKind.set, dad.id,
              payload: grant('temporary', expires: 2 * day)),
          'bad_shape', deny);
      await check(f(dad.id, 'ghost', OpKind.set, dad.id,
              payload: grant('continuous')),
          'member_unknown', AuthDecision.defer);
      expect(
          (await b.authorizer.authorize(f(dad.id, aunt.id, OpKind.set, dad.id,
                  payload: grant('temporary', expires: 4 * day))))
              .decision,
          AuthDecision.allow);
    });
  });
}
