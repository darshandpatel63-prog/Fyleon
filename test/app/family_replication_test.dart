import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/app/secure_sync_stack.dart';
import 'package:tuviboo/application/child_profile_service.dart';
import 'package:tuviboo/application/election_service.dart';
import 'package:tuviboo/application/family_service.dart';
import 'package:tuviboo/application/shopping_service.dart';
import 'package:tuviboo/core/contracts/contracts.dart';
import 'package:tuviboo/core/crypto/device_key_directory.dart';
import 'package:tuviboo/core/crypto/package_crypto_service.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/sync/op_projector.dart';
import 'package:tuviboo/domain/family/join_request.dart';
import 'package:tuviboo/engines/vote/head_engine.dart';
import 'package:tuviboo/domain/family/role.dart';

import '../application/test_env.dart';
import '../support/family_replication.dart';
import '../support/fake_mesh.dart';
import '../support/memory_key_store.dart';

/// End to end, two real signing stacks over a fake mesh: a device with NO
/// family learns it from the founder, joins it, and a forged role change by a
/// member is signed correctly but still refused by the receive-side rules.
void main() {
  late PackageCryptoService crypto;
  late FakeMeshNetwork network;
  late Env a;
  late Env b;
  late SecureSyncStack stackA;
  late SecureSyncStack stackB;
  late FamilyService famA;
  late FamilyService famB;
  late Uint8List pubA;
  late Uint8List pubB;

  Future<void> waitFor(bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  SecureSyncStack stackFor(Env env, FakeTransport transport, KeyStore keys) =>
      SecureSyncStack.create(
        familyId: 'FAM1',
        clock: env.clock,
        opStore: env.ops,
        transport: transport,
        crypto: crypto,
        keyStore: keys,
        directory: InMemoryDeviceKeyDirectory(),
        families: env.families,
        joinRequests: env.joins,
        elections: env.elections,
        proposals: env.proposals,
        tasks: env.tasks,
        shopping: env.shoppingItems,
        statuses: env.statuses,
        events: env.eventItems,
        birthdays: env.birthdayItems,
        children: env.children,
        locations: env.locations,
        files: env.files,
        bridges: env.bridges,
        chats: env.chats,
        polls: env.polls,
        quotes: env.suvichaars,
        projector: const NoopProjector(),
      );

  /// Pairing, simulated: both devices learn that [key] belongs to [memberId].
  void pair(String memberId, String deviceId, Uint8List key) {
    for (final stack in <SecureSyncStack>[stackA, stackB]) {
      (stack.directory as InMemoryDeviceKeyDirectory)
          .register(memberId: memberId, deviceId: deviceId, publicKey: key);
    }
  }

  Future<void> pull(SecureSyncStack from, SecureSyncStack to, String fromPeer,
      int expectedNew) async {
    final before = to.sync.appliedOps;
    await to.sync.syncWith(PeerId(fromPeer));
    await waitFor(() => to.sync.appliedOps >= before + expectedNew);
  }

  setUp(() async {
    crypto = PackageCryptoService();
    network = FakeMeshNetwork();
    a = Env(nodeId: 'A');
    b = Env(nodeId: 'B');
    stackA = stackFor(a, network.add('A'), MemoryKeyStore());
    stackB = stackFor(b, network.add('B'), MemoryKeyStore());
    pubA = await stackA.ensureDeviceKey();
    pubB = await stackB.ensureDeviceKey();
    famA = FamilyService(
      families: a.families,
      joinRequests: a.joins,
      emitter: stackA.emitter,
      nowMs: () => a.now,
    );
    famB = FamilyService(
      families: b.families,
      joinRequests: b.joins,
      emitter: stackB.emitter,
      nowMs: () => b.now,
    );
    stackA.sync.start();
    stackB.sync.start();
  });

  test('a device with no family learns it from the founder', () async {
    final family =
        await famA.createFamily(familyName: 'Patel', founderName: 'Mom');
    pair(family.head!.id, 'A', pubA);
    expect(await b.families.current(), isNull);

    await pull(stackA, stackB, 'A', 2);

    expect(snap(await b.families.current()), snap(family));
    expect(stackB.sync.rejectedOps, 0);
    expect(stackB.projector.denied, 0);
    expect(stackB.projector.pendingDeferred, 0);
  });

  group('after the family is shared', () {
    late String momId;
    late JoinRequest request;

    setUp(() async {
      final family =
          await famA.createFamily(familyName: 'Patel', founderName: 'Mom');
      momId = family.head!.id;
      pair(momId, 'A', pubA);
      await pull(stackA, stackB, 'A', 2);

      // The new person asks on THEIR device; the request is signed by it.
      request = await famB.requestToJoin(
        familyId: family.id,
        displayName: 'Dad',
      );
      pair(request.id, 'B', pubB);
      await pull(stackB, stackA, 'B', 1);
    });

    test('the request reaches the approver, the approval reaches the asker',
        () async {
      final pending = await a.joins.pending();
      expect(pending.map((r) => r.displayName).toList(), <String>['Dad']);

      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);

      expect(snap(await b.families.current()), snap(await a.families.current()));
      expect((await b.families.current())!.memberById(dad.id), isNotNull);
      expect((await b.joins.find(request.id))!.status, JoinStatus.approved);
      expect(await b.joins.pending(), isEmpty);
      expect(stackA.projector.denied, 0);
      expect(stackB.projector.denied, 0);
      expect(stackB.sync.rejectedOps, 0);
    });

    test('an approval written by the OTHER adult reaches the founder',
        () async {
      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);
      pair(dad.id, 'B', pubB);

      // A relative asks (from some device); Dad's phone approves.
      final relative = await famA.requestToJoin(
        familyId: (await a.families.current())!.id,
        displayName: 'Uncle',
      );
      pair(relative.id, 'A', pubA);
      await pull(stackA, stackB, 'A', 1);
      final uncle = await famB.approveJoin(
        requestId: relative.id,
        approverId: dad.id,
      );
      await pull(stackB, stackA, 'B', 2);

      // The founder's device must merge Dad's op with its OWN earlier ops.
      final onA = (await a.families.current())!;
      expect(onA.memberById(uncle.id), isNotNull);
      expect(onA.members.length, 3);
      expect(snap(await b.families.current()), snap(onA));
      expect((await a.joins.find(relative.id))!.status, JoinStatus.approved);
      expect(stackA.projector.denied, 0);
    });

    test('an election between two phones moves the headship on both',
        () async {
      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);
      pair(dad.id, 'B', pubB);
      const hour = 60 * 60 * 1000;
      final electionA = ElectionService(
        families: a.families,
        elections: a.elections,
        familyService: famA,
        emitter: stackA.emitter,
        nowMs: () => a.now,
      );
      final electionB = ElectionService(
        families: b.families,
        elections: b.elections,
        familyService: famB,
        emitter: stackB.emitter,
        nowMs: () => b.now,
      );

      final e = await electionA.startElection(
        starterId: momId,
        mode: ElectionMode.unanimousConsent,
        candidateIds: <String>[dad.id],
        closesAtMs: a.now + hour,
      );
      await pull(stackA, stackB, 'A', 1);
      await electionB.castVote(
        electionId: e.id,
        voterId: dad.id,
        optionId: HeadElectionEngine.approveOption,
      );
      await electionA.castVote(
        electionId: e.id,
        voterId: momId,
        optionId: HeadElectionEngine.approveOption,
      );
      await pull(stackB, stackA, 'B', 1);
      await pull(stackA, stackB, 'A', 1);

      // Time passes on both phones; Mom's phone writes the result.
      a.now += 2 * hour;
      b.now += 2 * hour;
      await electionA.finalize(e.id, actorId: momId);
      await pull(stackA, stackB, 'A', 2);

      final onB = (await b.families.current())!;
      expect(onB.head!.id, dad.id);
      expect(onB.memberById(momId)!.role, FamilyRole.adult);
      expect(snap(onB), snap(await a.families.current()));
      expect((await b.elections.find(e.id))!.finished, isTrue);
      expect(stackA.projector.denied, 0);
      expect(stackB.projector.denied, 0);
      expect(stackB.sync.rejectedOps, 0);
    });

    test('a shopping tick on one phone reaches the other', () async {
      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);
      pair(dad.id, 'B', pubB);
      final shopA = ShoppingService(
        families: a.families,
        items: a.shoppingItems,
        emitter: stackA.emitter,
        nowMs: () => a.now,
      );
      final shopB = ShoppingService(
        families: b.families,
        items: b.shoppingItems,
        emitter: stackB.emitter,
        nowMs: () => b.now,
      );

      final milk = await shopA.add(actorId: momId, title: 'Milk');
      await pull(stackA, stackB, 'A', 1);
      expect((await b.shoppingItems.find(milk.id))!.title, 'Milk');

      // Dad ticks it on HIS phone; Mom's phone must merge that tick with
      // its OWN earlier "add".
      await shopB.toggleDone(actorId: dad.id, id: milk.id);
      await pull(stackB, stackA, 'B', 1);
      final onA = (await a.shoppingItems.find(milk.id))!;
      expect(onA.isDone, isTrue);
      expect(onA.doneBy, dad.id);
      expect(stackA.projector.denied, 0);
    });

    test("a parent on the other phone changes a child's allow-list", () async {
      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);
      pair(dad.id, 'B', pubB);
      final kidRequest = await famA.requestToJoin(
        familyId: (await a.families.current())!.id,
        displayName: 'Kid',
        requestedRole: FamilyRole.littleOne,
      );
      pair(kidRequest.id, 'A', pubA);
      final kid = await famA.approveJoin(
        requestId: kidRequest.id,
        approverId: momId,
      );
      final childA = ChildProfileService(
        families: a.families,
        children: a.children,
        emitter: stackA.emitter,
      );
      final childB = ChildProfileService(
        families: b.families,
        children: b.children,
        emitter: stackB.emitter,
      );
      await childA.setup(
        parentId: momId,
        childId: kid.id,
        extraParentIds: <String>{dad.id},
      );
      await pull(stackA, stackB, 'A', 4);
      expect((await b.children.find(kid.id))!.parentIds, <String>{momId, dad.id});

      // Dad changes it on HIS phone; Mom's phone merges it with her own setup.
      await childB.updateAllowList(
        parentId: dad.id,
        childId: kid.id,
        allowList: <String>{momId},
      );
      await pull(stackB, stackA, 'B', 1);
      final onA = (await a.children.find(kid.id))!;
      expect(onA.contactAllowList, <String>{momId});
      expect(onA.parentIds, <String>{momId, dad.id});
      expect(stackA.projector.denied, 0);
    });

    test('a signed but forbidden role change is refused and changes nothing',
        () async {
      final dad = await famA.approveJoin(
        requestId: request.id,
        approverId: momId,
      );
      await pull(stackA, stackB, 'A', 2);
      pair(dad.id, 'B', pubB); // Dad's phone is now paired under his member id
      final before = snap(await a.families.current());

      // A modified app on Dad's phone makes himself co-head. The signature is
      // genuine (his own key), so only the role rules can stop it.
      await stackB.emitter.emit(
        entity: 'member',
        entityId: dad.id,
        kind: OpKind.set,
        authorMemberId: dad.id,
        payload: <String, Object?>{'role': FamilyRole.coHead.name},
      );
      await pull(stackB, stackA, 'B', 1);

      expect(stackA.projector.denied, 1);
      expect(stackA.sync.rejectedOps, 0, reason: 'signature itself was fine');
      expect(snap(await a.families.current()), before);
      expect(
        (await a.families.current())!.memberById(dad.id)!.role,
        FamilyRole.adult,
      );
    });
  });
}
