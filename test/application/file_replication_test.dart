import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/file_projector.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/chat/message.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/files/shared_file.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int day = 24 * 60 * 60 * 1000;
final String hash = 'a' * 64;

Future<String> filesText(Env env, Iterable<String> chatIds) async {
  final lines = <String>[
    for (final id in chatIds)
      for (final f in await env.files.filesOfChat(id))
        '${f.id} ${f.chatId} ${f.senderId} ${f.name} ${f.sizeBytes} '
            '${f.sha256Hex} ${f.chunkSize} ${f.createdAtMs}',
  ]..sort();
  return lines.join('\n');
}

void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member aunt;
  late Member kid;
  late String groupId;
  late String kidChatId;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    aunt = await a.addMember('Aunt', FamilyRole.adult, headId);
    kid = await a.addMember('Kid', FamilyRole.littleOne, headId);
    await a.childSetup.setup(parentId: dad.id, childId: kid.id);
    groupId = (await a.chat.createChat(
      creatorId: dad.id,
      memberIds: {headId, aunt.id},
      title: 'Home',
    ))
        .id;
    kidChatId = (await a.chat.createChat(
      creatorId: dad.id,
      memberIds: {kid.id},
    ))
        .id;
  });

  Map<String, Object?> payload(String id, String chat, String sender,
          {String name = 'Report.pdf',
          int size = 2048,
          String? sha,
          int chunk = 262144,
          int? at}) =>
      SharedFile(
        id: id,
        chatId: chat,
        senderId: sender,
        name: name,
        sizeBytes: size,
        sha256Hex: sha ?? hash,
        chunkSize: chunk,
        createdAtMs: at ?? 3 * day,
      ).toJson();

  Op announce(String id, String author, Map<String, Object?> p, {int wall = 3 * day}) =>
      fake('file', id, OpKind.add, author, p, wallMs: wall);

  test('announcements replicate with their message, in any order', () async {
    await a.fileShare.announceFile(
      chatId: groupId,
      senderId: dad.id,
      name: 'Report.pdf',
      sizeBytes: 5 * 1024 * 1024,
      sha256Hex: hash,
    );
    await a.fileShare.announceFile(
      chatId: kidChatId,
      senderId: dad.id,
      name: 'Birthday.jpg',
      sizeBytes: 900000,
      sha256Hex: 'b' * 64,
    );
    final expected = await filesText(a, [groupId, kidChatId]);
    expect(expected.split('\n').length, 2);
    final ops = await replicatedOps(a);
    final orders = <List<Op>>[
      ops,
      ops.reversed.toList(),
      for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
    ];
    for (final order in orders) {
      final device = Receiver();
      await device.receive(order);
      expect(await filesText(device.env, [groupId, kidChatId]), expected);
      expect(device.guarded.denied, 0);
      expect(device.guarded.pendingDeferred, 0);
    }
  });

  test('two descriptions for one id: the earliest wins, in any order',
      () async {
    final real = announce(
        'f1', dad.id, payload('f1', groupId, dad.id, name: 'real.pdf'),
        wall: 3 * day);
    final other = announce(
        'f1', aunt.id, payload('f1', groupId, aunt.id, name: 'fake.pdf'),
        wall: 4 * day);
    expect(reduceFile('f1', [real, other])!.name, 'real.pdf');
    expect(reduceFile('f1', [other, real])!.name, 'real.pdf');
    for (final order in <List<Op>>[
      [real, other],
      [other, real],
    ]) {
      final env = Env(nodeId: 'B');
      final projector = FileProjector(files: env.files);
      for (final op in order) {
        await projector.apply(op);
      }
      expect((await env.files.findFile('f1'))!.name, 'real.pdf');
    }
  });

  group('what a modified app cannot send', () {
    late Receiver b;
    setUp(() async {
      // A message from Dad that points at the file ids used below.
      for (final id in <String>['ok1', 'ok2', 'ok3', 'ok4', 'ok5']) {
        await a.chat.sendMessage(
          chatId: groupId,
          senderId: dad.id,
          text: id,
          kind: MessageKind.file,
        );
      }
      await a.chat.sendMessage(
        chatId: kidChatId,
        senderId: dad.id,
        text: 'kid1',
        kind: MessageKind.file,
      );
      await a.chat.sendMessage(
        chatId: kidChatId,
        senderId: dad.id,
        text: 'kid2',
        kind: MessageKind.file,
      );
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> check(Op op, String reason, AuthDecision decision) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      expect(result.decision, decision);
    }

    test('shape, sender, name', () async {
      const deny = AuthDecision.deny;
      await check(announce('ok1', dad.id, payload('ok1', groupId, dad.id, size: 0)),
          'bad_shape', deny);
      await check(
          announce('ok1', dad.id,
              payload('ok1', groupId, dad.id, size: FileRules.maxFileBytes + 1)),
          'bad_shape', deny);
      await check(announce('ok1', dad.id, payload('ok1', groupId, dad.id, sha: 'xyz')),
          'bad_shape', deny);
      await check(
          announce('ok1', dad.id, payload('ok1', groupId, dad.id, chunk: 5 * 1024 * 1024)),
          'bad_shape', deny);
      await check(announce('ok1', dad.id, payload('ok1', groupId, dad.id, at: 9 * day)),
          'bad_shape', deny);
      await check(announce('ok1', dad.id, payload('other', groupId, dad.id)),
          'bad_shape', deny);
      await check(announce('ok1', aunt.id, payload('ok1', groupId, dad.id)),
          'sender_mismatch', deny);
      await check(
          announce('ok1', dad.id, payload('ok1', groupId, dad.id, name: '../x/evil.pdf')),
          'unsafe_name', deny);
    });

    test('chat and message must exist and belong to the sender', () async {
      await check(announce('ok2', dad.id, payload('ok2', 'no-chat', dad.id)),
          'chat_unknown', AuthDecision.defer);
      await check(announce('nomsg', dad.id, payload('nomsg', groupId, dad.id)),
          'message_unknown', AuthDecision.defer);
      // Aunt cannot hang her file on Dad's message.
      await check(announce('ok3', aunt.id, payload('ok3', groupId, aunt.id)),
          'message_unknown', AuthDecision.defer);
      expect(
          (await b.authorizer.authorize(
                  announce('ok4', dad.id, payload('ok4', groupId, dad.id))))
              .decision,
          AuthDecision.allow);
    });

    test('a chat with a Little One: no programs, no unknown types', () async {
      const deny = AuthDecision.deny;
      await check(
          announce('kid1', dad.id,
              payload('kid1', kidChatId, dad.id, name: 'setup.apk')),
          'type_not_allowed', deny);
      await check(
          announce('kid1', dad.id,
              payload('kid1', kidChatId, dad.id, name: 'thing.xyz')),
          'type_not_allowed', deny);
      expect(
          (await b.authorizer.authorize(announce('kid2', dad.id,
                  payload('kid2', kidChatId, dad.id, name: 'pic.jpg'))))
              .decision,
          AuthDecision.allow);
      // The same program is fine between adults.
      expect(
          (await b.authorizer.authorize(announce('ok5', dad.id,
                  payload('ok5', groupId, dad.id, name: 'setup.apk'))))
              .decision,
          AuthDecision.allow);
    });

    test('only chat members announce files there', () async {
      await check(announce('ok5', kid.id, payload('ok5', groupId, kid.id)),
          'not_in_chat', AuthDecision.deny);
    });
  });
}
