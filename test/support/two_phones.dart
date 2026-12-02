/// Two real signing stacks (Mom's phone A, Dad's phone B) over a fake mesh,
/// for end-to-end tests. Pairing is simulated: both phones are told which key
/// belongs to which member.
library;

import 'dart:typed_data';

import 'package:tuviboo/app/secure_sync_stack.dart';
import 'package:tuviboo/application/chat_poll_projector.dart';
import 'package:tuviboo/application/family_service.dart';
import 'package:tuviboo/application/suvichar_projector.dart';
import 'package:tuviboo/core/contracts/contracts.dart';
import 'package:tuviboo/core/crypto/device_key_directory.dart';
import 'package:tuviboo/core/crypto/package_crypto_service.dart';
import 'package:tuviboo/core/sync/op_projector.dart';
import 'package:tuviboo/domain/family/member.dart';

import '../application/test_env.dart';
import 'fake_mesh.dart';
import 'memory_key_store.dart';

final class TwoPhones {
  TwoPhones._(this.a, this.b, this.stackA, this.stackB, this.famA, this.famB,
      this.pubA, this.pubB);

  final Env a;
  final Env b;
  final SecureSyncStack stackA;
  final SecureSyncStack stackB;
  final FamilyService famA;
  final FamilyService famB;
  final Uint8List pubA;
  final Uint8List pubB;

  static SecureSyncStack _stack(
    PackageCryptoService crypto,
    Env env,
    FakeTransport transport,
    KeyStore keys,
  ) =>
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
        projector: CompositeProjector(<OpProjector>[
          ChatPollProjector(chats: env.chats, polls: env.polls),
          SuvichaarProjector(quotes: env.suvichaars),
        ]),
      );

  static Future<TwoPhones> create() async {
    final crypto = PackageCryptoService();
    final network = FakeMeshNetwork();
    final a = Env(nodeId: 'A');
    final b = Env(nodeId: 'B');
    final stackA = _stack(crypto, a, network.add('A'), MemoryKeyStore());
    final stackB = _stack(crypto, b, network.add('B'), MemoryKeyStore());
    final pubA = await stackA.ensureDeviceKey();
    final pubB = await stackB.ensureDeviceKey();
    stackA.sync.start();
    stackB.sync.start();
    return TwoPhones._(
      a,
      b,
      stackA,
      stackB,
      FamilyService(
        families: a.families,
        joinRequests: a.joins,
        emitter: stackA.emitter,
        nowMs: () => a.now,
      ),
      FamilyService(
        families: b.families,
        joinRequests: b.joins,
        emitter: stackB.emitter,
        nowMs: () => b.now,
      ),
      pubA,
      pubB,
    );
  }

  /// Both phones learn that [key] belongs to [memberId].
  void pair(String memberId, String deviceId, Uint8List key) {
    for (final stack in <SecureSyncStack>[stackA, stackB]) {
      (stack.directory as InMemoryDeviceKeyDirectory)
          .register(memberId: memberId, deviceId: deviceId, publicKey: key);
    }
  }

  Future<void> _waitFor(bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// [to] asks [fromPeer] for what it has, and waits for [expectedNew] ops.
  Future<void> pull(SecureSyncStack from, SecureSyncStack to, String fromPeer,
      int expectedNew) async {
    final before = to.sync.appliedOps;
    await to.sync.syncWith(PeerId(fromPeer));
    await _waitFor(() => to.sync.appliedOps >= before + expectedNew);
  }

  /// Mom founds the family on A; Dad asks on B; Mom approves; both are in.
  Future<({String momId, Member dad})> shareFamilyWithDad() async {
    final family =
        await famA.createFamily(familyName: 'Patel', founderName: 'Mom');
    final momId = family.head!.id;
    pair(momId, 'A', pubA);
    await pull(stackA, stackB, 'A', 2);
    final request =
        await famB.requestToJoin(familyId: family.id, displayName: 'Dad');
    pair(request.id, 'B', pubB);
    await pull(stackB, stackA, 'B', 1);
    final dad = await famA.approveJoin(requestId: request.id, approverId: momId);
    await pull(stackA, stackB, 'A', 2);
    pair(dad.id, 'B', pubB);
    return (momId: momId, dad: dad);
  }
}
