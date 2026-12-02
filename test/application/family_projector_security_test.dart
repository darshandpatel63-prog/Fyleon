import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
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
  late Receiver b;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
    b = Receiver();
  });

  group('bad ops from peers', () {
    setUp(() async {
      await b.receive(await structureOps(a));
    });

    Future<void> expectDenied(Op op, String reason) async {
      final before = snap(await b.env.families.current());
      final result = await b.authorizer.authorize(op);
      expect(result.decision, AuthDecision.deny, reason: result.reason);
      expect(result.reason, reason);
      await b.guarded.apply(op);
      expect(snap(await b.env.families.current()), before);
    }

    Map<String, Object?> memberJson(String id, FamilyRole role,
            {String name = 'New'}) =>
        Member(id: id, displayName: name, role: role, joinedAtMs: 5).toJson();

    test('a second founder cannot take over', () async {
      await expectDenied(
        fake('member', 'evil', OpKind.add, 'evil',
            memberJson('evil', FamilyRole.head)),
        'head_by_election',
      );
    });

    test('only managers change roles or remove people', () async {
      await expectDenied(
        fake('member', teen.id, OpKind.set, teen.id,
            {'role': FamilyRole.coHead.name}),
        'managers_only',
      );
      await expectDenied(
        fake('member', dad.id, OpKind.remove, teen.id, {}),
        'managers_only',
      );
      await expectDenied(
        fake('member', headId, OpKind.remove, dad.id, {}),
        'managers_only',
      );
    });

    test('nobody can make themselves head', () async {
      await expectDenied(
        fake('member', teen.id, OpKind.set, teen.id,
            {'role': FamilyRole.head.name}),
        'headship_needs_election',
      );
    });

    test('a coHead is touched by the head only; the head cannot be removed',
        () async {
      await a.family
          .changeRole(actorId: headId, targetId: dad.id, newRole: FamilyRole.coHead);
      await b.receive(await structureOps(a));
      await expectDenied(
        fake('member', teen.id, OpKind.set, dad.id,
            {'role': FamilyRole.coHead.name}),
        'head_only',
      );
      await expectDenied(
        fake('member', headId, OpKind.remove, dad.id, {}),
        'cannot_remove',
      );
    });

    test('children cannot add members; adults cannot add a coHead', () async {
      await expectDenied(
        fake('member', 'k1', OpKind.add, teen.id,
            memberJson('k1', FamilyRole.adult)),
        'adults_only',
      );
      await expectDenied(
        fake('member', 'c1', OpKind.add, dad.id,
            memberJson('c1', FamilyRole.coHead)),
        'managers_only',
      );
      final ok = fake('member', 'a1', OpKind.add, dad.id,
          memberJson('a1', FamilyRole.adult));
      expect((await b.authorizer.authorize(ok)).decision, AuthDecision.allow);
    });

    test('the head must hand over before leaving', () async {
      await expectDenied(
        fake('member', headId, OpKind.remove, headId, {}),
        'hand_over_first',
      );
      final leave = fake('member', teen.id, OpKind.remove, teen.id, {});
      expect((await b.authorizer.authorize(leave)).decision, AuthDecision.allow);
    });

    test('join requests: honest author, own family, never head', () async {
      final id = (await b.env.families.current())!.id;
      Map<String, Object?> request(String rid,
              {String family = '', FamilyRole role = FamilyRole.adult}) =>
          JoinRequest(
            id: rid,
            familyId: family.isEmpty ? id : family,
            displayName: 'Guest',
            requestedAtMs: 7,
            requestedRole: role,
          ).toJson();
      await expectDenied(
        fake('join', 'j1', OpKind.add, 'someone-else', request('j1')),
        'author_mismatch',
      );
      await expectDenied(
        fake('join', 'j2', OpKind.add, 'j2', request('j2', family: 'other')),
        'other_family',
      );
      await expectDenied(
        fake('join', 'j3', OpKind.add, 'j3',
            request('j3', role: FamilyRole.head)),
        'bad_shape',
      );
      final fine = fake('join', 'j4', OpKind.add, 'j4', request('j4'));
      expect((await b.authorizer.authorize(fine)).decision, AuthDecision.allow);
      await b.guarded.apply(fine);
      expect((await b.env.joins.find('j4'))!.isPending, isTrue);
      await expectDenied(
        fake('join', 'j4', OpKind.set, teen.id, {'status': 'approved'}),
        'adults_only',
      );
    });

    test('a rename by a non-manager is denied', () async {
      final id = (await b.env.families.current())!.id;
      await expectDenied(
        fake('family', id, OpKind.set, teen.id, {'name': 'Mine now'}),
        'managers_only',
      );
      await expectDenied(
        fake('family', 'other', OpKind.set, headId, {'name': 'Other'}),
        'other_family',
      );
    });
  });
}
