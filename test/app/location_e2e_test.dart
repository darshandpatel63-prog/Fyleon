import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/child_profile_service.dart';
import 'package:tuviboo/application/location_service.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/location/location_share.dart';

import '../application/test_env.dart';
import '../support/two_phones.dart';

/// Location consent between two real phones. The location POINTS never travel
/// as ops; only "who may see whose location" does.
void main() {
  test('consent given on one phone is honoured on the other; revoking sticks',
      () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final locationB = LocationService(
      families: p.b.families,
      locations: p.b.locations,
      children: p.b.children,
      emitter: p.stackB.emitter,
      nowMs: () => p.b.now,
    );

    await locationB.grantConsent(
      actorId: dad.id,
      ownerId: dad.id,
      viewerId: momId,
      mode: ShareMode.continuous,
    );
    await p.pull(p.stackB, p.stackA, 'B', 1);
    final granted = await p.a.locations.consents();
    expect(granted.length, 1);
    expect(granted.single.ownerId, dad.id);
    expect(granted.single.viewerId, momId);
    expect(granted.single.isActive(p.a.now), isTrue);

    await locationB.revokeConsent(
      actorId: dad.id,
      ownerId: dad.id,
      viewerId: momId,
    );
    await p.pull(p.stackB, p.stackA, 'B', 1);
    expect((await p.a.locations.consents()).single.isActive(p.a.now), isFalse);
    expect(p.stackA.projector.denied, 0);
  });

  test("Mom's phone cannot open Dad's location to herself", () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();

    // A modified app writes a genuine, signed consent op for someone else's
    // location. Only the owner (or a child's parent) may do that.
    await p.stackA.emitter.emit(
      entity: 'locationConsent',
      entityId: '${dad.id}>$momId',
      kind: OpKind.set,
      authorMemberId: momId,
      payload: <String, Object?>{'mode': 'continuous', 'expiresAt': null},
    );
    await p.pull(p.stackA, p.stackB, 'A', 1);

    expect(p.stackB.projector.denied, 1);
    expect(p.stackB.sync.rejectedOps, 0, reason: 'the signature was genuine');
    expect(await p.b.locations.consents(), isEmpty);
  });

  test("one parent's phone revokes what the other parent's phone granted",
      () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final request = await p.famA.requestToJoin(
      familyId: (await p.a.families.current())!.id,
      displayName: 'Kid',
      requestedRole: FamilyRole.littleOne,
    );
    p.pair(request.id, 'A', p.pubA);
    final kid = await p.famA.approveJoin(requestId: request.id, approverId: momId);
    await ChildProfileService(
      families: p.a.families,
      children: p.a.children,
      emitter: p.stackA.emitter,
    ).setup(
      parentId: momId,
      childId: kid.id,
      extraParentIds: <String>{dad.id},
    );
    LocationService locationOn(Env phone) => LocationService(
          families: phone.families,
          locations: phone.locations,
          children: phone.children,
          emitter: phone == p.a ? p.stackA.emitter : p.stackB.emitter,
          nowMs: () => phone.now,
        );
    // Mom (a parent) lets herself see the kid; that op is written on A.
    await locationOn(p.a).grantConsent(
      actorId: momId,
      ownerId: kid.id,
      viewerId: momId,
      mode: ShareMode.continuous,
    );
    await p.pull(p.stackA, p.stackB, 'A', 4);
    expect((await p.b.locations.consents()).single.isActive(p.b.now), isTrue);

    // Dad (the other parent) takes it back on HIS phone.
    await locationOn(p.b).revokeConsent(
      actorId: dad.id,
      ownerId: kid.id,
      viewerId: momId,
    );
    await p.pull(p.stackB, p.stackA, 'B', 1);
    expect((await p.a.locations.consents()).single.isActive(p.a.now), isFalse);
    expect(p.stackA.projector.denied, 0);
  });
}
