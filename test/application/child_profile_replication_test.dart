import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/application/service_error.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/kids/child_profile.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int day = 24 * 60 * 60 * 1000;

String profileText(ChildProfile? p) => p == null
    ? 'none'
    : '${p.memberId} parents ${(p.parentIds.toList()..sort())} '
        'allow ${(p.contactAllowList.toList()..sort())} '
        'limit ${p.dailyLimitMinutes}';

/// A Little One's settings and the child-safety rules that depend on them.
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

  Op f(String entity, String id, OpKind kind, String author,
          Map<String, Object?> payload,
          {int wall = 3 * day}) =>
      fake(entity, id, kind, author, payload, wallMs: wall);

  group('the profile replicates', () {
    test('setup, allow-list and limit: same profile everywhere, any order',
        () async {
      await a.childSetup.setup(
        parentId: dad.id,
        childId: kid.id,
        allowList: {teen.id},
        dailyLimitMinutes: 45,
      );
      await a.childSetup.updateAllowList(
        parentId: dad.id,
        childId: kid.id,
        allowList: {teen.id, aunt.id},
      );
      await a.childSetup.setDailyLimit(
        parentId: dad.id,
        childId: kid.id,
        minutes: 90,
      );
      final expected = profileText(await a.children.find(kid.id));
      final ops = await replicatedOps(a);
      final orders = <List<Op>>[
        ops,
        ops.reversed.toList(),
        for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
      ];
      for (final order in orders) {
        final device = Receiver();
        await device.receive(order);
        expect(profileText(await device.env.children.find(kid.id)), expected);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
      }
    });

    test('only a parent changes it, and every device agrees on who', () async {
      await a.childSetup.setup(parentId: dad.id, childId: kid.id);
      final base = await replicatedOps(a);
      final ops = <Op>[
        // The aunt is an adult but not a parent: ignored everywhere.
        f('child', kid.id, OpKind.set, aunt.id, {'allow': [aunt.id]}, wall: 3 * day),
        f('child', kid.id, OpKind.set, aunt.id,
            {'parents': [aunt.id], 'allow': <String>[], 'limit': 720},
            wall: 3 * day + 1),
        // Dad adds the aunt as a parent; only AFTER that does her word count.
        f('child', kid.id, OpKind.set, dad.id,
            {'parents': [dad.id, aunt.id], 'allow': <String>[], 'limit': 60},
            wall: 4 * day),
        f('child', kid.id, OpKind.set, aunt.id, {'limit': 30}, wall: 5 * day),
        // The head is an adult but no parent of this child, and comes LAST:
        // ignored everywhere too (no manager override exists yet).
        f('child', kid.id, OpKind.set, headId, {'limit': 10}, wall: 6 * day),
        f('child', kid.id, OpKind.set, headId,
            {'parents': [headId], 'allow': [headId], 'limit': 10},
            wall: 6 * day + 1),
      ];
      for (var seed = 0; seed < 8; seed++) {
        final device = Receiver();
        await device.receive(<Op>[...base, ...ops.toList()..shuffle(Random(seed))]);
        final p = (await device.env.children.find(kid.id))!;
        expect(p.parentIds, <String>{dad.id, aunt.id}, reason: 'seed $seed');
        expect(p.dailyLimitMinutes, 30, reason: 'seed $seed');
        expect(p.contactAllowList, isEmpty, reason: 'seed $seed');
        expect(device.guarded.denied, 0, reason: 'seed $seed');
      }
    });

    test('the service no longer lets any adult take a child over', () async {
      await a.childSetup.setup(parentId: dad.id, childId: kid.id);
      await expectLater(
        a.childSetup.setup(parentId: aunt.id, childId: kid.id),
        failsWith(ServiceError.notAllowed),
      );
      // A current parent may set it up again.
      await a.childSetup.setup(parentId: dad.id, childId: kid.id, dailyLimitMinutes: 20);
      expect((await a.children.find(kid.id))!.dailyLimitMinutes, 20);
    });
  });

  group('the rules for child ops', () {
    late Receiver b;
    setUp(() async {
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> check(Op op, String reason, AuthDecision decision) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      expect(result.decision, decision);
    }

    test('shape and roles', () async {
      const deny = AuthDecision.deny;
      await check(f('child', kid.id, OpKind.set, teen.id, {'limit': 30}),
          'adults_only', deny);
      await check(f('child', teen.id, OpKind.set, dad.id, {'limit': 30}),
          'not_a_little_one', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {'parents': [aunt.id]}),
          'author_not_parent', deny);
      await check(
          f('child', kid.id, OpKind.set, dad.id, {'parents': [dad.id, teen.id]}),
          'bad_parents', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {'allow': [kid.id]}),
          'bad_allow_list', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {'limit': 0}),
          'bad_shape', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {'limit': 721}),
          'bad_shape', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {}), 'bad_shape', deny);
      await check(f('child', kid.id, OpKind.set, dad.id, {'allow': ['ghost']}),
          'member_unknown', AuthDecision.defer);
      expect((await b.authorizer.authorize(
              f('child', kid.id, OpKind.set, dad.id, {'limit': 30})))
          .decision, AuthDecision.allow);
    });
  });

  group('the safety rules that need the profile', () {
    late Receiver b;
    setUp(() async {
      await a.childSetup.setup(
        parentId: dad.id,
        childId: kid.id,
        allowList: {teen.id},
      );
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<String?> reasonOf(Op op) async =>
        (await b.authorizer.authorize(op)).reason;

    test('chat: a Little One only chats with parents and the allow-list',
        () async {
      Op chat(String author, List<String> members) =>
          f('chat', 'c1', OpKind.add, author, {'members': members});
      expect(await reasonOf(chat(aunt.id, [aunt.id, kid.id])),
          'child_contact_not_allowed');
      expect((await b.authorizer.authorize(chat(dad.id, [dad.id, kid.id]))).decision,
          AuthDecision.allow);
      expect((await b.authorizer.authorize(chat(teen.id, [teen.id, kid.id]))).decision,
          AuthDecision.allow);
      // A device that has not heard of the profile yet waits.
      final fresh = Receiver();
      await fresh.receive((await replicatedOps(a))
          .where((op) => op.entity != 'child'));
      final result = await fresh.authorizer
          .authorize(chat(aunt.id, [aunt.id, kid.id]));
      expect(result.reason, 'child_profile_unknown');
      expect(result.decision, AuthDecision.defer);
    });

    test('status: a Little One shows it only to allowed people', () async {
      Op post(List<String> to) => f('status', 's1', OpKind.add, kid.id, {
            'text': 'hi',
            'expiresAt': 3 * day + 3600000,
            'audience': to,
          });
      expect(await reasonOf(post([aunt.id])), 'child_audience_not_allowed');
      expect((await b.authorizer.authorize(post([dad.id, teen.id]))).decision,
          AuthDecision.allow);
    });

    test("birthday: a parent may set the child's, another adult may not",
        () async {
      Map<String, Object?> day9() => {'month': 3, 'day': 9, 'year': 2020};
      expect((await b.authorizer.authorize(
              f('birthday', kid.id, OpKind.set, dad.id, day9())))
          .decision, AuthDecision.allow);
      expect(await reasonOf(f('birthday', kid.id, OpKind.set, aunt.id, day9())),
          'not_allowed');
    });
  });
}
