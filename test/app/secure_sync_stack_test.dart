import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/app/secure_sync_stack.dart';
import 'package:tuviboo/application/chat_poll_projector.dart';
import 'package:tuviboo/application/chat_service.dart';
import 'package:tuviboo/application/suvichar_projector.dart';
import 'package:tuviboo/core/contracts/contracts.dart';
import 'package:tuviboo/core/crypto/crypto_errors.dart';
import 'package:tuviboo/core/crypto/device_key_directory.dart';
import 'package:tuviboo/core/crypto/op_signing.dart';
import 'package:tuviboo/core/crypto/package_crypto_service.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/sync/op_projector.dart';
import 'package:tuviboo/data/in_memory/in_memory_op_store.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';

import '../application/test_env.dart';
import '../support/fake_mesh.dart';
import '../support/memory_key_store.dart';

/// End to end: signing (T-26) + role checks (T-30) + sync, two devices.
/// Device A is Dad's, device B is Teen's.
void main() {
  late PackageCryptoService crypto;
  late FakeMeshNetwork network;
  late Env a;
  late Env b;
  late Member dad;
  late Member teen;
  late SecureSyncStack stackA;
  late SecureSyncStack stackB;
  late ChatService chatA;
  late ChatService chatB;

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
        projector: CompositeProjector(<OpProjector>[
          ChatPollProjector(chats: env.chats, polls: env.polls),
          SuvichaarProjector(quotes: env.suvichaars),
        ]),
      );

  setUp(() async {
    crypto = PackageCryptoService();
    network = FakeMeshNetwork();
    a = Env(nodeId: 'A');
    b = Env(nodeId: 'B');
    final headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
    await b.families.save((await a.families.current())!);

    stackA = stackFor(a, network.add('A'), MemoryKeyStore());
    stackB = stackFor(b, network.add('B'), MemoryKeyStore());

    // Pairing, simulated: each device learns the other's public key.
    final pubA = await stackA.ensureDeviceKey();
    final pubB = await stackB.ensureDeviceKey();
    for (final stack in <SecureSyncStack>[stackA, stackB]) {
      (stack.directory as InMemoryDeviceKeyDirectory)
        ..register(memberId: dad.id, deviceId: 'A', publicKey: pubA)
        ..register(memberId: teen.id, deviceId: 'B', publicKey: pubB);
    }
    stackA.sync.start();
    stackB.sync.start();

    chatA = ChatService(
      families: a.families,
      chats: a.chats,
      children: a.children,
      emitter: stackA.emitter,
    );
    chatB = ChatService(
      families: b.families,
      chats: b.chats,
      children: b.children,
      emitter: stackB.emitter,
    );
  });

  test('a signed message travels A to B and back, nothing denied', () async {
    // Family-setup ops were written before any signer existed (test setup):
    // they are unsigned, so B must refuse exactly those.
    final setupOps = (await a.ops.opsAfter(await b.ops.versionVector())).length;
    final chat =
        await chatA.createChat(creatorId: dad.id, memberIds: <String>{teen.id});
    await chatA.sendMessage(chatId: chat.id, senderId: dad.id, text: 'hello');
    await stackB.sync.syncWith(const PeerId('A'));
    await waitFor(() => stackB.sync.appliedOps >= 2);
    await waitFor(() => stackB.sync.rejectedOps >= setupOps);

    final onB = await b.chats.messages(chat.id);
    expect(onB.map((m) => m.text).toList(), <String>['hello']);
    expect(stackB.sync.rejectedOps, setupOps);
    expect(stackB.projector.denied, 0);
    final stored = await b.ops.opsAfter(await InMemoryOpStore().versionVector());
    expect(stored, isNotEmpty);
    expect(stored.every((op) => op.signature.isNotEmpty), isTrue);

    await chatB.sendMessage(chatId: chat.id, senderId: teen.id, text: 'hi dad');
    await stackA.sync.syncWith(const PeerId('B'));
    await waitFor(() => stackA.sync.appliedOps >= 1);
    final onA = await a.chats.messages(chat.id);
    expect(
      onA.map((m) => m.text).toList(),
      containsAll(<String>['hello', 'hi dad']),
    );
    expect(stackA.projector.denied, 0);
  });

  test('unsigned ops are rejected at the door (T-26)', () async {
    // Everything A wrote so far (family setup + this op) bypassed the signer.
    await a.emitter.emit(
      entity: 'suvichar',
      entityId: 'q1',
      kind: OpKind.add,
      authorMemberId: dad.id,
    );
    final unsigned = (await a.ops.opsAfter(await b.ops.versionVector())).length;
    expect(unsigned, greaterThan(1));
    await stackB.sync.syncWith(const PeerId('A'));
    await waitFor(() => stackB.sync.rejectedOps >= unsigned);
    expect(stackB.sync.rejectedOps, unsigned);
    expect(stackB.sync.appliedOps, 0);
    expect(
      await b.ops.opsAfter(await InMemoryOpStore().versionVector()),
      isEmpty,
    );
  });

  test('a correctly signed but unauthorized op changes nothing (T-30)',
      () async {
    final chat =
        await chatA.createChat(creatorId: dad.id, memberIds: <String>{teen.id});
    await stackB.sync.syncWith(const PeerId('A'));
    await waitFor(() => stackB.sync.appliedOps >= 1);

    // Teen's device signs a message that claims to come from Dad.
    final spoof = await stackB.signer.sign(Op(
      stamp: b.clock.send(),
      entity: 'message',
      entityId: 'm-spoof',
      kind: OpKind.append,
      authorMemberId: teen.id,
      payload: <String, Object?>{
        'id': 'm-spoof',
        'chat': chat.id,
        'sender': dad.id,
        'kind': 'text',
        'text': 'send money',
      },
    ));
    await b.ops.append(spoof);

    await stackA.sync.syncWith(const PeerId('B'));
    await waitFor(() => stackA.projector.denied >= 1);

    expect(stackA.sync.rejectedOps, 0); // the signature was fine
    expect(stackA.projector.denied, 1); // the rules said no
    expect(await a.chats.findMessage('m-spoof'), isNull);
  });

  group('device key', () {
    test('is created once and returned again unchanged', () async {
      final first = await stackA.ensureDeviceKey();
      final second = await stackA.ensureDeviceKey();
      expect(first, hasLength(32));
      expect(second, first);
    });

    test('a half-present key pair is an error, never a silent new key',
        () async {
      final keys = MemoryKeyStore();
      await keys.write(defaultSigningKeyAlias, Uint8List(32));
      final broken = stackFor(a, network.add('C'), keys);
      await expectLater(
        broken.ensureDeviceKey(),
        throwsA(isA<CryptoException>()),
      );
    });
  });
}
