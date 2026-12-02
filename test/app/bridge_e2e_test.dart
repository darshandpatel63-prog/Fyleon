import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/bridge_service.dart';
import 'package:tuviboo/core/sync/op.dart';

import '../application/test_env.dart';
import '../support/two_phones.dart';

/// The Family Bridge between Mom's and Dad's phones (one family).
void main() {
  test("Dad joins the bridge on his phone; Mom's phone merges it with her own "
      'proposal', () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    BridgeService serviceOn(Env phone) => BridgeService(
          families: phone.families,
          bridges: phone.bridges,
          children: phone.children,
          emitter: phone == p.a ? p.stackA.emitter : p.stackB.emitter,
          nowMs: () => phone.now,
        );

    final link = await serviceOn(p.a)
        .propose(actorId: momId, remoteFamilyLabel: 'Sharma #4821');
    await p.pull(p.stackA, p.stackB, 'A', 1);
    final onB = (await p.b.bridges.find(link.id))!;
    expect(onB.remoteFamilyLabel, 'Sharma #4821');
    expect(onB.localApproved, isTrue);

    // Dad (an adult) adds HIMSELF on his phone.
    await serviceOn(p.b).addParticipant(
      actorId: dad.id,
      bridgeId: link.id,
      memberId: dad.id,
    );
    await p.pull(p.stackB, p.stackA, 'B', 1);

    final onA = (await p.a.bridges.find(link.id))!;
    expect(onA.participantIds, <String>{dad.id});
    expect(onA.remoteFamilyLabel, 'Sharma #4821');
    expect(onA.localApproved, isTrue);
    expect(p.stackA.projector.denied, 0);
  });

  test('a member who is not a manager cannot approve or leave for the family',
      () async {
    final p = await TwoPhones.create();
    final (:momId, :dad) = await p.shareFamilyWithDad();
    final bridgeA = BridgeService(
      families: p.a.families,
      bridges: p.a.bridges,
      children: p.a.children,
      emitter: p.stackA.emitter,
      nowMs: () => p.a.now,
    );
    final link =
        await bridgeA.propose(actorId: momId, remoteFamilyLabel: 'Sharma #1');
    await p.pull(p.stackA, p.stackB, 'A', 1);

    // A modified app on Dad's phone writes a genuine, signed "we leave".
    await p.stackB.emitter.emit(
      entity: 'bridgeApproval',
      entityId: link.id,
      kind: OpKind.set,
      authorMemberId: dad.id,
      payload: <String, Object?>{'left': true},
    );
    await p.pull(p.stackB, p.stackA, 'B', 1);
    expect(p.stackA.projector.denied, 1);
    expect((await p.a.bridges.find(link.id))!.leftAtMs, isNull);
  });
}
